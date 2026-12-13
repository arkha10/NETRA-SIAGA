from datetime import datetime
from typing import Any, Literal, Optional

from pydantic import BaseModel, Field


class CommunityJoinRequest(BaseModel):
    invite_code: str = Field(..., min_length=4, max_length=64)
    member_role: Literal["blind_user", "helper", "trusted_contact"] = "blind_user"


class CommunityMembershipResponse(BaseModel):
    community_id: str
    community_name: str
    province_name: Optional[str] = None
    city_name: Optional[str] = None
    district_name: Optional[str] = None
    default_helper_radius_m: int
    member_role: str
    verification_status: str
    verified_at: Optional[datetime] = None


class HelperProfileCreate(BaseModel):
    community_id: Optional[str] = None
    skills: list[str] = Field(default_factory=list, max_length=20)
    can_transport: bool = False
    transport_notes: Optional[str] = Field(None, max_length=255)
    service_radius_m: int = Field(2000, ge=200, le=20000)
    latitude: Optional[float] = Field(None, ge=-90.0, le=90.0)
    longitude: Optional[float] = Field(None, ge=-180.0, le=180.0)


class HelperProfileResponse(BaseModel):
    id: str
    user_id: str
    display_name: Optional[str] = None
    community_id: str
    skills: list[str]
    can_transport: bool
    transport_notes: Optional[str] = None
    service_radius_m: int
    availability: str
    verification_status: str
    last_available_at: Optional[datetime] = None
    updated_at: datetime


class HelperAvailabilityPatch(BaseModel):
    community_id: Optional[str] = None
    availability: Literal["available", "unavailable"]
    latitude: Optional[float] = Field(None, ge=-90.0, le=90.0)
    longitude: Optional[float] = Field(None, ge=-180.0, le=180.0)


class CoordinatorVerifyRequest(BaseModel):
    decision: Literal["verified", "rejected"] = "verified"
    note: Optional[str] = Field(None, max_length=255)


class CoordinatorInviteCodeResponse(BaseModel):
    community_id: str
    community_name: str
    invite_code: str


class FacilityCreate(BaseModel):
    name: str = Field(..., min_length=2, max_length=200)
    category: str = Field(..., min_length=2, max_length=60)
    latitude: float = Field(..., ge=-90.0, le=90.0)
    longitude: float = Field(..., ge=-180.0, le=180.0)
    accessibility_attributes: dict[str, Any] = Field(default_factory=dict)
    source: str = Field("community_survey", max_length=120)
    verification_status: Literal["pending", "verified", "needs_review"] = "verified"


class FacilityResponse(BaseModel):
    id: str
    community_id: str
    name: str
    category: str
    latitude: float
    longitude: float
    accessibility_attributes: dict[str, Any]
    source: str
    verification_status: str
    last_verified_at: Optional[datetime] = None
    created_at: datetime
