from datetime import datetime
from typing import Literal, Optional

from pydantic import BaseModel, Field


PublicRole = Literal["blind_user", "helper", "trusted_contact"]


class RegisterRequest(BaseModel):
    username: str = Field(..., min_length=3, max_length=120, pattern=r"^[a-zA-Z0-9_.\-@]+$")
    display_name: str = Field(..., min_length=1, max_length=150)
    password: str = Field(..., min_length=8, max_length=128)
    role: PublicRole = "blind_user"


class LoginRequest(BaseModel):
    username: str = Field(..., min_length=1, max_length=120)
    password: str = Field(..., min_length=1, max_length=128)


class RefreshRequest(BaseModel):
    refresh_token: str = Field(..., min_length=10)


class UserSummary(BaseModel):
    id: str
    username: str
    display_name: str
    roles: list[str]
    is_active: bool
    created_at: datetime


class TokenResponse(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "Bearer"
    expires_at: datetime
    user: UserSummary


class ProfilePatchRequest(BaseModel):
    display_name: Optional[str] = Field(None, min_length=1, max_length=150)


class AccessibilityProfileDTO(BaseModel):
    preferred_communication: str = Field("audio_and_haptic", max_length=60)
    audio_rate: float = Field(1.0, ge=0.5, le=2.5)
    volume: float = Field(0.9, ge=0.0, le=1.0)
    haptic_enabled: bool = True
    preferred_guidance: str = Field("verbal_then_elbow", max_length=120)
    assistance_tags: list[str] = Field(default_factory=list, max_length=20)
    assistive_devices: list[str] = Field(default_factory=list, max_length=10)
    location_sharing_policy: Literal[
        "sos_assigned_helper_only",
        "sos_helper_and_trusted_contacts",
        "never_auto_share",
    ] = "sos_assigned_helper_only"
    home_label: Optional[str] = Field(None, max_length=180)
    home_latitude: Optional[float] = Field(None, ge=-90.0, le=90.0)
    home_longitude: Optional[float] = Field(None, ge=-180.0, le=180.0)
    meeting_point_label: Optional[str] = Field(None, max_length=180)
    meeting_point_latitude: Optional[float] = Field(None, ge=-90.0, le=90.0)
    meeting_point_longitude: Optional[float] = Field(None, ge=-180.0, le=180.0)
    updated_at: Optional[datetime] = None


class TrustedContactCreate(BaseModel):
    contact_name: str = Field(..., min_length=1, max_length=150)
    contact_channel: str = Field(..., min_length=3, max_length=120)
    relationship_label: str = Field(..., min_length=1, max_length=80)
    linked_user_id: Optional[str] = None
    notify_on_sos: bool = True
    can_view_location: bool = False


class TrustedContactResponse(BaseModel):
    id: str
    contact_name: str
    contact_channel: str
    relationship_label: str
    linked_user_id: Optional[str] = None
    notify_on_sos: bool
    can_view_location: bool
    created_at: datetime
