from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from typing import Any, Optional

from sqlalchemy import and_, or_, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.errors import AppError
from app.db.base import utcnow
from app.db.spatial import haversine_distance_m
from app.models.dispatch import (
    DispatchAssignment,
    DispatchEvent,
    EmergencyRequest,
    LocationAccessGrant,
)
from app.models.identity import CommunityMembership, HelperProfile, TrustedContact, User
from app.services.audit.logger import record_audit

ACTIVE_ASSIGNMENT_STATES = ("accepted", "en_route", "arrived")
ACCEPTABLE_SOS_STATES = ("created", "queued", "notified", "reassigned", "escalated")
TERMINAL_SOS_STATES = ("completed", "cancelled", "expired", "failed_to_send")

ALLOWED_TRANSITIONS: dict[str, set[str]] = {
    "created": {"queued", "notified", "accepted", "cancelled", "expired", "failed_to_send", "escalated"},
    "queued": {"notified", "accepted", "cancelled", "expired", "failed_to_send", "escalated"},
    "notified": {"accepted", "cancelled", "expired", "failed_to_send", "escalated"},
    "accepted": {"en_route", "arrived", "reassigned", "escalated", "cancelled"},
    "en_route": {"arrived", "reassigned", "escalated", "cancelled"},
    "arrived": {"assistance_confirmed", "completed", "escalated", "cancelled"},
    "assistance_confirmed": {"completed"},
    "reassigned": {"notified", "accepted", "escalated", "cancelled", "expired"},
    "escalated": {"accepted", "reassigned", "cancelled", "expired", "completed"},
    "completed": set(),
    "cancelled": set(),
    "expired": set(),
    "failed_to_send": set(),
}


def _as_utc(dt: Optional[datetime]) -> Optional[datetime]:
    if dt is None:
        return None
    return dt if dt.tzinfo is not None else dt.replace(tzinfo=timezone.utc)


@dataclass
class HelperCandidate:
    helper_user_id: str
    helper_profile_id: str
    distance_m: Optional[float]
    skills: list[str]
    service_radius_m: int


def validate_transition(current_state: str, next_state: str) -> None:
    allowed = ALLOWED_TRANSITIONS.get(current_state, set())
    if next_state not in allowed:
        raise AppError(
            "INVALID_STATE_TRANSITION",
            f"Cannot transition SOS request from '{current_state}' to '{next_state}'",
            409,
        )


async def append_dispatch_event(
    db: AsyncSession,
    *,
    request_id: str,
    actor_user_id: Optional[str],
    event_type: str,
    previous_state: Optional[str],
    next_state: Optional[str],
    metadata: Optional[dict[str, Any]] = None,
) -> DispatchEvent:
    event = DispatchEvent(
        request_id=request_id,
        actor_user_id=actor_user_id,
        event_type=event_type,
        previous_state=previous_state,
        next_state=next_state,
        metadata_json=metadata or {},
    )
    db.add(event)
    return event


async def find_eligible_helpers(
    db: AsyncSession,
    *,
    community_id: str,
    latitude: Optional[float],
    longitude: Optional[float],
    assistance_tags: list[str],
    requested_radius_m: int,
    settings: Settings,
    exclude_user_ids: Optional[set[str]] = None,
) -> list[HelperCandidate]:
    """Filters helpers in strict order: community, verified, available/fresh, skills, radius, no conflict."""
    now = utcnow()
    freshness_cutoff = now - timedelta(hours=settings.helper_availability_max_age_hours)

    stmt = (
        select(HelperProfile, CommunityMembership)
        .join(
            CommunityMembership,
            and_(
                CommunityMembership.user_id == HelperProfile.user_id,
                CommunityMembership.community_id == HelperProfile.community_id,
            ),
        )
        .where(
            HelperProfile.community_id == community_id,
            HelperProfile.verification_status == "verified",
            CommunityMembership.verification_status == "verified",
            HelperProfile.availability == "available",
        )
    )
    rows = (await db.execute(stmt)).all()

    busy_stmt = select(DispatchAssignment.helper_user_id).where(
        DispatchAssignment.state.in_(ACTIVE_ASSIGNMENT_STATES)
    )
    busy_helper_ids = set((await db.execute(busy_stmt)).scalars().all())
    excluded = exclude_user_ids or set()

    required_tags = {t.strip().lower() for t in assistance_tags if t.strip()}
    candidates: list[HelperCandidate] = []

    for hp, _mem in rows:
        if hp.user_id in busy_helper_ids or hp.user_id in excluded:
            continue
        last_avail = _as_utc(hp.last_available_at)
        if last_avail is not None and last_avail < freshness_cutoff:
            continue

        if required_tags:
            helper_skills = {s.strip().lower() for s in (hp.skills or []) if s.strip()}
            if not (helper_skills & required_tags):
                continue

        distance_m: Optional[float] = None
        if (
            latitude is not None
            and longitude is not None
            and hp.latitude is not None
            and hp.longitude is not None
        ):
            distance_m = round(haversine_distance_m(latitude, longitude, hp.latitude, hp.longitude), 1)
            effective_radius = min(requested_radius_m, hp.service_radius_m)
            if distance_m > effective_radius:
                continue

        candidates.append(
            HelperCandidate(
                helper_user_id=hp.user_id,
                helper_profile_id=hp.id,
                distance_m=distance_m,
                skills=list(hp.skills or []),
                service_radius_m=hp.service_radius_m,
            )
        )

    candidates.sort(key=lambda c: (c.distance_m is None, c.distance_m or 0.0))
    return candidates


async def accept_sos_atomically(
    db: AsyncSession,
    *,
    request_id: str,
    helper_user_id: str,
    settings: Settings,
) -> tuple[EmergencyRequest, DispatchAssignment, Optional[LocationAccessGrant]]:
    """Atomic compare-and-swap prevents two helpers from both becoming lead helper."""
    req = await db.get(EmergencyRequest, request_id)
    if not req:
        raise AppError("SOS_NOT_FOUND", "Emergency request not found", 404)

    # Confirm helper belongs to the same community and is verified.
    mem_stmt = select(CommunityMembership).where(
        CommunityMembership.user_id == helper_user_id,
        CommunityMembership.community_id == req.community_id,
        CommunityMembership.verification_status == "verified",
    )
    mem = (await db.execute(mem_stmt)).scalar_one_or_none()
    hp_stmt = select(HelperProfile).where(
        HelperProfile.user_id == helper_user_id,
        HelperProfile.community_id == req.community_id,
        HelperProfile.verification_status == "verified",
    )
    hp = (await db.execute(hp_stmt)).scalar_one_or_none()
    if not mem or not hp:
        raise AppError("HELPER_NOT_VERIFIED", "Helper is not verified in this community", 403)

    busy_stmt = select(DispatchAssignment).where(
        DispatchAssignment.helper_user_id == helper_user_id,
        DispatchAssignment.state.in_(ACTIVE_ASSIGNMENT_STATES),
        DispatchAssignment.request_id != request_id,
    )
    if (await db.execute(busy_stmt)).scalar_one_or_none():
        raise AppError("HELPER_BUSY", "Helper already has another active assignment", 409)

    # Idempotent check: if this exact helper already holds the active lead assignment, return it.
    existing_mine = (
        await db.execute(
            select(DispatchAssignment).where(
                DispatchAssignment.request_id == request_id,
                DispatchAssignment.helper_user_id == helper_user_id,
                DispatchAssignment.state.in_(ACTIVE_ASSIGNMENT_STATES),
            )
        )
    ).scalar_one_or_none()
    if existing_mine:
        grant = (
            await db.execute(
                select(LocationAccessGrant).where(
                    LocationAccessGrant.request_id == request_id,
                    LocationAccessGrant.helper_user_id == helper_user_id,
                    LocationAccessGrant.revoked_at.is_(None),
                )
            )
        ).scalar_one_or_none()
        return req, existing_mine, grant

    now = utcnow()
    prev_state = req.state
    cas_stmt = (
        update(EmergencyRequest)
        .where(
            EmergencyRequest.id == request_id,
            EmergencyRequest.state.in_(ACCEPTABLE_SOS_STATES),
        )
        .values(state="accepted", updated_at=now)
    )
    result = await db.execute(cas_stmt)
    if result.rowcount != 1:
        raise AppError(
            "SOS_ALREADY_ASSIGNED",
            "This emergency request is already accepted or no longer open",
            409,
        )

    # Reuse or create assignment row for this helper.
    assignment = (
        await db.execute(
            select(DispatchAssignment).where(
                DispatchAssignment.request_id == request_id,
                DispatchAssignment.helper_user_id == helper_user_id,
            )
        )
    ).scalar_one_or_none()
    if assignment:
        assignment.assignment_role = "lead"
        assignment.state = "accepted"
        assignment.accepted_at = now
        assignment.declined_reason = None
    else:
        assignment = DispatchAssignment(
            request_id=request_id,
            helper_user_id=helper_user_id,
            assignment_role="lead",
            state="accepted",
            accepted_at=now,
        )
        db.add(assignment)

    grant: Optional[LocationAccessGrant] = None
    consent = req.consent_snapshot or {}
    if consent.get("share_precise_location_with_assigned_helpers", True):
        grant = LocationAccessGrant(
            request_id=request_id,
            helper_user_id=helper_user_id,
            purpose="sos_assigned_response",
            granted_at=now,
            expires_at=now + timedelta(hours=6),
        )
        db.add(grant)
        await record_audit(
            db,
            actor_id=helper_user_id,
            action="location_access_granted",
            target_type="emergency_request",
            target_id=request_id,
            metadata={"purpose": "sos_assigned_response"},
        )

    await append_dispatch_event(
        db,
        request_id=request_id,
        actor_user_id=helper_user_id,
        event_type="sos.accepted",
        previous_state=prev_state,
        next_state="accepted",
        metadata={"assignment_role": "lead"},
    )
    await record_audit(
        db,
        actor_id=helper_user_id,
        action="sos_accepted",
        target_type="emergency_request",
        target_id=request_id,
    )
    await db.commit()
    await db.refresh(req)
    await db.refresh(assignment)
    if grant:
        await db.refresh(grant)
    return req, assignment, grant


async def revoke_location_grants(db: AsyncSession, request_id: str, helper_user_id: Optional[str] = None) -> None:
    now = utcnow()
    conds = [
        LocationAccessGrant.request_id == request_id,
        LocationAccessGrant.revoked_at.is_(None),
    ]
    if helper_user_id:
        conds.append(LocationAccessGrant.helper_user_id == helper_user_id)
    await db.execute(update(LocationAccessGrant).where(*conds).values(revoked_at=now))


async def check_sos_read_authorization(
    db: AsyncSession,
    *,
    req: EmergencyRequest,
    viewer: User,
) -> tuple[bool, bool]:
    """Returns (can_read_sos, can_view_precise_location)."""
    if viewer.id == req.requester_user_id:
        return True, True

    # Community coordinator for this community.
    if "coordinator" in (viewer.roles or []):
        coord_mem = (
            await db.execute(
                select(CommunityMembership).where(
                    CommunityMembership.user_id == viewer.id,
                    CommunityMembership.community_id == req.community_id,
                    CommunityMembership.member_role == "coordinator",
                    CommunityMembership.verification_status == "verified",
                )
            )
        ).scalar_one_or_none()
        if coord_mem:
            is_open = req.state not in TERMINAL_SOS_STATES
            return True, is_open

    # Assigned helper with an active, unrevoked location grant.
    assignment = (
        await db.execute(
            select(DispatchAssignment).where(
                DispatchAssignment.request_id == req.id,
                DispatchAssignment.helper_user_id == viewer.id,
                DispatchAssignment.state.in_(("accepted", "en_route", "arrived", "completed")),
            )
        )
    ).scalar_one_or_none()
    if assignment:
        now = utcnow()
        grant = (
            await db.execute(
                select(LocationAccessGrant).where(
                    LocationAccessGrant.request_id == req.id,
                    LocationAccessGrant.helper_user_id == viewer.id,
                    LocationAccessGrant.revoked_at.is_(None),
                )
            )
        ).scalar_one_or_none()
        can_see = bool(grant and _as_utc(grant.expires_at) and _as_utc(grant.expires_at) > now)
        return True, can_see

    # Trusted contact linked to requester when consent permits.
    consent = req.consent_snapshot or {}
    if consent.get("notify_trusted_contacts", False):
        tc = (
            await db.execute(
                select(TrustedContact).where(
                    TrustedContact.user_id == req.requester_user_id,
                    TrustedContact.linked_user_id == viewer.id,
                    TrustedContact.notify_on_sos.is_(True),
                )
            )
        ).scalar_one_or_none()
        if tc:
            return True, bool(tc.can_view_location)

    # Verified helper in same community viewing open request before acceptance: coarse area ONLY.
    hp = (
        await db.execute(
            select(HelperProfile).where(
                HelperProfile.user_id == viewer.id,
                HelperProfile.community_id == req.community_id,
                HelperProfile.verification_status == "verified",
            )
        )
    ).scalar_one_or_none()
    if hp and req.state in ACCEPTABLE_SOS_STATES:
        return True, False

    return False, False
