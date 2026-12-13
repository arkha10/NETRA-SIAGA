from datetime import datetime, timezone
from typing import Optional

from fastapi import APIRouter, Depends, Header
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_app_cache, get_app_settings, get_current_user, get_db
from app.core.cache import CachePort
from app.core.config import Settings
from app.core.errors import AppError
from app.core.security import (
    create_jwt_token,
    decode_jwt_token,
    hash_password,
    verify_password,
)
from app.models.identity import AccessibilityProfile, TrustedContact, User
from app.schemas.auth import (
    AccessibilityProfileDTO,
    LoginRequest,
    ProfilePatchRequest,
    RefreshRequest,
    RegisterRequest,
    TokenResponse,
    TrustedContactCreate,
    TrustedContactResponse,
    UserSummary,
)
from app.services.audit.logger import record_audit

router = APIRouter(tags=["Auth & Profile"])


def _user_summary(user: User) -> UserSummary:
    return UserSummary(
        id=user.id,
        username=user.username,
        display_name=user.display_name,
        roles=list(user.roles or []),
        is_active=user.is_active,
        created_at=user.created_at,
    )


@router.post("/auth/register", response_model=TokenResponse, status_code=201)
async def register(
    payload: RegisterRequest,
    db: AsyncSession = Depends(get_db),
    settings: Settings = Depends(get_app_settings),
) -> TokenResponse:
    existing = (
        await db.execute(select(User).where(User.username == payload.username.lower()))
    ).scalar_one_or_none()
    if existing:
        raise AppError("USERNAME_EXISTS", "Username is already registered", 409)

    user = User(
        username=payload.username.lower(),
        display_name=payload.display_name.strip(),
        password_hash=hash_password(payload.password),
        roles=[payload.role],
        is_active=True,
    )
    db.add(user)
    await db.flush()
    db.add(AccessibilityProfile(user_id=user.id))
    await record_audit(
        db,
        actor_id=user.id,
        action="user_registered",
        target_type="user",
        target_id=user.id,
        metadata={"role": payload.role},
    )
    await db.commit()
    await db.refresh(user)

    access, _jti, exp = create_jwt_token(user.id, user.roles, "access", settings)
    refresh, _rjti, _rexp = create_jwt_token(user.id, user.roles, "refresh", settings)
    return TokenResponse(
        access_token=access,
        refresh_token=refresh,
        expires_at=exp,
        user=_user_summary(user),
    )


@router.post("/auth/login", response_model=TokenResponse)
async def login(
    payload: LoginRequest,
    db: AsyncSession = Depends(get_db),
    settings: Settings = Depends(get_app_settings),
) -> TokenResponse:
    user = (
        await db.execute(select(User).where(User.username == payload.username.lower()))
    ).scalar_one_or_none()
    if not user or not verify_password(payload.password, user.password_hash):
        raise AppError("INVALID_CREDENTIALS", "Invalid username or password", 401)
    if not user.is_active:
        raise AppError("ACCOUNT_DISABLED", "User account is disabled", 403)

    access, _jti, exp = create_jwt_token(user.id, user.roles, "access", settings)
    refresh, _rjti, _rexp = create_jwt_token(user.id, user.roles, "refresh", settings)
    await record_audit(
        db,
        actor_id=user.id,
        action="user_login",
        target_type="user",
        target_id=user.id,
    )
    await db.commit()
    return TokenResponse(
        access_token=access,
        refresh_token=refresh,
        expires_at=exp,
        user=_user_summary(user),
    )


@router.post("/auth/refresh", response_model=TokenResponse)
async def refresh_token(
    payload: RefreshRequest,
    db: AsyncSession = Depends(get_db),
    settings: Settings = Depends(get_app_settings),
    cache: CachePort = Depends(get_app_cache),
) -> TokenResponse:
    decoded = decode_jwt_token(payload.refresh_token, settings, expected_type="refresh")
    jti = decoded.get("jti")
    if jti and await cache.exists(f"revoked_jti:{jti}"):
        raise AppError("TOKEN_REVOKED", "Refresh token has been revoked", 401)

    user = await db.get(User, decoded["sub"])
    if not user or not user.is_active:
        raise AppError("UNAUTHORIZED", "User account is inactive", 401)

    access, _ajti, exp = create_jwt_token(user.id, user.roles, "access", settings)
    refresh, _rjti, _rexp = create_jwt_token(user.id, user.roles, "refresh", settings)
    return TokenResponse(
        access_token=access,
        refresh_token=refresh,
        expires_at=exp,
        user=_user_summary(user),
    )


@router.post("/auth/logout")
async def logout(
    authorization: Optional[str] = Header(default=None),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    settings: Settings = Depends(get_app_settings),
    cache: CachePort = Depends(get_app_cache),
) -> dict[str, str]:
    if authorization and authorization.lower().startswith("bearer "):
        token = authorization.split(" ", 1)[1].strip()
        decoded = decode_jwt_token(token, settings, expected_type="access")
        jti = decoded.get("jti")
        exp = decoded.get("exp")
        if jti and exp:
            ttl = max(60, int(exp - datetime.now(timezone.utc).timestamp()))
            await cache.set_json(f"revoked_jti:{jti}", True, ttl_seconds=ttl)
    await record_audit(
        db,
        actor_id=user.id,
        action="user_logout",
        target_type="user",
        target_id=user.id,
    )
    await db.commit()
    return {"status": "logged_out"}


@router.get("/me", response_model=UserSummary)
async def get_me(user: User = Depends(get_current_user)) -> UserSummary:
    return _user_summary(user)


@router.patch("/me/profile", response_model=UserSummary)
async def patch_profile(
    payload: ProfilePatchRequest,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> UserSummary:
    if payload.display_name is not None:
        user.display_name = payload.display_name.strip()
    await record_audit(
        db,
        actor_id=user.id,
        action="profile_updated",
        target_type="user",
        target_id=user.id,
    )
    await db.commit()
    await db.refresh(user)
    return _user_summary(user)


@router.get("/me/accessibility", response_model=AccessibilityProfileDTO)
async def get_accessibility(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> AccessibilityProfileDTO:
    prof = (
        await db.execute(select(AccessibilityProfile).where(AccessibilityProfile.user_id == user.id))
    ).scalar_one_or_none()
    if not prof:
        prof = AccessibilityProfile(user_id=user.id)
        db.add(prof)
        await db.commit()
        await db.refresh(prof)
    return AccessibilityProfileDTO(
        preferred_communication=prof.preferred_communication,
        audio_rate=prof.audio_rate,
        volume=prof.volume,
        haptic_enabled=prof.haptic_enabled,
        preferred_guidance=prof.preferred_guidance,
        assistance_tags=list(prof.assistance_tags or []),
        assistive_devices=list(prof.assistive_devices or []),
        location_sharing_policy=prof.location_sharing_policy,
        home_label=prof.home_label,
        home_latitude=prof.home_latitude,
        home_longitude=prof.home_longitude,
        meeting_point_label=prof.meeting_point_label,
        meeting_point_latitude=prof.meeting_point_latitude,
        meeting_point_longitude=prof.meeting_point_longitude,
        updated_at=prof.updated_at,
    )


@router.put("/me/accessibility", response_model=AccessibilityProfileDTO)
async def put_accessibility(
    payload: AccessibilityProfileDTO,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> AccessibilityProfileDTO:
    prof = (
        await db.execute(select(AccessibilityProfile).where(AccessibilityProfile.user_id == user.id))
    ).scalar_one_or_none()
    if not prof:
        prof = AccessibilityProfile(user_id=user.id)
        db.add(prof)

    for field in (
        "preferred_communication",
        "audio_rate",
        "volume",
        "haptic_enabled",
        "preferred_guidance",
        "assistance_tags",
        "assistive_devices",
        "location_sharing_policy",
        "home_label",
        "home_latitude",
        "home_longitude",
        "meeting_point_label",
        "meeting_point_latitude",
        "meeting_point_longitude",
    ):
        setattr(prof, field, getattr(payload, field))

    await record_audit(
        db,
        actor_id=user.id,
        action="accessibility_profile_updated",
        target_type="accessibility_profile",
        target_id=user.id,
        metadata={"location_sharing_policy": prof.location_sharing_policy},
    )
    await db.commit()
    await db.refresh(prof)
    return AccessibilityProfileDTO(
        preferred_communication=prof.preferred_communication,
        audio_rate=prof.audio_rate,
        volume=prof.volume,
        haptic_enabled=prof.haptic_enabled,
        preferred_guidance=prof.preferred_guidance,
        assistance_tags=list(prof.assistance_tags or []),
        assistive_devices=list(prof.assistive_devices or []),
        location_sharing_policy=prof.location_sharing_policy,
        home_label=prof.home_label,
        home_latitude=prof.home_latitude,
        home_longitude=prof.home_longitude,
        meeting_point_label=prof.meeting_point_label,
        meeting_point_latitude=prof.meeting_point_latitude,
        meeting_point_longitude=prof.meeting_point_longitude,
        updated_at=prof.updated_at,
    )


@router.get("/me/trusted-contacts", response_model=list[TrustedContactResponse])
async def list_trusted_contacts(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> list[TrustedContactResponse]:
    rows = (
        await db.execute(select(TrustedContact).where(TrustedContact.user_id == user.id))
    ).scalars().all()
    return [
        TrustedContactResponse(
            id=r.id,
            contact_name=r.contact_name,
            contact_channel=r.contact_channel,
            relationship_label=r.relationship_label,
            linked_user_id=r.linked_user_id,
            notify_on_sos=r.notify_on_sos,
            can_view_location=r.can_view_location,
            created_at=r.created_at,
        )
        for r in rows
    ]


@router.post("/me/trusted-contacts", response_model=TrustedContactResponse, status_code=201)
async def create_trusted_contact(
    payload: TrustedContactCreate,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> TrustedContactResponse:
    tc = TrustedContact(
        user_id=user.id,
        contact_name=payload.contact_name.strip(),
        contact_channel=payload.contact_channel.strip(),
        relationship_label=payload.relationship_label.strip(),
        linked_user_id=payload.linked_user_id,
        notify_on_sos=payload.notify_on_sos,
        can_view_location=payload.can_view_location,
    )
    db.add(tc)
    await record_audit(
        db,
        actor_id=user.id,
        action="trusted_contact_added",
        target_type="trusted_contact",
        metadata={"notify_on_sos": tc.notify_on_sos, "can_view_location": tc.can_view_location},
    )
    await db.commit()
    await db.refresh(tc)
    return TrustedContactResponse(
        id=tc.id,
        contact_name=tc.contact_name,
        contact_channel=tc.contact_channel,
        relationship_label=tc.relationship_label,
        linked_user_id=tc.linked_user_id,
        notify_on_sos=tc.notify_on_sos,
        can_view_location=tc.can_view_location,
        created_at=tc.created_at,
    )


@router.delete("/me/trusted-contacts/{contact_id}")
async def delete_trusted_contact(
    contact_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, str]:
    tc = await db.get(TrustedContact, contact_id)
    if not tc or tc.user_id != user.id:
        raise AppError("CONTACT_NOT_FOUND", "Trusted contact not found", 404)
    await db.delete(tc)
    await record_audit(
        db,
        actor_id=user.id,
        action="trusted_contact_deleted",
        target_type="trusted_contact",
        target_id=contact_id,
    )
    await db.commit()
    return {"status": "deleted"}
