import asyncio
import logging
from datetime import datetime, timedelta, timezone
from typing import Optional

import httpx

from app.core.cache import CachePort
from app.core.config import Settings
from app.core.errors import AppError

logger = logging.getLogger("netra.magma.auth")

TOKEN_CACHE_KEY = "magma:bearer_token_state"
LOGIN_COOLDOWN_SECONDS = 3600  # MAGMA allows at most 1 successful login per hour per app_id.


def _parse_expired_at(raw: Optional[str]) -> datetime:
    if not raw:
        return datetime.now(timezone.utc) + timedelta(hours=12)
    try:
        # MAGMA docs state expired_at expires at 00:00 UTC the next day when date-only.
        if len(raw.strip()) == 10:
            d = datetime.strptime(raw.strip(), "%Y-%m-%d").replace(tzinfo=timezone.utc)
            return d + timedelta(days=1)
        dt = datetime.fromisoformat(raw.replace("Z", "+00:00"))
        return dt if dt.tzinfo else dt.replace(tzinfo=timezone.utc)
    except ValueError:
        return datetime.now(timezone.utc) + timedelta(hours=12)


class MagmaTokenProvider:
    """Single-flight MAGMA bearer token manager obeying the 1 login/hour rule."""

    def __init__(
        self,
        settings: Settings,
        cache: CachePort,
        http_client: Optional[httpx.AsyncClient] = None,
    ) -> None:
        self.settings = settings
        self.cache = cache
        self._http_client = http_client
        self._lock = asyncio.Lock()
        self._token: Optional[str] = None
        self._expires_at: Optional[datetime] = None
        self._last_login_at: Optional[datetime] = None
        self._cooldown_until: Optional[datetime] = None
        self.login_count: int = 0

    def status_summary(self) -> dict:
        now = datetime.now(timezone.utc)
        return {
            "configured": self.settings.magma_credentials_configured,
            "has_cached_token": bool(self._token and self._expires_at and self._expires_at > now),
            "expires_at": self._expires_at.isoformat() if self._expires_at else None,
            "last_login_at": self._last_login_at.isoformat() if self._last_login_at else None,
            "login_count": self.login_count,
        }

    async def invalidate(self) -> None:
        async with self._lock:
            self._token = None
            self._expires_at = None
            await self.cache.delete(TOKEN_CACHE_KEY)

    async def get_token(self) -> str:
        if not self.settings.magma_credentials_configured:
            raise AppError(
                "MAGMA_CREDENTIALS_UNCONFIGURED",
                "MAGMA backend credentials are not configured on this server",
                503,
            )

        now = datetime.now(timezone.utc)
        if self._token and self._expires_at and self._expires_at > now + timedelta(seconds=60):
            return self._token

        async with self._lock:
            now = datetime.now(timezone.utc)
            if self._token and self._expires_at and self._expires_at > now + timedelta(seconds=60):
                return self._token

            cached = await self.cache.get_json(TOKEN_CACHE_KEY)
            if cached and cached.get("token") and cached.get("expires_at"):
                exp = _parse_expired_at(cached["expires_at"])
                if exp > now + timedelta(seconds=60):
                    self._token = cached["token"]
                    self._expires_at = exp
                    return self._token

            if self._cooldown_until and now < self._cooldown_until:
                wait_s = int((self._cooldown_until - now).total_seconds())
                raise AppError(
                    "MAGMA_LOGIN_COOLDOWN",
                    f"MAGMA login is in cooldown for {wait_s}s to comply with rate limits",
                    429,
                )

            if self._last_login_at and (now - self._last_login_at).total_seconds() < LOGIN_COOLDOWN_SECONDS:
                raise AppError(
                    "MAGMA_LOGIN_LIMIT_GUARD",
                    "MAGMA login limit (1/hour) reached; reuse existing token or wait for cooldown",
                    429,
                )

            return await self._perform_login(now)

    async def _perform_login(self, now: datetime) -> str:
        url = f"{self.settings.magma_base_url.rstrip('/')}/login/stakeholder"
        params = {
            "app_id": self.settings.magma_app_id,
            "secret_key": self.settings.magma_secret_key,
        }
        own_client = self._http_client is None
        client = self._http_client or httpx.AsyncClient(timeout=15.0)
        try:
            resp = await client.post(url, params=params)
        except httpx.HTTPError as exc:
            logger.warning("magma_login_network_error")
            raise AppError("MAGMA_UNAVAILABLE", "Unable to reach MAGMA login endpoint", 502) from exc
        finally:
            if own_client:
                await client.aclose()

        if resp.status_code == 429:
            retry_after = int(resp.headers.get("Retry-After", "3600"))
            self._cooldown_until = now + timedelta(seconds=max(60, retry_after))
            raise AppError("MAGMA_LOGIN_RATE_LIMITED", "MAGMA login rate limit exceeded", 429)

        if resp.status_code in (401, 403):
            # Back off 10 minutes on auth failure to prevent hitting the 10 failed attempts/hour lock.
            self._cooldown_until = now + timedelta(minutes=10)
            logger.error("magma_login_rejected", extra={"extra_data": {"status_code": resp.status_code}})
            raise AppError(
                "MAGMA_AUTH_FAILED",
                "MAGMA credentials were rejected or expired on upstream server",
                502,
            )

        if resp.status_code >= 400:
            raise AppError("MAGMA_LOGIN_ERROR", f"MAGMA login returned HTTP {resp.status_code}", 502)

        body = resp.json()
        token = body.get("token") or (body.get("data") or {}).get("token")
        if not token:
            raise AppError("MAGMA_LOGIN_MALFORMED", "MAGMA login response missing token", 502)

        raw_exp = body.get("expired_at") or (body.get("data") or {}).get("expired_at")
        expires_at = _parse_expired_at(raw_exp)
        self._token = token
        self._expires_at = expires_at
        self._last_login_at = now
        self.login_count += 1

        ttl = max(300, int((expires_at - now).total_seconds()))
        await self.cache.set_json(
            TOKEN_CACHE_KEY,
            {"token": token, "expires_at": expires_at.isoformat()},
            ttl_seconds=ttl,
        )
        return token
