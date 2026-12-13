import secrets
from typing import Any, Optional

from fastapi import APIRouter, Depends, Query
from sqlalchemy import and_, select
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
from app.core.security import hash_invite_code
from app.db.base import utcnow
from app.models.identity import Community, CommunityMembership, HelperProfile, User
from app.models.magma_audit import AuditLog
from app.models.training import Facility
from app.schemas.community import (
    CommunityJoinRequest,
    CommunityMembershipResponse,
    CoordinatorInviteCodeResponse,
    CoordinatorVerifyRequest,
    FacilityCreate,
    FacilityResponse,
    HelperAvailabilityPatch,
    HelperProfileCreate,
    HelperProfileResponse,
)
from app.services.audit.logger import record_audit
from app.services.notifications.ws_manager import WebSocketManager, build_ws_event

router = APIRouter(tags=["Community & Helper"])


def _helper_response(hp: HelperProfile, display_name: Optional[str] = None) -> HelperProfileResponse:
    return HelperProfileResponse(
        id=hp.id,
        user_id=hp.user_id,
        display_name=display_name,
        community_id=hp.community_id,
        skills=list(hp.skills or []),
        can_transport=hp.can_transport,
        transport_notes=hp.transport_notes,
        service_radius_m=hp.service_radius_m,
        availability=hp.availability,
        verification_status=hp.verification_status,
        last_available_at=hp.last_available_at,
        updated_at=hp.updated_at,
    )


@router.post("/communities/join", response_model=CommunityMembershipResponse)
async def join_community(
    payload: CommunityJoinRequest,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    settings: Settings = Depends(get_app_settings),
) -> CommunityMembershipResponse:
    code_hash = hash_invite_code(payload.invite_code, settings.jwt_secret)
    comm = (
        await db.execute(select(Community).where(Community.invite_code_hash == code_hash))
    ).scalar_one_or_none()
    if not comm:
        raise AppError("INVALID_INVITE_CODE", "Community invite code is invalid", 404)

    existing = (
        await db.execute(
            select(CommunityMembership).where(
                CommunityMembership.user_id == user.id,
                CommunityMembership.community_id == comm.id,
            )
        )
    ).scalar_one_or_none()
    if existing:
        return CommunityMembershipResponse(
            community_id=comm.id,
            community_name=comm.name,
            province_name=comm.province_name,
            city_name=comm.city_name,
            district_name=comm.district_name,
            default_helper_radius_m=comm.default_helper_radius_m,
            member_role=existing.member_role,
            verification_status=existing.verification_status,
            verified_at=existing.verified_at,
        )

    # Helpers require manual coordinator verification before seeing or accepting SOS requests.
    initial_status = "pending" if payload.member_role == "helper" else "verified"
    verified_at = None if initial_status == "pending" else utcnow()
    mem = CommunityMembership(
        user_id=user.id,
        community_id=comm.id,
        member_role=payload.member_role,
        verification_status=initial_status,
        verified_at=verified_at,
    )
    db.add(mem)

    if payload.member_role not in (user.roles or []):
        user.roles = list(set(list(user.roles or []) + [payload.member_role]))

    if payload.member_role == "helper":
        hp = HelperProfile(
            user_id=user.id,
            community_id=comm.id,
            service_radius_m=comm.default_helper_radius_m,
            availability="unavailable",
            verification_status="pending",
        )
        db.add(hp)

    await record_audit(
        db,
        actor_id=user.id,
        action="community_joined",
        target_type="community",
        target_id=comm.id,
        metadata={"member_role": payload.member_role, "verification_status": initial_status},
    )
    await db.commit()
    return CommunityMembershipResponse(
        community_id=comm.id,
        community_name=comm.name,
        province_name=comm.province_name,
        city_name=comm.city_name,
        district_name=comm.district_name,
        default_helper_radius_m=comm.default_helper_radius_m,
        member_role=mem.member_role,
        verification_status=mem.verification_status,
        verified_at=mem.verified_at,
    )


@router.get("/communities/me", response_model=list[CommunityMembershipResponse])
async def get_my_communities(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> list[CommunityMembershipResponse]:
    stmt = (
        select(CommunityMembership, Community)
        .join(Community, Community.id == CommunityMembership.community_id)
        .where(CommunityMembership.user_id == user.id)
    )
    rows = (await db.execute(stmt)).all()
    return [
        CommunityMembershipResponse(
            community_id=comm.id,
            community_name=comm.name,
            province_name=comm.province_name,
            city_name=comm.city_name,
            district_name=comm.district_name,
            default_helper_radius_m=comm.default_helper_radius_m,
            member_role=mem.member_role,
            verification_status=mem.verification_status,
            verified_at=mem.verified_at,
        )
        for mem, comm in rows
    ]


@router.post("/helpers/profile", response_model=HelperProfileResponse)
async def upsert_helper_profile(
    payload: HelperProfileCreate,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> HelperProfileResponse:
    mem_stmt = select(CommunityMembership).where(CommunityMembership.user_id == user.id)
    if payload.community_id:
        mem_stmt = mem_stmt.where(CommunityMembership.community_id == payload.community_id)
    mem = (await db.execute(mem_stmt)).scalars().first()
    if not mem:
        raise AppError("COMMUNITY_REQUIRED", "Join a community before creating a helper profile", 400)

    hp = (
        await db.execute(
            select(HelperProfile).where(
                HelperProfile.user_id == user.id,
                HelperProfile.community_id == mem.community_id,
            )
        )
    ).scalar_one_or_none()
    if not hp:
        hp = HelperProfile(
            user_id=user.id,
            community_id=mem.community_id,
            verification_status="pending",
            availability="unavailable",
        )
        db.add(hp)
        if mem.member_role != "coordinator":
            mem.member_role = "helper"
            mem.verification_status = "pending"

    hp.skills = payload.skills
    hp.can_transport = payload.can_transport
    hp.transport_notes = payload.transport_notes
    hp.service_radius_m = payload.service_radius_m
    if payload.latitude is not None and payload.longitude is not None:
        hp.latitude = payload.latitude
        hp.longitude = payload.longitude

    if "helper" not in (user.roles or []):
        user.roles = list(set(list(user.roles or []) + ["helper"]))

    await record_audit(
        db,
        actor_id=user.id,
        action="helper_profile_updated",
        target_type="helper_profile",
        target_id=hp.id,
        metadata={"community_id": mem.community_id, "service_radius_m": hp.service_radius_m},
    )
    await db.commit()
    await db.refresh(hp)
    return _helper_response(hp, user.display_name)


@router.patch("/helpers/availability", response_model=HelperProfileResponse)
async def patch_helper_availability(
    payload: HelperAvailabilityPatch,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    ws_manager: WebSocketManager = Depends(get_ws_manager),
) -> HelperProfileResponse:
    stmt = select(HelperProfile).where(HelperProfile.user_id == user.id)
    if payload.community_id:
        stmt = stmt.where(HelperProfile.community_id == payload.community_id)
    hp = (await db.execute(stmt)).scalars().first()
    if not hp:
        raise AppError("HELPER_PROFILE_NOT_FOUND", "Helper profile not found", 404)
    if payload.availability == "available" and hp.verification_status != "verified":
        raise AppError(
            "HELPER_NOT_VERIFIED",
            "Helper must be verified by coordinator before becoming available",
            403,
        )

    hp.availability = payload.availability
    if payload.availability == "available":
        hp.last_available_at = utcnow()
    if payload.latitude is not None and payload.longitude is not None:
        hp.latitude = payload.latitude
        hp.longitude = payload.longitude

    await record_audit(
        db,
        actor_id=user.id,
        action="helper_availability_changed",
        target_type="helper_profile",
        target_id=hp.id,
        metadata={"availability": hp.availability},
    )
    await db.commit()
    await db.refresh(hp)

    coord_ids = list(
        (
            await db.execute(
                select(CommunityMembership.user_id).where(
                    CommunityMembership.community_id == hp.community_id,
                    CommunityMembership.member_role == "coordinator",
                )
            )
        ).scalars().all()
    )
    if coord_ids:
        await ws_manager.send_to_users(
            coord_ids,
            build_ws_event(
                event_type="helper.availability_changed",
                community_id=hp.community_id,
                resource_id=hp.id,
                payload={"helper_user_id": user.id, "availability": hp.availability},
            ),
        )
    return _helper_response(hp, user.display_name)


@router.get("/coordinator/helpers/pending", response_model=list[HelperProfileResponse])
async def list_pending_helpers(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> list[HelperProfileResponse]:
    comm_ids = await get_coordinator_community_ids(db, user)
    stmt = (
        select(HelperProfile, User)
        .join(User, User.id == HelperProfile.user_id)
        .where(
            HelperProfile.community_id.in_(comm_ids),
            HelperProfile.verification_status == "pending",
        )
    )
    rows = (await db.execute(stmt)).all()
    return [_helper_response(hp, u.display_name) for hp, u in rows]


@router.post("/coordinator/helpers/{helper_id}/verify", response_model=HelperProfileResponse)
async def verify_helper(
    helper_id: str,
    payload: CoordinatorVerifyRequest,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> HelperProfileResponse:
    comm_ids = await get_coordinator_community_ids(db, user)
    hp = await db.get(HelperProfile, helper_id)
    if not hp:
        hp = (
            await db.execute(
                select(HelperProfile).where(
                    HelperProfile.user_id == helper_id,
                    HelperProfile.community_id.in_(comm_ids),
                )
            )
        ).scalar_one_or_none()
    if not hp or hp.community_id not in comm_ids:
        raise AppError("HELPER_NOT_FOUND", "Helper not found in your community", 404)

    now = utcnow()
    hp.verification_status = payload.decision
    if payload.decision != "verified":
        hp.availability = "unavailable"

    mem = (
        await db.execute(
            select(CommunityMembership).where(
                CommunityMembership.user_id == hp.user_id,
                CommunityMembership.community_id == hp.community_id,
            )
        )
    ).scalar_one_or_none()
    if mem:
        mem.verification_status = payload.decision
        mem.verified_by = user.id
        mem.verified_at = now

    await record_audit(
        db,
        actor_id=user.id,
        action=f"helper_{payload.decision}",
        target_type="helper_profile",
        target_id=hp.id,
        metadata={"decision": payload.decision, "note": payload.note},
    )
    await db.commit()
    await db.refresh(hp)
    target_user = await db.get(User, hp.user_id)
    return _helper_response(hp, target_user.display_name if target_user else None)


@router.post("/coordinator/helpers/{helper_id}/suspend", response_model=HelperProfileResponse)
async def suspend_helper(
    helper_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> HelperProfileResponse:
    comm_ids = await get_coordinator_community_ids(db, user)
    hp = await db.get(HelperProfile, helper_id)
    if not hp:
        hp = (
            await db.execute(
                select(HelperProfile).where(
                    HelperProfile.user_id == helper_id,
                    HelperProfile.community_id.in_(comm_ids),
                )
            )
        ).scalar_one_or_none()
    if not hp or hp.community_id not in comm_ids:
        raise AppError("HELPER_NOT_FOUND", "Helper not found in your community", 404)

    hp.verification_status = "suspended"
    hp.availability = "unavailable"

    mem = (
        await db.execute(
            select(CommunityMembership).where(
                CommunityMembership.user_id == hp.user_id,
                CommunityMembership.community_id == hp.community_id,
            )
        )
    ).scalar_one_or_none()
    if mem:
        mem.verification_status = "suspended"

    await record_audit(
        db,
        actor_id=user.id,
        action="helper_suspended",
        target_type="helper_profile",
        target_id=hp.id,
    )
    await db.commit()
    await db.refresh(hp)
    target_user = await db.get(User, hp.user_id)
    return _helper_response(hp, target_user.display_name if target_user else None)


@router.post("/coordinator/communities/invite-code", response_model=CoordinatorInviteCodeResponse)
async def rotate_invite_code(
    community_id: Optional[str] = Query(default=None),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    settings: Settings = Depends(get_app_settings),
) -> CoordinatorInviteCodeResponse:
    comm_ids = await get_coordinator_community_ids(db, user)
    target_id = community_id or comm_ids[0]
    if target_id not in comm_ids:
        raise AppError("FORBIDDEN", "Not coordinator for this community", 403)
    comm = await db.get(Community, target_id)
    if not comm:
        raise AppError("COMMUNITY_NOT_FOUND", "Community not found", 404)

    new_code = f"NETRA-{secrets.token_hex(3).upper()}"
    comm.invite_code_hash = hash_invite_code(new_code, settings.jwt_secret)
    await record_audit(
        db,
        actor_id=user.id,
        action="community_invite_rotated",
        target_type="community",
        target_id=comm.id,
    )
    await db.commit()
    return CoordinatorInviteCodeResponse(
        community_id=comm.id,
        community_name=comm.name,
        invite_code=new_code,
    )


@router.get("/facilities", response_model=list[FacilityResponse])
async def list_facilities(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> list[FacilityResponse]:
    comm_ids = list(
        (
            await db.execute(
                select(CommunityMembership.community_id).where(
                    CommunityMembership.user_id == user.id,
                    CommunityMembership.verification_status == "verified",
                )
            )
        ).scalars().all()
    )
    if not comm_ids:
        return []
    rows = (
        await db.execute(select(Facility).where(Facility.community_id.in_(comm_ids)))
    ).scalars().all()
    return [
        FacilityResponse(
            id=f.id,
            community_id=f.community_id,
            name=f.name,
            category=f.category,
            latitude=f.latitude,
            longitude=f.longitude,
            accessibility_attributes=dict(f.accessibility_attributes or {}),
            source=f.source,
            verification_status=f.verification_status,
            last_verified_at=f.last_verified_at,
            created_at=f.created_at,
        )
        for f in rows
    ]


@router.post("/coordinator/facilities", response_model=FacilityResponse, status_code=201)
async def create_facility(
    payload: FacilityCreate,
    community_id: Optional[str] = Query(default=None),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> FacilityResponse:
    comm_ids = await get_coordinator_community_ids(db, user)
    target_comm = community_id or comm_ids[0]
    if target_comm not in comm_ids:
        raise AppError("FORBIDDEN", "Not coordinator for this community", 403)
    fac = Facility(
        community_id=target_comm,
        name=payload.name.strip(),
        category=payload.category.strip(),
        latitude=payload.latitude,
        longitude=payload.longitude,
        accessibility_attributes=payload.accessibility_attributes,
        source=payload.source,
        verification_status=payload.verification_status,
        last_verified_at=utcnow() if payload.verification_status == "verified" else None,
    )
    db.add(fac)
    await record_audit(
        db,
        actor_id=user.id,
        action="facility_created",
        target_type="facility",
        metadata={"community_id": target_comm, "category": fac.category},
    )
    await db.commit()
    await db.refresh(fac)
    return FacilityResponse(
        id=fac.id,
        community_id=fac.community_id,
        name=fac.name,
        category=fac.category,
        latitude=fac.latitude,
        longitude=fac.longitude,
        accessibility_attributes=dict(fac.accessibility_attributes or {}),
        source=fac.source,
        verification_status=fac.verification_status,
        last_verified_at=fac.last_verified_at,
        created_at=fac.created_at,
    )


@router.get("/coordinator/audit-logs")
async def list_audit_logs(
    limit: int = Query(default=50, ge=1, le=200),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    await get_coordinator_community_ids(db, user)
    rows = (
        await db.execute(select(AuditLog).order_by(AuditLog.timestamp.desc()).limit(limit))
    ).scalars().all()
    return [
        {
            "id": r.id,
            "actor_id": r.actor_id,
            "action": r.action,
            "target_type": r.target_type,
            "target_id": r.target_id,
            "timestamp": r.timestamp.isoformat(),
            "request_id": r.request_id,
            "metadata": r.metadata_json,
        }
        for r in rows
    ]
