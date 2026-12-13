from datetime import timedelta
from typing import Optional

from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import (
    get_app_settings,
    get_coordinator_community_ids,
    get_current_user,
    get_db,
    get_ws_manager,
)
from app.core.config import Settings
from app.core.errors import AppError
from app.db.base import utcnow
from app.db.spatial import approximate_distance_band, haversine_distance_m
from app.models.dispatch import (
    DispatchAssignment,
    DispatchEvent,
    EmergencyRequest,
    LocationSnapshot,
)
from app.models.identity import (
    Community,
    CommunityMembership,
    HelperProfile,
    TrustedContact,
    User,
)
from app.schemas.sos import (
    AssignmentSummary,
    CoordinatorReassignRequest,
    DispatchEventResponse,
    HelperDeclineRequest,
    HelperIssueReportRequest,
    SOSActionNoteRequest,
    SOSCreateRequest,
    SOSHelperInboxItem,
    SOSResponse,
)
from app.services.audit.logger import record_audit
from app.services.dispatch.state_machine import (
    ACCEPTABLE_SOS_STATES,
    ACTIVE_ASSIGNMENT_STATES,
    TERMINAL_SOS_STATES,
    accept_sos_atomically,
    append_dispatch_event,
    check_sos_read_authorization,
    find_eligible_helpers,
    revoke_location_grants,
    validate_transition,
)
from app.services.notifications.ws_manager import WebSocketManager, build_ws_event

router = APIRouter(tags=["SOS & Dispatch"])


async def _serialize_sos(
    db: AsyncSession,
    req: EmergencyRequest,
    *,
    precise_visible: bool,
    matched_count: int = 0,
) -> SOSResponse:
    requester = await db.get(User, req.requester_user_id)
    active_assign = (
        await db.execute(
            select(DispatchAssignment).where(
                DispatchAssignment.request_id == req.id,
                DispatchAssignment.state.in_(("accepted", "en_route", "arrived", "completed")),
            )
        )
    ).scalars().first()
    assign_summary: Optional[AssignmentSummary] = None
    if active_assign:
        helper_u = await db.get(User, active_assign.helper_user_id)
        assign_summary = AssignmentSummary(
            id=active_assign.id,
            helper_user_id=active_assign.helper_user_id,
            helper_display_name=helper_u.display_name if helper_u else None,
            assignment_role=active_assign.assignment_role,
            state=active_assign.state,
            accepted_at=active_assign.accepted_at,
            en_route_at=active_assign.en_route_at,
            arrived_at=active_assign.arrived_at,
            completed_at=active_assign.completed_at,
        )
    return SOSResponse(
        id=req.id,
        requester_user_id=req.requester_user_id,
        requester_display_name=requester.display_name if requester else None,
        community_id=req.community_id,
        state=req.state,
        coarse_area_label=req.coarse_area_label,
        location_source=req.location_source,
        location_accuracy_m=req.accuracy_m,
        location_captured_at=req.location_captured_at,
        precise_location_visible=precise_visible,
        latitude=req.latitude if precise_visible else None,
        longitude=req.longitude if precise_visible else None,
        assistance_tags=list(req.assistance_tags or []),
        user_note=req.user_note if precise_visible else None,
        consent_snapshot=dict(req.consent_snapshot or {}),
        idempotency_key=req.idempotency_key,
        matched_helper_count=matched_count,
        active_assignment=assign_summary,
        created_at=req.created_at,
        updated_at=req.updated_at,
        expires_at=req.expires_at,
        completed_at=req.completed_at,
    )


@router.post("/sos", response_model=SOSResponse, status_code=201)
async def create_sos(
    payload: SOSCreateRequest,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    settings: Settings = Depends(get_app_settings),
    ws_manager: WebSocketManager = Depends(get_ws_manager),
) -> SOSResponse:
    # Idempotency check returns existing authoritative SOS without creating duplicates.
    existing = (
        await db.execute(
            select(EmergencyRequest).where(EmergencyRequest.idempotency_key == payload.idempotency_key)
        )
    ).scalar_one_or_none()
    if existing:
        if existing.requester_user_id != user.id:
            raise AppError("IDEMPOTENCY_CONFLICT", "Idempotency key already used", 409)
        return await _serialize_sos(db, existing, precise_visible=True)

    mem_stmt = select(CommunityMembership).where(
        CommunityMembership.user_id == user.id,
        CommunityMembership.verification_status == "verified",
    )
    if payload.community_id:
        mem_stmt = mem_stmt.where(CommunityMembership.community_id == payload.community_id)
    mem = (await db.execute(mem_stmt)).scalars().first()
    if not mem:
        raise AppError("COMMUNITY_REQUIRED", "User must belong to a verified community to send SOS", 403)

    comm = await db.get(Community, mem.community_id)
    coarse_label = payload.coarse_area_label or (
        f"{comm.district_name or comm.name}" if comm else "Area Komunitas"
    )
    now = utcnow()
    req = EmergencyRequest(
        requester_user_id=user.id,
        community_id=mem.community_id,
        state="queued",
        latitude=payload.latitude,
        longitude=payload.longitude,
        accuracy_m=payload.location_accuracy_m,
        location_source=payload.location_source,
        location_captured_at=now,
        coarse_area_label=coarse_label,
        assistance_tags=payload.assistance_tags,
        user_note=payload.user_note,
        note_audio_local_id=payload.note_audio_local_id,
        consent_snapshot=payload.consent.model_dump(),
        idempotency_key=payload.idempotency_key,
        expires_at=now + timedelta(hours=4),
    )
    db.add(req)
    await db.flush()

    if payload.latitude is not None and payload.longitude is not None:
        db.add(
            LocationSnapshot(
                subject_user_id=user.id,
                latitude=payload.latitude,
                longitude=payload.longitude,
                accuracy_m=payload.location_accuracy_m,
                purpose="sos_active",
                expires_at=now + timedelta(days=settings.location_retention_days),
            )
        )

    await append_dispatch_event(
        db,
        request_id=req.id,
        actor_user_id=user.id,
        event_type="sos.created",
        previous_state="created",
        next_state="queued",
        metadata={"location_source": payload.location_source},
    )

    # SOS dispatch never calls live MAGMA synchronously; matching uses DB/PostGIS only.
    candidates = await find_eligible_helpers(
        db,
        community_id=mem.community_id,
        latitude=payload.latitude,
        longitude=payload.longitude,
        assistance_tags=payload.assistance_tags,
        requested_radius_m=comm.default_helper_radius_m if comm else 2000,
        settings=settings,
        exclude_user_ids={user.id},
    )

    if candidates:
        req.state = "notified"
        await append_dispatch_event(
            db,
            request_id=req.id,
            actor_user_id=None,
            event_type="sos.helper_notified",
            previous_state="queued",
            next_state="notified",
            metadata={"candidate_count": len(candidates)},
        )

    await record_audit(
        db,
        actor_id=user.id,
        action="sos_created",
        target_type="emergency_request",
        target_id=req.id,
        metadata={"community_id": req.community_id, "matched_helpers": len(candidates)},
    )
    await db.commit()
    await db.refresh(req)

    # Broadcast coarse notification to matched helpers only; never include exact coordinates.
    if candidates:
        for cand in candidates:
            await ws_manager.send_to_user(
                cand.helper_user_id,
                build_ws_event(
                    event_type="sos.helper_notified",
                    community_id=req.community_id,
                    resource_id=req.id,
                    payload={
                        "request_id": req.id,
                        "coarse_area_label": req.coarse_area_label,
                        "approximate_distance_band": approximate_distance_band(cand.distance_m),
                        "assistance_tags": req.assistance_tags,
                    },
                ),
            )

    # Notify community coordinators and opted-in trusted contacts.
    coord_ids = list(
        (
            await db.execute(
                select(CommunityMembership.user_id).where(
                    CommunityMembership.community_id == req.community_id,
                    CommunityMembership.member_role == "coordinator",
                )
            )
        ).scalars().all()
    )
    await ws_manager.send_to_users(
        coord_ids,
        build_ws_event(
            event_type="sos.created",
            community_id=req.community_id,
            resource_id=req.id,
            payload={"request_id": req.id, "state": req.state, "coarse_area_label": req.coarse_area_label},
        ),
    )

    if payload.consent.notify_trusted_contacts:
        tc_rows = (
            await db.execute(
                select(TrustedContact).where(
                    TrustedContact.user_id == user.id,
                    TrustedContact.notify_on_sos.is_(True),
                    TrustedContact.linked_user_id.is_not(None),
                )
            )
        ).scalars().all()
        for tc in tc_rows:
            if tc.linked_user_id:
                await ws_manager.send_to_user(
                    tc.linked_user_id,
                    build_ws_event(
                        event_type="sos.created",
                        community_id=req.community_id,
                        resource_id=req.id,
                        payload={
                            "request_id": req.id,
                            "state": req.state,
                            "coarse_area_label": req.coarse_area_label,
                        },
                    ),
                )

    return await _serialize_sos(db, req, precise_visible=True, matched_count=len(candidates))


@router.get("/sos/{request_id}", response_model=SOSResponse)
async def get_sos(
    request_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> SOSResponse:
    req = await db.get(EmergencyRequest, request_id)
    if not req:
        raise AppError("SOS_NOT_FOUND", "Emergency request not found", 404)
    can_read, precise_visible = await check_sos_read_authorization(db, req=req, viewer=user)
    if not can_read:
        raise AppError("FORBIDDEN", "Not authorized to view this SOS request", 403)
    return await _serialize_sos(db, req, precise_visible=precise_visible)


@router.get("/sos/{request_id}/timeline", response_model=list[DispatchEventResponse])
async def get_sos_timeline(
    request_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> list[DispatchEventResponse]:
    req = await db.get(EmergencyRequest, request_id)
    if not req:
        raise AppError("SOS_NOT_FOUND", "Emergency request not found", 404)
    can_read, _ = await check_sos_read_authorization(db, req=req, viewer=user)
    if not can_read:
        raise AppError("FORBIDDEN", "Not authorized to view timeline", 403)
    rows = (
        await db.execute(
            select(DispatchEvent)
            .where(DispatchEvent.request_id == request_id)
            .order_by(DispatchEvent.timestamp.asc())
        )
    ).scalars().all()
    return [
        DispatchEventResponse(
            id=e.id,
            request_id=e.request_id,
            actor_user_id=e.actor_user_id,
            event_type=e.event_type,
            previous_state=e.previous_state,
            next_state=e.next_state,
            timestamp=e.timestamp,
            metadata=dict(e.metadata_json or {}),
        )
        for e in rows
    ]


@router.post("/sos/{request_id}/cancel", response_model=SOSResponse)
async def cancel_sos(
    request_id: str,
    payload: Optional[SOSActionNoteRequest] = None,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    ws_manager: WebSocketManager = Depends(get_ws_manager),
) -> SOSResponse:
    req = await db.get(EmergencyRequest, request_id)
    if not req:
        raise AppError("SOS_NOT_FOUND", "Emergency request not found", 404)
    is_coord = "coordinator" in (user.roles or [])
    if req.requester_user_id != user.id and not is_coord:
        raise AppError("FORBIDDEN", "Only requester or coordinator may cancel SOS", 403)
    validate_transition(req.state, "cancelled")

    prev = req.state
    req.state = "cancelled"
    req.completed_at = utcnow()
    await revoke_location_grants(db, req.id)

    active_assignments = (
        await db.execute(
            select(DispatchAssignment).where(
                DispatchAssignment.request_id == req.id,
                DispatchAssignment.state.in_(ACTIVE_ASSIGNMENT_STATES),
            )
        )
    ).scalars().all()
    notified_helpers = [a.helper_user_id for a in active_assignments]
    for a in active_assignments:
        a.state = "cancelled"

    await append_dispatch_event(
        db,
        request_id=req.id,
        actor_user_id=user.id,
        event_type="sos.cancelled",
        previous_state=prev,
        next_state="cancelled",
        metadata={"note": payload.note if payload else None},
    )
    await record_audit(
        db,
        actor_id=user.id,
        action="sos_cancelled",
        target_type="emergency_request",
        target_id=req.id,
    )
    await db.commit()
    await db.refresh(req)

    await ws_manager.send_to_users(
        notified_helpers + [req.requester_user_id],
        build_ws_event(
            event_type="sos.cancelled",
            community_id=req.community_id,
            resource_id=req.id,
            payload={"request_id": req.id, "state": "cancelled"},
        ),
    )
    return await _serialize_sos(db, req, precise_visible=(req.requester_user_id == user.id))


@router.post("/sos/{request_id}/escalate", response_model=SOSResponse)
async def escalate_sos(
    request_id: str,
    payload: Optional[SOSActionNoteRequest] = None,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    ws_manager: WebSocketManager = Depends(get_ws_manager),
) -> SOSResponse:
    req = await db.get(EmergencyRequest, request_id)
    if not req:
        raise AppError("SOS_NOT_FOUND", "Emergency request not found", 404)
    can_read, precise = await check_sos_read_authorization(db, req=req, viewer=user)
    if not can_read:
        raise AppError("FORBIDDEN", "Not authorized to escalate this SOS", 403)
    validate_transition(req.state, "escalated")

    prev = req.state
    req.state = "escalated"
    await append_dispatch_event(
        db,
        request_id=req.id,
        actor_user_id=user.id,
        event_type="sos.escalated",
        previous_state=prev,
        next_state="escalated",
        metadata={"note": payload.note if payload else None},
    )
    await record_audit(
        db,
        actor_id=user.id,
        action="sos_escalated",
        target_type="emergency_request",
        target_id=req.id,
    )
    await db.commit()
    await db.refresh(req)

    coord_ids = list(
        (
            await db.execute(
                select(CommunityMembership.user_id).where(
                    CommunityMembership.community_id == req.community_id,
                    CommunityMembership.member_role == "coordinator",
                )
            )
        ).scalars().all()
    )
    await ws_manager.send_to_users(
        coord_ids + [req.requester_user_id],
        build_ws_event(
            event_type="sos.escalated",
            community_id=req.community_id,
            resource_id=req.id,
            payload={"request_id": req.id, "state": "escalated"},
        ),
    )
    return await _serialize_sos(db, req, precise_visible=precise)


@router.post("/sos/{request_id}/confirm-assistance", response_model=SOSResponse)
async def confirm_assistance(
    request_id: str,
    payload: Optional[SOSActionNoteRequest] = None,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    ws_manager: WebSocketManager = Depends(get_ws_manager),
) -> SOSResponse:
    req = await db.get(EmergencyRequest, request_id)
    if not req:
        raise AppError("SOS_NOT_FOUND", "Emergency request not found", 404)
    is_coord = "coordinator" in (user.roles or [])
    if req.requester_user_id != user.id and not is_coord:
        raise AppError("FORBIDDEN", "Only requester or coordinator may confirm assistance", 403)
    validate_transition(req.state, "assistance_confirmed")

    prev = req.state
    req.state = "assistance_confirmed"
    await append_dispatch_event(
        db,
        request_id=req.id,
        actor_user_id=user.id,
        event_type="sos.assistance_confirmed",
        previous_state=prev,
        next_state="assistance_confirmed",
        metadata={"note": payload.note if payload else None},
    )
    await record_audit(
        db,
        actor_id=user.id,
        action="sos_assistance_confirmed",
        target_type="emergency_request",
        target_id=req.id,
    )
    await db.commit()
    await db.refresh(req)

    assign = (
        await db.execute(
            select(DispatchAssignment).where(
                DispatchAssignment.request_id == req.id,
                DispatchAssignment.state.in_(ACTIVE_ASSIGNMENT_STATES),
            )
        )
    ).scalars().first()
    targets = [req.requester_user_id]
    if assign:
        targets.append(assign.helper_user_id)
    await ws_manager.send_to_users(
        targets,
        build_ws_event(
            event_type="sos.assistance_confirmed",
            community_id=req.community_id,
            resource_id=req.id,
            payload={"request_id": req.id, "state": "assistance_confirmed"},
        ),
    )
    return await _serialize_sos(db, req, precise_visible=True)


@router.get("/helpers/requests", response_model=list[SOSHelperInboxItem])
async def list_helper_requests(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> list[SOSHelperInboxItem]:
    hp_list = (
        await db.execute(
            select(HelperProfile).where(
                HelperProfile.user_id == user.id,
                HelperProfile.verification_status == "verified",
            )
        )
    ).scalars().all()
    if not hp_list:
        raise AppError("HELPER_NOT_VERIFIED", "Only verified helpers can view SOS inbox", 403)

    hp_by_comm = {hp.community_id: hp for hp in hp_list}
    reqs = (
        await db.execute(
            select(EmergencyRequest)
            .where(
                EmergencyRequest.community_id.in_(list(hp_by_comm.keys())),
                EmergencyRequest.state.not_in(TERMINAL_SOS_STATES),
                EmergencyRequest.requester_user_id != user.id,
            )
            .order_by(EmergencyRequest.created_at.desc())
        )
    ).scalars().all()

    my_assigns = {
        a.request_id: a
        for a in (
            await db.execute(
                select(DispatchAssignment).where(DispatchAssignment.helper_user_id == user.id)
            )
        ).scalars().all()
    }

    items: list[SOSHelperInboxItem] = []
    for req in reqs:
        my_a = my_assigns.get(req.id)
        if my_a and my_a.state == "declined":
            continue
        is_assigned = bool(my_a and my_a.state in ACTIVE_ASSIGNMENT_STATES)
        if not is_assigned and req.state not in ACCEPTABLE_SOS_STATES:
            continue

        hp = hp_by_comm[req.community_id]
        dist_m: Optional[float] = None
        if (
            req.latitude is not None
            and req.longitude is not None
            and hp.latitude is not None
            and hp.longitude is not None
        ):
            dist_m = round(haversine_distance_m(req.latitude, req.longitude, hp.latitude, hp.longitude), 1)
            if not is_assigned and dist_m > hp.service_radius_m:
                continue

        items.append(
            SOSHelperInboxItem(
                request_id=req.id,
                community_id=req.community_id,
                state=req.state,
                coarse_area_label=req.coarse_area_label,
                approximate_distance_m=dist_m,
                approximate_distance_band=approximate_distance_band(dist_m),
                assistance_tags=list(req.assistance_tags or []),
                created_at=req.created_at,
                is_assigned_to_me=is_assigned,
                assignment_state=my_a.state if my_a else None,
            )
        )
    return items


@router.post("/helpers/requests/{request_id}/accept", response_model=SOSResponse)
async def accept_helper_request(
    request_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    settings: Settings = Depends(get_app_settings),
    ws_manager: WebSocketManager = Depends(get_ws_manager),
) -> SOSResponse:
    req, _assignment, grant = await accept_sos_atomically(
        db,
        request_id=request_id,
        helper_user_id=user.id,
        settings=settings,
    )
    await ws_manager.send_to_user(
        req.requester_user_id,
        build_ws_event(
            event_type="sos.accepted",
            community_id=req.community_id,
            resource_id=req.id,
            payload={
                "request_id": req.id,
                "state": "accepted",
                "helper_user_id": user.id,
                "helper_display_name": user.display_name,
            },
        ),
    )
    return await _serialize_sos(db, req, precise_visible=grant is not None)


@router.post("/helpers/requests/{request_id}/decline")
async def decline_helper_request(
    request_id: str,
    payload: Optional[HelperDeclineRequest] = None,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, str]:
    req = await db.get(EmergencyRequest, request_id)
    if not req:
        raise AppError("SOS_NOT_FOUND", "Emergency request not found", 404)
    hp = (
        await db.execute(
            select(HelperProfile).where(
                HelperProfile.user_id == user.id,
                HelperProfile.community_id == req.community_id,
                HelperProfile.verification_status == "verified",
            )
        )
    ).scalar_one_or_none()
    if not hp:
        raise AppError("FORBIDDEN", "Not a verified helper in this community", 403)

    existing = (
        await db.execute(
            select(DispatchAssignment).where(
                DispatchAssignment.request_id == request_id,
                DispatchAssignment.helper_user_id == user.id,
            )
        )
    ).scalar_one_or_none()
    reason = payload.reason if payload else None
    if existing:
        if existing.state in ACTIVE_ASSIGNMENT_STATES:
            raise AppError("ALREADY_ASSIGNED", "Cannot decline an already accepted task; report issue instead", 409)
        existing.state = "declined"
        existing.declined_reason = reason
    else:
        db.add(
            DispatchAssignment(
                request_id=request_id,
                helper_user_id=user.id,
                assignment_role="lead",
                state="declined",
                declined_reason=reason,
            )
        )
    await append_dispatch_event(
        db,
        request_id=request_id,
        actor_user_id=user.id,
        event_type="sos.declined",
        previous_state=req.state,
        next_state=req.state,
        metadata={"reason": reason},
    )
    await db.commit()
    return {"status": "declined"}


async def _advance_helper_assignment(
    *,
    request_id: str,
    target_state: str,
    event_type: str,
    user: User,
    db: AsyncSession,
    ws_manager: WebSocketManager,
) -> SOSResponse:
    req = await db.get(EmergencyRequest, request_id)
    if not req:
        raise AppError("SOS_NOT_FOUND", "Emergency request not found", 404)
    assignment = (
        await db.execute(
            select(DispatchAssignment).where(
                DispatchAssignment.request_id == request_id,
                DispatchAssignment.helper_user_id == user.id,
                DispatchAssignment.state.in_(ACTIVE_ASSIGNMENT_STATES),
            )
        )
    ).scalar_one_or_none()
    if not assignment:
        raise AppError("NOT_ASSIGNED_HELPER", "You are not the assigned helper for this request", 403)

    validate_transition(req.state, target_state)
    prev = req.state
    now = utcnow()
    req.state = target_state
    assignment.state = target_state
    if target_state == "en_route":
        assignment.en_route_at = now
    elif target_state == "arrived":
        assignment.arrived_at = now
    elif target_state == "completed":
        assignment.completed_at = now
        req.completed_at = now
        await revoke_location_grants(db, req.id)

    await append_dispatch_event(
        db,
        request_id=req.id,
        actor_user_id=user.id,
        event_type=event_type,
        previous_state=prev,
        next_state=target_state,
    )
    await record_audit(
        db,
        actor_id=user.id,
        action=f"sos_{target_state}",
        target_type="emergency_request",
        target_id=req.id,
    )
    await db.commit()
    await db.refresh(req)

    await ws_manager.send_to_user(
        req.requester_user_id,
        build_ws_event(
            event_type=event_type,
            community_id=req.community_id,
            resource_id=req.id,
            payload={"request_id": req.id, "state": target_state, "helper_user_id": user.id},
        ),
    )
    _, precise = await check_sos_read_authorization(db, req=req, viewer=user)
    return await _serialize_sos(db, req, precise_visible=precise)


@router.post("/helpers/requests/{request_id}/en-route", response_model=SOSResponse)
async def mark_en_route(
    request_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    ws_manager: WebSocketManager = Depends(get_ws_manager),
) -> SOSResponse:
    return await _advance_helper_assignment(
        request_id=request_id,
        target_state="en_route",
        event_type="sos.en_route",
        user=user,
        db=db,
        ws_manager=ws_manager,
    )


@router.post("/helpers/requests/{request_id}/arrived", response_model=SOSResponse)
async def mark_arrived(
    request_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    ws_manager: WebSocketManager = Depends(get_ws_manager),
) -> SOSResponse:
    return await _advance_helper_assignment(
        request_id=request_id,
        target_state="arrived",
        event_type="sos.arrived",
        user=user,
        db=db,
        ws_manager=ws_manager,
    )


@router.post("/helpers/requests/{request_id}/complete", response_model=SOSResponse)
async def mark_completed(
    request_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    ws_manager: WebSocketManager = Depends(get_ws_manager),
) -> SOSResponse:
    return await _advance_helper_assignment(
        request_id=request_id,
        target_state="completed",
        event_type="sos.completed",
        user=user,
        db=db,
        ws_manager=ws_manager,
    )


@router.post("/helpers/requests/{request_id}/report-issue", response_model=SOSResponse)
async def report_helper_issue(
    request_id: str,
    payload: HelperIssueReportRequest,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    ws_manager: WebSocketManager = Depends(get_ws_manager),
) -> SOSResponse:
    req = await db.get(EmergencyRequest, request_id)
    if not req:
        raise AppError("SOS_NOT_FOUND", "Emergency request not found", 404)
    assignment = (
        await db.execute(
            select(DispatchAssignment).where(
                DispatchAssignment.request_id == request_id,
                DispatchAssignment.helper_user_id == user.id,
                DispatchAssignment.state.in_(ACTIVE_ASSIGNMENT_STATES),
            )
        )
    ).scalar_one_or_none()
    if not assignment:
        raise AppError("NOT_ASSIGNED_HELPER", "Only the assigned helper can report an issue", 403)

    assignment.issue_code = payload.issue_code
    assignment.issue_note = payload.note
    prev = req.state

    # Automatically escalate when helper cannot safely reach the resident.
    if payload.issue_code in ("unable_to_reach", "unsafe_to_approach", "wrong_location"):
        req.state = "escalated"

    await append_dispatch_event(
        db,
        request_id=req.id,
        actor_user_id=user.id,
        event_type="sos.issue_reported",
        previous_state=prev,
        next_state=req.state,
        metadata={"issue_code": payload.issue_code, "note": payload.note},
    )
    await record_audit(
        db,
        actor_id=user.id,
        action="sos_issue_reported",
        target_type="emergency_request",
        target_id=req.id,
        metadata={"issue_code": payload.issue_code},
    )
    await db.commit()
    await db.refresh(req)

    coord_ids = list(
        (
            await db.execute(
                select(CommunityMembership.user_id).where(
                    CommunityMembership.community_id == req.community_id,
                    CommunityMembership.member_role == "coordinator",
                )
            )
        ).scalars().all()
    )
    await ws_manager.send_to_users(
        coord_ids + [req.requester_user_id],
        build_ws_event(
            event_type="sos.escalated" if req.state == "escalated" else "sos.issue_reported",
            community_id=req.community_id,
            resource_id=req.id,
            payload={"request_id": req.id, "state": req.state, "issue_code": payload.issue_code},
        ),
    )
    _, precise = await check_sos_read_authorization(db, req=req, viewer=user)
    return await _serialize_sos(db, req, precise_visible=precise)


@router.get("/coordinator/sos/active", response_model=list[SOSResponse])
async def list_coordinator_active_sos(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> list[SOSResponse]:
    comm_ids = await get_coordinator_community_ids(db, user)
    rows = (
        await db.execute(
            select(EmergencyRequest)
            .where(
                EmergencyRequest.community_id.in_(comm_ids),
                EmergencyRequest.state.not_in(TERMINAL_SOS_STATES),
            )
            .order_by(EmergencyRequest.created_at.desc())
        )
    ).scalars().all()
    return [await _serialize_sos(db, r, precise_visible=True) for r in rows]


@router.post("/coordinator/sos/{request_id}/reassign", response_model=SOSResponse)
async def reassign_sos(
    request_id: str,
    payload: CoordinatorReassignRequest,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    ws_manager: WebSocketManager = Depends(get_ws_manager),
) -> SOSResponse:
    comm_ids = await get_coordinator_community_ids(db, user)
    req = await db.get(EmergencyRequest, request_id)
    if not req or req.community_id not in comm_ids:
        raise AppError("SOS_NOT_FOUND", "SOS request not found in your community", 404)
    validate_transition(req.state, "reassigned")

    prev = req.state
    active_assignments = (
        await db.execute(
            select(DispatchAssignment).where(
                DispatchAssignment.request_id == req.id,
                DispatchAssignment.state.in_(ACTIVE_ASSIGNMENT_STATES),
            )
        )
    ).scalars().all()
    for a in active_assignments:
        a.state = "reassigned"
    await revoke_location_grants(db, req.id)

    req.state = "reassigned"
    await append_dispatch_event(
        db,
        request_id=req.id,
        actor_user_id=user.id,
        event_type="sos.reassigned",
        previous_state=prev,
        next_state="reassigned",
        metadata={"reason": payload.reason},
    )
    await record_audit(
        db,
        actor_id=user.id,
        action="sos_reassigned",
        target_type="emergency_request",
        target_id=req.id,
        metadata={"reason": payload.reason},
    )
    await db.commit()
    await db.refresh(req)

    await ws_manager.send_to_user(
        req.requester_user_id,
        build_ws_event(
            event_type="sos.reassigned",
            community_id=req.community_id,
            resource_id=req.id,
            payload={"request_id": req.id, "state": "reassigned"},
        ),
    )
    return await _serialize_sos(db, req, precise_visible=True)
