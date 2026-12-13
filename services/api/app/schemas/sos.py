from datetime import datetime
from typing import Any, Literal, Optional

from pydantic import AliasChoices, BaseModel, Field


SOSState = Literal[
    "created",
    "queued",
    "notified",
    "accepted",
    "en_route",
    "arrived",
    "assistance_confirmed",
    "completed",
    "cancelled",
    "expired",
    "failed_to_send",
    "escalated",
    "reassigned",
]


class SOSConsent(BaseModel):
    share_precise_location_with_assigned_helpers: bool = True
    notify_trusted_contacts: bool = True


class SOSCreateRequest(BaseModel):
    community_id: Optional[str] = None
    latitude: Optional[float] = Field(None, ge=-90.0, le=90.0)
    longitude: Optional[float] = Field(None, ge=-180.0, le=180.0)
    location_accuracy_m: Optional[float] = Field(
        None,
        ge=0.0,
        le=50000.0,
        validation_alias=AliasChoices("location_accuracy_m", "accuracy_m"),
    )
    location_source: Literal[
        "gps_current",
        "last_known_cached",
        "saved_home",
        "saved_meeting_point",
        "unavailable",
    ] = "gps_current"
    coarse_area_label: Optional[str] = Field(None, max_length=180)
    assistance_tags: list[str] = Field(default_factory=list, max_length=20)
    user_note: Optional[str] = Field(None, max_length=500)
    note_audio_local_id: Optional[str] = Field(None, max_length=120)
    consent: SOSConsent = Field(default_factory=SOSConsent)
    idempotency_key: str = Field(..., min_length=4, max_length=120)


class AssignmentSummary(BaseModel):
    id: str
    helper_user_id: str
    helper_display_name: Optional[str] = None
    assignment_role: str
    state: str
    accepted_at: Optional[datetime] = None
    en_route_at: Optional[datetime] = None
    arrived_at: Optional[datetime] = None
    completed_at: Optional[datetime] = None


class SOSResponse(BaseModel):
    id: str
    requester_user_id: str
    requester_display_name: Optional[str] = None
    community_id: str
    state: SOSState
    coarse_area_label: str
    location_source: str
    location_accuracy_m: Optional[float] = None
    location_captured_at: datetime
    precise_location_visible: bool
    latitude: Optional[float] = None
    longitude: Optional[float] = None
    assistance_tags: list[str]
    user_note: Optional[str] = None
    consent_snapshot: dict[str, Any]
    idempotency_key: str
    matched_helper_count: int = 0
    active_assignment: Optional[AssignmentSummary] = None
    created_at: datetime
    updated_at: datetime
    expires_at: Optional[datetime] = None
    completed_at: Optional[datetime] = None


class SOSHelperInboxItem(BaseModel):
    request_id: str
    community_id: str
    state: SOSState
    coarse_area_label: str
    approximate_distance_m: Optional[float] = None
    approximate_distance_band: Optional[str] = None
    assistance_tags: list[str]
    created_at: datetime
    is_assigned_to_me: bool = False
    assignment_state: Optional[str] = None


class HelperDeclineRequest(BaseModel):
    reason: Optional[str] = Field(None, max_length=255)


class HelperIssueReportRequest(BaseModel):
    issue_code: Literal[
        "unable_to_reach",
        "unsafe_to_approach",
        "wrong_location",
        "needs_more_support",
    ]
    note: Optional[str] = Field(None, max_length=500)


class SOSActionNoteRequest(BaseModel):
    note: Optional[str] = Field(None, max_length=500)


class CoordinatorReassignRequest(BaseModel):
    reason: Optional[str] = Field(None, max_length=255)
    target_helper_user_id: Optional[str] = None


class DispatchEventResponse(BaseModel):
    id: str
    request_id: str
    actor_user_id: Optional[str] = None
    event_type: str
    previous_state: Optional[str] = None
    next_state: Optional[str] = None
    timestamp: datetime
    metadata: dict[str, Any] = Field(default_factory=dict)
