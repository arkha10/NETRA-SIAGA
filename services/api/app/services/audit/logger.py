from typing import Any, Optional

from sqlalchemy.ext.asyncio import AsyncSession

from app.core.logging import redact_sensitive, request_id_ctx
from app.models.magma_audit import AuditLog


async def record_audit(
    db: AsyncSession,
    *,
    actor_id: Optional[str],
    action: str,
    target_type: str,
    target_id: Optional[str] = None,
    metadata: Optional[dict[str, Any]] = None,
) -> AuditLog:
    safe_meta = redact_sensitive(metadata or {})
    entry = AuditLog(
        actor_id=actor_id,
        action=action,
        target_type=target_type,
        target_id=target_id,
        request_id=request_id_ctx.get(),
        metadata_json=safe_meta,
    )
    db.add(entry)
    return entry
