import asyncio
import logging
import uuid
from datetime import datetime, timezone
from typing import Any, Optional

import httpx
from fastapi import WebSocket

logger = logging.getLogger("netra.ws")


def build_ws_event(
    *,
    event_type: str,
    community_id: str,
    resource_id: str,
    payload: dict[str, Any],
) -> dict[str, Any]:
    return {
        "event_id": str(uuid.uuid4()),
        "event_type": event_type,
        "occurred_at": datetime.now(timezone.utc).isoformat(),
        "community_id": community_id,
        "resource_id": resource_id,
        "payload": payload,
    }


class WebSocketManager:
    """Manages authenticated user connections; delivers role-filtered payloads only."""

    def __init__(self) -> None:
        self._user_sockets: dict[str, set[WebSocket]] = {}
        self._lock = asyncio.Lock()

    async def connect(self, user_id: str, websocket: WebSocket) -> None:
        await websocket.accept()
        async with self._lock:
            self._user_sockets.setdefault(user_id, set()).add(websocket)

    async def disconnect(self, user_id: str, websocket: WebSocket) -> None:
        async with self._lock:
            sockets = self._user_sockets.get(user_id)
            if sockets:
                sockets.discard(websocket)
                if not sockets:
                    self._user_sockets.pop(user_id, None)

    async def send_to_user(self, user_id: str, event: dict[str, Any]) -> bool:
        async with self._lock:
            sockets = list(self._user_sockets.get(user_id, set()))
        if not sockets:
            return False
        delivered = False
        stale: list[WebSocket] = []
        for ws in sockets:
            try:
                await ws.send_json(event)
                delivered = True
            except Exception:
                stale.append(ws)
        for ws in stale:
            await self.disconnect(user_id, ws)
        return delivered

    async def send_to_users(self, user_ids: list[str], event: dict[str, Any]) -> int:
        count = 0
        for uid in set(user_ids):
            if await self.send_to_user(uid, event):
                count += 1
        return count


class OptionalNtfyAdapter:
    """Optional self-hosted ntfy/UnifiedPush adapter; disabled unless NTFY_ENABLED=true."""

    def __init__(self, enabled: bool, base_url: str) -> None:
        self.enabled = enabled
        self.base_url = base_url.rstrip("/")

    async def publish(self, topic: str, title: str, message: str) -> str:
        # Before acceptance, never place precise coordinates in push notifications.
        if not self.enabled:
            return "disabled"
        try:
            async with httpx.AsyncClient(timeout=5.0) as client:
                resp = await client.post(
                    f"{self.base_url}/{topic}",
                    content=message.encode("utf-8"),
                    headers={"Title": title},
                )
            return "sent_to_server" if resp.status_code < 300 else "failed"
        except Exception:
            logger.warning("ntfy_publish_failed")
            return "failed"
