import contextvars
import json
import logging
import sys
from datetime import datetime, timezone
from typing import Any

request_id_ctx: contextvars.ContextVar[str] = contextvars.ContextVar("request_id", default="-")

REDACTED_KEYS = {
    "password",
    "password_hash",
    "token",
    "access_token",
    "refresh_token",
    "secret",
    "secret_key",
    "magma_secret_key",
    "magma_app_id",
    "app_id",
    "authorization",
    "latitude",
    "longitude",
    "lat",
    "lng",
    "phone",
    "email",
    "contact_channel",
    "jwt_secret",
}


def redact_sensitive(obj: Any) -> Any:
    """Recursively strips secrets and precise location/PII keys before logging."""
    if isinstance(obj, dict):
        return {
            k: ("[REDACTED]" if str(k).lower() in REDACTED_KEYS else redact_sensitive(v))
            for k, v in obj.items()
        }
    if isinstance(obj, list):
        return [redact_sensitive(v) for v in obj]
    return obj


class StructuredJsonFormatter(logging.Formatter):
    def format(self, record: logging.LogRecord) -> str:
        payload: dict[str, Any] = {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "level": record.levelname,
            "logger": record.name,
            "request_id": request_id_ctx.get(),
            "message": record.getMessage(),
        }
        extra_data = getattr(record, "extra_data", None)
        if isinstance(extra_data, dict):
            payload["data"] = redact_sensitive(extra_data)
        if record.exc_info and record.exc_info[0]:
            payload["exception"] = record.exc_info[0].__name__
        return json.dumps(payload, ensure_ascii=False)


def configure_logging(level: int = logging.INFO) -> None:
    handler = logging.StreamHandler(sys.stdout)
    handler.setFormatter(StructuredJsonFormatter())
    root = logging.getLogger()
    root.handlers = [handler]
    root.setLevel(level)
