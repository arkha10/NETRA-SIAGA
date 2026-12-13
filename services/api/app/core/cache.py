import asyncio
import json
import time
from abc import ABC, abstractmethod
from typing import Any, Optional

import redis.asyncio as aioredis


class CachePort(ABC):
    @abstractmethod
    async def get_json(self, key: str) -> Optional[Any]:
        ...

    @abstractmethod
    async def set_json(self, key: str, value: Any, ttl_seconds: int) -> None:
        ...

    @abstractmethod
    async def delete(self, key: str) -> None:
        ...

    @abstractmethod
    async def exists(self, key: str) -> bool:
        ...

    @abstractmethod
    async def incr_window(self, key: str, ttl_seconds: int) -> int:
        ...

    @abstractmethod
    async def ping(self) -> bool:
        ...

    @abstractmethod
    async def close(self) -> None:
        ...


class InMemoryTTLCache(CachePort):
    """Thread/async-safe local cache used in dev/tests or when Valkey is not configured."""

    def __init__(self) -> None:
        self._store: dict[str, tuple[float, Any]] = {}
        self._lock = asyncio.Lock()

    async def get_json(self, key: str) -> Optional[Any]:
        async with self._lock:
            item = self._store.get(key)
            if not item:
                return None
            expires_at, raw = item
            if time.monotonic() >= expires_at:
                self._store.pop(key, None)
                return None
            return json.loads(raw)

    async def set_json(self, key: str, value: Any, ttl_seconds: int) -> None:
        async with self._lock:
            self._store[key] = (time.monotonic() + max(1, ttl_seconds), json.dumps(value))

    async def delete(self, key: str) -> None:
        async with self._lock:
            self._store.pop(key, None)

    async def exists(self, key: str) -> bool:
        return (await self.get_json(key)) is not None

    async def incr_window(self, key: str, ttl_seconds: int) -> int:
        async with self._lock:
            now = time.monotonic()
            item = self._store.get(key)
            if not item or now >= item[0]:
                self._store[key] = (now + max(1, ttl_seconds), "1")
                return 1
            count = int(item[1]) + 1
            self._store[key] = (item[0], str(count))
            return count

    async def ping(self) -> bool:
        return True

    async def close(self) -> None:
        async with self._lock:
            self._store.clear()


class ValkeyCache(CachePort):
    def __init__(self, url: str) -> None:
        self._client = aioredis.from_url(url, decode_responses=True)

    async def get_json(self, key: str) -> Optional[Any]:
        raw = await self._client.get(key)
        return json.loads(raw) if raw is not None else None

    async def set_json(self, key: str, value: Any, ttl_seconds: int) -> None:
        await self._client.set(key, json.dumps(value), ex=max(1, ttl_seconds))

    async def delete(self, key: str) -> None:
        await self._client.delete(key)

    async def exists(self, key: str) -> bool:
        return bool(await self._client.exists(key))

    async def incr_window(self, key: str, ttl_seconds: int) -> int:
        val = await self._client.incr(key)
        if val == 1:
            await self._client.expire(key, max(1, ttl_seconds))
        return int(val)

    async def ping(self) -> bool:
        try:
            return bool(await self._client.ping())
        except Exception:
            return False

    async def close(self) -> None:
        await self._client.aclose()


def create_cache(valkey_url: str) -> CachePort:
    if valkey_url.startswith(("redis://", "rediss://")):
        return ValkeyCache(valkey_url)
    return InMemoryTTLCache()
