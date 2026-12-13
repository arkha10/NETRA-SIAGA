from collections.abc import AsyncGenerator
from typing import Optional

from fastapi import Depends, Header, Request
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.cache import CachePort
from app.core.config import Settings
from app.core.errors import AppError
from app.core.security import decode_jwt_token
from app.models.identity import CommunityMembership, User
from app.services.notifications.ws_manager import WebSocketManager


def get_app_settings(request: Request) -> Settings:
    return request.app.state.settings


def get_app_cache(request: Request) -> CachePort:
    return request.app.state.cache


def get_ws_manager(request: Request) -> WebSocketManager:
    return request.app.state.ws_manager


async def get_db(request: Request) -> AsyncGenerator[AsyncSession, None]:
    session_factory = request.app.state.session_factory
    async with session_factory() as session:
        yield session


async def get_current_user(
    authorization: Optional[str] = Header(default=None),
    db: AsyncSession = Depends(get_db),
    settings: Settings = Depends(get_app_settings),
    cache: CachePort = Depends(get_app_cache),
) -> User:
    if not authorization or not authorization.lower().startswith("bearer "):
        raise AppError("UNAUTHORIZED", "Missing or malformed Authorization header", 401)
    token = authorization.split(" ", 1)[1].strip()
    payload = decode_jwt_token(token, settings, expected_type="access")
    jti = payload.get("jti")
    if jti and await cache.exists(f"revoked_jti:{jti}"):
        raise AppError("TOKEN_REVOKED", "Authentication token has been revoked", 401)
    user = await db.get(User, payload["sub"])
    if not user or not user.is_active:
        raise AppError("UNAUTHORIZED", "User account is inactive or missing", 401)
    return user


async def get_coordinator_community_ids(db: AsyncSession, user: User) -> list[str]:
    if "coordinator" not in (user.roles or []):
        raise AppError("FORBIDDEN", "Coordinator role is required", 403)
    stmt = select(CommunityMembership.community_id).where(
        CommunityMembership.user_id == user.id,
        CommunityMembership.member_role == "coordinator",
        CommunityMembership.verification_status == "verified",
    )
    comm_ids = list((await db.execute(stmt)).scalars().all())
    if not comm_ids:
        raise AppError("FORBIDDEN", "No verified coordinator community found", 403)
    return comm_ids
