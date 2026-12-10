"""
ml/api/schemas.py

Pydantic schemas for the TruckLink AI Recommendation API and
Admin-Managed Broker & Driver Account API.
"""

import re
from typing import List, Optional, Literal, Dict, Any
from pydantic import BaseModel, Field, field_validator
from training.feature_engineering import CANONICAL_VEHICLE_TYPES, CANONICAL_CARGO_TYPES
from inference.feature_builder import normalize_vehicle_string

EMAIL_REGEX = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


# ─────────────────────────────────────────────────────────────────────────────
# Recommendation Schemas
# ─────────────────────────────────────────────────────────────────────────────

class RecommendationRequest(BaseModel):
    user_uid: str = Field(..., description="Firebase UID of the requesting shipper/user")
    pickup_lat: float = Field(..., ge=-90.0, le=90.0, description="Pickup latitude in degrees")
    pickup_lng: float = Field(..., ge=-180.0, le=180.0, description="Pickup longitude in degrees")
    required_vehicle_type: str = Field(..., description="Canonical vehicle type required for transportation")
    drop_lat: Optional[float] = Field(None, ge=-90.0, le=90.0, description="Optional dropoff latitude")
    drop_lng: Optional[float] = Field(None, ge=-180.0, le=180.0, description="Optional dropoff longitude")
    cargo_type: Optional[str] = Field(None, description="Optional canonical cargo type")
    weight: Optional[float] = Field(None, ge=0.0, description="Cargo weight in kg")
    quantity: Optional[int] = Field(None, ge=0, description="Cargo units")
    request_id: Optional[str] = Field(None, description="Optional draft order/request identifier")

    @field_validator("required_vehicle_type")
    @classmethod
    def validate_vehicle_type(cls, val: str) -> str:
        norm = normalize_vehicle_string(val)
        if norm not in CANONICAL_VEHICLE_TYPES:
            raise ValueError(
                f"Invalid vehicle_type '{val}'. Must be one of canonical types: {CANONICAL_VEHICLE_TYPES}"
            )
        return norm

    @field_validator("cargo_type")
    @classmethod
    def validate_cargo_type(cls, val: Optional[str]) -> Optional[str]:
        if val is None or not val.strip():
            return None
        clean = val.strip().title()
        if clean not in CANONICAL_CARGO_TYPES and clean != "Other":
            return "Other"
        return clean


class BrokerRecommendationItem(BaseModel):
    rank: int = Field(..., ge=1, le=10, description="1-indexed recommendation position")
    broker_id: str
    broker_name: str
    broker_phone: Optional[str] = ""
    broker_location: Optional[str] = ""
    broker_photo_url: Optional[str] = ""
    broker_rating: float = Field(..., ge=0.0, le=5.0)
    total_reviews: int = Field(default=0)
    nearest_driver_distance_km: float = Field(..., description="Straight-line Haversine distance (km) to nearest available eligible driver")
    avg_driver_distance_km: Optional[float] = Field(default=None, description="Straight-line Haversine average distance (km) across available matching drivers")
    active_drivers_count: int = Field(..., description="Count of eligible online drivers in broker fleet")
    active_orders_count: int = Field(default=0, description="Live count of active orders currently handled by this broker")
    recommendation_score: float = Field(..., ge=0.0, le=1.0, description="Combined AI + priority suitability score")
    ml_score: Optional[float] = Field(default=None, ge=0.0, le=1.0, description="ML model predicted suitability probability")
    priority_score: Optional[float] = Field(default=None, ge=0.0, le=1.0, description="Configured multi-factor priority weighted score")
    required_vehicle_type: str
    reason_codes: List[str] = Field(default_factory=list, description="Machine explainable reason codes")
    recommendation_tags: List[str] = Field(default_factory=list, description="Actual metric explanation tags")
    recommendation_summary: str = Field(default="", description="Human-readable recommendation sentence grounded in actual metrics")
    actual_metrics: Dict[str, Any] = Field(default_factory=dict, description="Verified raw broker & driver metrics (null if unavailable)")
    ranking_explanation: List[str] = Field(default_factory=list, description="Human-readable grounded ranking reasons")
    score_breakdown: Dict[str, Any] = Field(default_factory=dict, description="Factor-by-factor normalized weights and contributions")
    distance_metric: str = Field(default="straight_line_haversine_km", description="Explicit distance calculation method")
    model_version: str
    is_verified: bool = Field(default=False, description="Whether the broker is a verified partner")
    completed_requests: int = Field(default=0, description="Broker completed shipment count")
    total_requests: int = Field(default=0, description="Broker total shipment count")
    completion_rate: float = Field(default=0.0, description="Broker historical completion rate percentage")
    acceptance_rate: float = Field(default=0.0, description="Broker historical acceptance rate percentage")
    cancellation_rate: Optional[float] = Field(default=None, description="Broker historical cancellation rate percentage")
    avg_response_time_minutes: Optional[float] = Field(default=None, description="Average broker response time in minutes if tracked")


class RecommendationResponse(BaseModel):
    success: bool
    count: int
    total_eligible_brokers: int
    ai_executed: bool = Field(
        default=True,
        description="False when no eligible brokers/drivers passed pre-filtering and ML inference was skipped.",
    )
    recommendations: List[BrokerRecommendationItem]
    model_version: str
    ranking_weights_percent: Optional[Dict[str, float]] = None
    message: Optional[str] = None


class HealthResponse(BaseModel):
    status: str
    model_loaded: bool
    model_version: str
    artifact_version: Optional[str] = None
    model_type: Optional[str] = None
    firestore_connected: bool
    canonical_vehicle_types: List[str]
    ranking_weights_percent: Optional[Dict[str, float]] = None
    # Final ranking actually used for /recommend (additive fields).
    ranking_strategy: Optional[str] = None
    hybrid_weights_percent: Optional[Dict[str, float]] = None


# ─────────────────────────────────────────────────────────────────────────────
# Admin Account Management Schemas
# ─────────────────────────────────────────────────────────────────────────────

def _validate_email_value(val: str) -> str:
    cleaned = val.strip().lower()
    if not EMAIL_REGEX.match(cleaned):
        raise ValueError("Please provide a valid email address.")
    return cleaned


def _validate_password_value(val: Optional[str]) -> Optional[str]:
    if val is None or val == "":
        return None
    if len(val) < 8:
        raise ValueError("Password must be at least 8 characters long.")
    return val


class CreateBrokerRequest(BaseModel):
    name: str = Field(..., min_length=2, max_length=120, description="Contact person or broker display name")
    company_name: Optional[str] = Field(None, max_length=160, description="Brokerage / company name")
    email: str = Field(..., description="Authentication email address")
    phone: str = Field(..., min_length=7, max_length=30, description="Contact phone number")
    password: Optional[str] = Field(None, description="Initial password (min 8 chars) if not auto-generated")
    generate_password: bool = Field(default=False, description="Generate a secure temporary password server-side")
    address: Optional[str] = Field("", max_length=250)
    city: Optional[str] = Field("", max_length=100)
    is_verified: bool = Field(default=True, description="Mark broker as verified partner")
    auto_verify_email: bool = Field(default=True, description="Set Firebase Auth emailVerified=true")
    status: Literal["active", "online", "blocked"] = Field(default="online")

    @field_validator("email")
    @classmethod
    def check_email(cls, val: str) -> str:
        return _validate_email_value(val)

    @field_validator("password")
    @classmethod
    def check_password(cls, val: Optional[str]) -> Optional[str]:
        return _validate_password_value(val)


class UpdateBrokerRequest(BaseModel):
    name: Optional[str] = Field(None, min_length=2, max_length=120)
    company_name: Optional[str] = Field(None, max_length=160)
    phone: Optional[str] = Field(None, min_length=7, max_length=30)
    address: Optional[str] = Field(None, max_length=250)
    city: Optional[str] = Field(None, max_length=100)
    is_verified: Optional[bool] = None
    status: Optional[Literal["active", "online", "offline", "blocked"]] = None


class CreateDriverRequest(BaseModel):
    name: str = Field(..., min_length=2, max_length=120)
    email: str = Field(..., description="Driver authentication email address")
    phone: str = Field(..., min_length=7, max_length=30)
    password: Optional[str] = Field(None, description="Initial password (min 8 chars) if not auto-generated")
    generate_password: bool = Field(default=False, description="Generate a secure temporary password server-side")
    vehicle_type: str = Field(..., description="Canonical TruckLink AI vehicle type")
    vehicle_number: str = Field(..., min_length=2, max_length=40, description="Vehicle registration plate number")
    vehicle_available: bool = Field(default=True)
    broker_id: Optional[str] = Field(None, description="Assigned Broker UID (optional)")
    cnic: Optional[str] = Field("", max_length=30)
    license_number: Optional[str] = Field("", max_length=50)
    auto_verify_email: bool = Field(default=True, description="Set Firebase Auth emailVerified=true")
    status: Literal["active", "blocked"] = Field(default="active")

    @field_validator("email")
    @classmethod
    def check_email(cls, val: str) -> str:
        return _validate_email_value(val)

    @field_validator("password")
    @classmethod
    def check_password(cls, val: Optional[str]) -> Optional[str]:
        return _validate_password_value(val)

    @field_validator("vehicle_type")
    @classmethod
    def check_vehicle_type(cls, val: str) -> str:
        norm = normalize_vehicle_string(val)
        if norm not in CANONICAL_VEHICLE_TYPES:
            raise ValueError(
                f"Invalid vehicle_type '{val}'. Must be one of: {CANONICAL_VEHICLE_TYPES}"
            )
        return norm


class UpdateDriverRequest(BaseModel):
    name: Optional[str] = Field(None, min_length=2, max_length=120)
    phone: Optional[str] = Field(None, min_length=7, max_length=30)
    vehicle_type: Optional[str] = None
    vehicle_number: Optional[str] = Field(None, min_length=2, max_length=40)
    vehicle_available: Optional[bool] = None
    broker_id: Optional[str] = None
    clear_broker: bool = Field(default=False, description="Set true to unassign driver from current broker")
    cnic: Optional[str] = Field(None, max_length=30)
    license_number: Optional[str] = Field(None, max_length=50)
    status: Optional[Literal["active", "blocked", "offline"]] = None

    @field_validator("vehicle_type")
    @classmethod
    def check_vehicle_type(cls, val: Optional[str]) -> Optional[str]:
        if val is None:
            return None
        norm = normalize_vehicle_string(val)
        if norm not in CANONICAL_VEHICLE_TYPES:
            raise ValueError(
                f"Invalid vehicle_type '{val}'. Must be one of: {CANONICAL_VEHICLE_TYPES}"
            )
        return norm


class ResetPasswordRequest(BaseModel):
    new_password: Optional[str] = Field(None, description="Explicit new password (min 8 chars)")
    generate_password: bool = Field(default=True, description="Generate a temporary secure password if new_password omitted")
    generate_reset_link: bool = Field(default=False, description="Also generate a Firebase password reset link")

    @field_validator("new_password")
    @classmethod
    def check_new_password(cls, val: Optional[str]) -> Optional[str]:
        return _validate_password_value(val)


class CreateShipperRequest(BaseModel):
    name: str = Field(..., min_length=2, max_length=120, description="User full name")
    email: str = Field(..., description="Authentication email address")
    phone: str = Field(..., min_length=7, max_length=30, description="Contact phone number")
    password: Optional[str] = Field(None, description="Initial password (min 8 chars) if not auto-generated")
    generate_password: bool = Field(default=False, description="Generate a secure temporary password server-side")
    auto_verify_email: bool = Field(default=True, description="Set Firebase Auth emailVerified=true")

    @field_validator("email")
    @classmethod
    def check_email(cls, val: str) -> str:
        return _validate_email_value(val)

    @field_validator("password")
    @classmethod
    def check_password(cls, val: Optional[str]) -> Optional[str]:
        return _validate_password_value(val)


class AdminAccountCreatedResponse(BaseModel):
    success: bool
    uid: str
    role: Literal["Broker", "Driver", "User"]
    email: str
    email_verified: bool
    temporary_password: Optional[str] = Field(
        None,
        description="Returned once upon creation if requested; never stored in Firestore.",
    )
    message: str


class AdminActionResponse(BaseModel):
    success: bool
    uid: str
    message: str
    temporary_password: Optional[str] = None
    reset_link: Optional[str] = None
    email_verified: Optional[bool] = None
    disabled: Optional[bool] = None


# ─── Admin routes replacing the never-deployed Cloud Functions (audit APP-09) ──

class SetAdminClaimRequest(BaseModel):
    target_uid: str = Field(..., min_length=1, max_length=128)
    role: Literal["admin", "moderator", "superadmin"] = "admin"
    email: Optional[str] = Field(None, max_length=254)
    display_name: Optional[str] = Field(None, max_length=120)


class BroadcastNotificationRequest(BaseModel):
    title: str = Field(..., min_length=1, max_length=120)
    message: str = Field(..., min_length=1, max_length=1000)
    target_audience: Literal["all", "users", "brokers", "drivers"] = "all"


class BroadcastNotificationResponse(BaseModel):
    success: bool
    notification_id: str
    total_sent: int
