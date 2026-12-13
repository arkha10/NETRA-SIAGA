from datetime import datetime
from typing import Any, Literal, Optional

from pydantic import BaseModel, Field


class TrainingModuleCreate(BaseModel):
    title: str = Field(..., min_length=3, max_length=200)
    description: str = Field(..., min_length=5)
    hazard_context: str = Field(..., min_length=2, max_length=60)
    language: str = Field("id", max_length=16)
    version: str = Field("1.0.0", max_length=20)
    lesson_json: dict[str, Any]
    source_refs: list[dict[str, Any]] = Field(default_factory=list)
    reviewer: Optional[str] = Field(None, max_length=150)


class TrainingModuleResponse(BaseModel):
    id: str
    title: str
    description: str
    hazard_context: str
    language: str
    version: str
    lesson_json: dict[str, Any]
    source_refs: list[dict[str, Any]]
    reviewer: Optional[str] = None
    status: str
    reviewed_at: Optional[datetime] = None
    created_at: datetime


class TrainingSessionCreate(BaseModel):
    module_id: str
    offline_origin: bool = False
    progress_json: dict[str, Any] = Field(default_factory=dict)


class TrainingSessionPatch(BaseModel):
    progress_json: Optional[dict[str, Any]] = None
    finished: Optional[bool] = None
    sync_state: Optional[Literal["synced", "pending_upload", "conflict"]] = None


class TrainingSessionResponse(BaseModel):
    id: str
    user_id: str
    module_id: str
    started_at: datetime
    finished_at: Optional[datetime] = None
    progress_json: dict[str, Any]
    offline_origin: bool
    sync_state: str
    updated_at: datetime


class TrainingAssessmentCreate(BaseModel):
    step_id: str = Field(..., min_length=1, max_length=80)
    outcome: Literal[
        "independent",
        "verbal_prompt",
        "physical_guidance",
        "not_yet_mastered",
        "not_assessed",
    ]
    note: Optional[str] = Field(None, max_length=500)


class TrainingAssessmentResponse(BaseModel):
    id: str
    session_id: str
    step_id: str
    outcome: str
    assessor_user_id: Optional[str] = None
    note: Optional[str] = None
    assessed_at: datetime
    disclaimer: str = (
        "Hasil ini hanya mencatat performa pada sesi latihan dan bukan sertifikasi kesiapan evakuasi."
    )


class RouteLandmarkDTO(BaseModel):
    id: Optional[str] = None
    sequence: int = Field(..., ge=1)
    latitude: Optional[float] = Field(None, ge=-90.0, le=90.0)
    longitude: Optional[float] = Field(None, ge=-180.0, le=180.0)
    landmark_text: str = Field(..., min_length=2, max_length=255)
    audio_cue: str = Field(..., min_length=2)
    access_notes: Optional[str] = None


class RouteRehearsalCreate(BaseModel):
    owner_user_id: Optional[str] = None
    title: str = Field(..., min_length=3, max_length=200)
    start_description: str = Field(..., min_length=3)
    end_description: str = Field(..., min_length=3)
    valid_days: int = Field(90, ge=1, le=365)
    access_notes: Optional[str] = None
    landmarks: list[RouteLandmarkDTO] = Field(default_factory=list)


class RouteRehearsalResponse(BaseModel):
    id: str
    community_id: str
    owner_user_id: Optional[str] = None
    title: str
    start_description: str
    end_description: str
    validation_status: str
    reviewer_user_id: Optional[str] = None
    reviewer_name: Optional[str] = None
    validated_at: Optional[datetime] = None
    valid_until: Optional[datetime] = None
    is_expired: bool
    access_notes: Optional[str] = None
    is_active: bool
    landmarks: list[RouteLandmarkDTO] = Field(default_factory=list)
    disclaimer: str = (
        "Rute latihan bukan jaminan jalur evakuasi aman dan tidak menggantikan tongkat putih atau instruktur O&M."
    )


class RouteCheckInRequest(BaseModel):
    landmark_sequence: int = Field(..., ge=1)
    note: Optional[str] = Field(None, max_length=300)


class AiDraftCreateRequest(BaseModel):
    draft_type: Literal["historical_audio_story", "plain_language_lesson", "practice_questions"]
    hazard_context: str = Field(..., min_length=2, max_length=60)
    magma_payload: dict[str, Any] = Field(default_factory=dict)
    approved_sop_text: str = Field(..., min_length=10, max_length=8000)
    source_refs: list[dict[str, Any]] = Field(..., min_length=1)


class AiDraftResponse(BaseModel):
    id: str
    draft_type: str
    input_refs: list[dict[str, Any]]
    model_name: str
    prompt_version: str
    output_text: str
    validation_warnings: list[str]
    status: str
    reviewer_user_id: Optional[str] = None
    reviewed_at: Optional[datetime] = None
    created_at: datetime
