from datetime import datetime
from typing import Any, Optional

from pydantic import BaseModel


class ErrorDetail(BaseModel):
    code: str
    message: str
    request_id: str
    details: Optional[Any] = None


class ErrorResponse(BaseModel):
    error: ErrorDetail


class HealthResponse(BaseModel):
    status: str
    service: str
    timestamp: datetime
    checks: dict[str, str] = {}


class MagmaEnvelope(BaseModel):
    source: str = "MAGMA Indonesia, PVMBG"
    fetched_at: datetime
    source_published_at: Optional[datetime] = None
    stale: bool = False
    raw_reference: Optional[str] = None
    disclaimer: str = "NETRA SIAGA bukan kanal peringatan resmi PVMBG."
    data: Any
