from typing import Optional

from fastapi import APIRouter, Query, WebSocket, WebSocketDisconnect

from app.core.errors import AppError
from app.core.security import decode_jwt_token

router = APIRouter(tags=["Realtime WebSocket"])


@router.websocket("/ws")
async def websocket_endpoint(
    websocket: WebSocket,
    token: Optional[str] = Query(default=None),
) -> None:
    settings = websocket.app.state.settings
    cache = websocket.app.state.cache
    ws_manager = websocket.app.state.ws_manager

    raw_token = token
    if not raw_token:
        auth_header = websocket.headers.get("authorization", "")
        if auth_header.lower().startswith("bearer "):
            raw_token = auth_header.split(" ", 1)[1].strip()

    if not raw_token:
        await websocket.close(code=4401)
        return

    try:
        decoded = decode_jwt_token(raw_token, settings, expected_type="access")
        jti = decoded.get("jti")
        if jti and await cache.exists(f"revoked_jti:{jti}"):
            await websocket.close(code=4401)
            return
        user_id = decoded["sub"]
    except AppError:
        await websocket.close(code=4401)
        return

    await ws_manager.connect(user_id, websocket)
    try:
        while True:
            msg = await websocket.receive_text()
            if msg.strip().lower() == "ping":
                await websocket.send_text("pong")
    except WebSocketDisconnect:
        await ws_manager.disconnect(user_id, websocket)
