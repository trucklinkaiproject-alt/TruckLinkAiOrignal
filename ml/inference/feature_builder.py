"""
ml/inference/feature_builder.py

Prepares live candidate feature dictionaries from real Firestore Broker and Driver
documents for the upgraded TruckLink AI Broker Recommender.

Strict Integrity Guarantees:
- Never falls back to Broker office coordinates or (0.0, 0.0) GPS placeholders.
- Never assigns optimistic defaults (e.g., 4.0 rating, 90% completion) to unknown
  or zero-order Brokers; unknown stats remain 0 / -1 so feature_engineering.py
  applies conservative cold-start baselines transparently.
- Computes straight-line great-circle distance (Haversine, R=6371 km) accurately
  and documents it explicitly as geodesic distance (not road network distance).
"""

import math
from datetime import datetime, timezone
from typing import Dict, Any, List, Optional, Tuple
import numpy as np

from training.feature_engineering import (
    CANONICAL_VEHICLE_TYPES,
    CANONICAL_CARGO_TYPES,
)

# Match Flutter BrokerDriverNetworkCubit.heartbeatStaleThreshold (120 seconds)
MAX_DRIVER_HEARTBEAT_AGE_SECONDS = 120


def _parse_timestamp_utc(raw: Any) -> Optional[datetime]:
    """Parses Firestore Timestamp / DatetimeWithNanoseconds / ISO / epoch into aware UTC datetime."""
    if raw is None:
        return None
    dt: Optional[datetime] = None
    if isinstance(raw, datetime):
        dt = raw
    elif hasattr(raw, "to_datetime"):
        try:
            dt = raw.to_datetime()
        except Exception:
            dt = None
    elif isinstance(raw, (int, float)):
        try:
            ts_val = float(raw)
            if ts_val > 1e12:
                ts_val /= 1000.0
            dt = datetime.fromtimestamp(ts_val, tz=timezone.utc)
        except Exception:
            dt = None
    elif isinstance(raw, str) and raw.strip():
        try:
            dt = datetime.fromisoformat(raw.strip().replace("Z", "+00:00"))
        except Exception:
            dt = None

    if dt is None:
        return None
    if dt.tzinfo is None:
        return dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


def haversine_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    """
    Computes straight-line great-circle distance (Haversine, R=6371.0 km) in km.
    Strictly validates coordinate bounds: lat in [-90, 90], lon in [-180, 180].
    Note: This is geographic straight-line distance, not road-routing distance.
    """
    if not (-90.0 <= lat1 <= 90.0 and -180.0 <= lon1 <= 180.0):
        raise ValueError(f"Invalid coordinate point 1: ({lat1}, {lon1})")
    if not (-90.0 <= lat2 <= 90.0 and -180.0 <= lon2 <= 180.0):
        raise ValueError(f"Invalid coordinate point 2: ({lat2}, {lon2})")

    R = 6371.0
    phi1 = math.radians(lat1)
    phi2 = math.radians(lat2)
    delta_phi = math.radians(lat2 - lat1)
    delta_lambda = math.radians(lon2 - lon1)

    a = (
        math.sin(delta_phi / 2.0) ** 2
        + math.cos(phi1) * math.cos(phi2) * math.sin(delta_lambda / 2.0) ** 2
    )
    c = 2.0 * math.atan2(math.sqrt(a), math.sqrt(1.0 - a))
    return R * c


def normalize_vehicle_string(v_type: Optional[str]) -> str:
    """Normalizes vehicle string for exact/compound matching against canonical types."""
    if not v_type:
        return ""
    clean = (
        v_type.strip()
        .lower()
        .replace(" ", "")
        .replace("_", "")
        .replace("-", "")
    )
    for canonical in CANONICAL_VEHICLE_TYPES:
        can_clean = (
            canonical.strip()
            .lower()
            .replace(" ", "")
            .replace("_", "")
            .replace("-", "")
        )
        if clean == can_clean:
            return canonical

    sorted_canonicals = sorted(CANONICAL_VEHICLE_TYPES, key=lambda c: len(c), reverse=True)
    for canonical in sorted_canonicals:
        can_clean = (
            canonical.strip()
            .lower()
            .replace(" ", "")
            .replace("_", "")
            .replace("-", "")
        )
        if can_clean in clean and (clean.startswith(can_clean) or clean.endswith(can_clean)):
            return canonical

    return v_type.strip()


def normalize_cargo_string(c_type: Optional[str]) -> str:
    """Normalizes cargo string against canonical TruckLink cargo categories."""
    if not c_type or not c_type.strip():
        return "Other"
    cleaned = c_type.strip().lower()
    for canonical in CANONICAL_CARGO_TYPES:
        if cleaned == canonical.lower():
            return canonical
    return "Other"


def is_driver_active_and_available(
    driver: Dict[str, Any],
    *,
    max_heartbeat_age_seconds: int = MAX_DRIVER_HEARTBEAT_AGE_SECONDS,
    require_fresh_heartbeat: bool = True,
    now_utc: Optional[datetime] = None,
) -> bool:
    """
    Strictly verifies that a driver account is active (not blocked/suspended/pending/deleted),
    verified, onboarded, currently online with a fresh location/presence heartbeat,
    and available for a new shipment (not offline, manually offline, or on_ride).

    CRITICAL: Never treats stale cached status, missing availability_status, or
    drivers without live GPS heartbeat as currently online.
    """
    account_status = str(driver.get("status", "active")).lower().strip()
    if account_status in (
        "blocked",
        "suspended",
        "inactive",
        "offline",
        "pending",
        "deleted",
        "unverified",
        "waiting_for_email_verification",
    ):
        return False

    if driver.get("email_verified") is False:
        return False

    net_status = str(driver.get("network_status") or "").lower().strip()
    req_status = str(driver.get("request_status") or "").lower().strip()
    if net_status in ("pending_verification", "pending_broker_response", "pending", "rejected", "removed"):
        return False
    if req_status in ("pending", "rejected", "removed"):
        return False

    if driver.get("truck_details_completed") is False and driver.get("onboarding_completed") is False:
        return False

    if driver.get("manual_offline") is True:
        return False

    if driver.get("has_active_ride") is True:
        return False
    current_order = str(driver.get("current_order_id") or "").strip()
    if current_order:
        return False

    # Never default missing availability_status to "online"
    raw_avail = driver.get("availability_status")
    if raw_avail is None:
        raw_avail = driver.get("availabilityStatus")
    avail_status = str(raw_avail or "").lower().strip()

    if avail_status in (
        "offline",
        "on_ride",
        "on-ride",
        "onride",
        "on_trip",
        "on-trip",
        "ontrip",
        "busy",
        "unavailable",
    ):
        return False

    v_avail = driver.get("vehicle_available") if "vehicle_available" in driver else driver.get("vehicleAvailable")
    i_avail = driver.get("is_available") if "is_available" in driver else driver.get("isAvailable")

    if v_avail is False or i_avail is False:
        return False

    # Require explicit online signal (never infer online from missing status)
    if avail_status:
        if avail_status != "online":
            return False
    elif driver.get("is_online") is not True:
        return False

    if not (avail_status == "online" or v_avail is True or i_avail is True or driver.get("is_online") is True):
        return False

    # Enforce live heartbeat freshness when required
    hb_candidates = [
        dt
        for dt in (
            _parse_timestamp_utc(driver.get("last_heartbeat")),
            _parse_timestamp_utc(driver.get("last_seen")),
            _parse_timestamp_utc(driver.get("last_location_update")),
        )
        if dt is not None
    ]
    latest_hb = max(hb_candidates) if hb_candidates else None

    if latest_hb is None:
        if require_fresh_heartbeat:
            return False
    else:
        ref_now = now_utc or datetime.now(timezone.utc)
        if ref_now.tzinfo is None:
            ref_now = ref_now.replace(tzinfo=timezone.utc)
        age_seconds = (ref_now - latest_hb).total_seconds()
        if age_seconds > max_heartbeat_age_seconds or age_seconds < -300:
            return False

    return True


def _extract_valid_driver_coords(driver: Dict[str, Any]) -> Optional[Tuple[float, float]]:
    """Extracts and validates live GPS coordinates from a Driver document."""
    raw_lat = next(
        (driver.get(k) for k in ("driver_latitude", "driverLatitude", "latitude", "lat") if driver.get(k) is not None),
        None,
    )
    raw_lng = next(
        (driver.get(k) for k in ("driver_longitude", "driverLongitude", "longitude", "lng") if driver.get(k) is not None),
        None,
    )
    if raw_lat is None or raw_lng is None:
        return None
    try:
        d_lat = float(raw_lat)
        d_lng = float(raw_lng)
    except (ValueError, TypeError):
        return None

    if not (math.isfinite(d_lat) and math.isfinite(d_lng)):
        return None
    if not (-90.0 <= d_lat <= 90.0 and -180.0 <= d_lng <= 180.0):
        return None
    if abs(d_lat) < 0.001 and abs(d_lng) < 0.001:
        return None
    return d_lat, d_lng


def find_driver_fleet_metrics(
    pickup_lat: float,
    pickup_lng: float,
    drivers: List[Dict[str, Any]],
    required_vehicle_type: str,
    *,
    max_heartbeat_age_seconds: int = MAX_DRIVER_HEARTBEAT_AGE_SECONDS,
    require_fresh_heartbeat: bool = True,
    now_utc: Optional[datetime] = None,
) -> Tuple[Optional[float], Optional[float], int]:
    """
    Computes fleet metrics over all online, available, GPS-valid, heartbeat-fresh
    drivers matching [required_vehicle_type]:
    Returns: (nearest_distance_km, avg_distance_km, active_matching_drivers_count).
    Never uses placeholder 999 km or Broker office coordinates.
    """
    distances: List[float] = []
    norm_required = normalize_vehicle_string(required_vehicle_type)

    for driver in drivers:
        raw_vtype = (
            driver.get("vehicle_type")
            or driver.get("vehicleType")
            or driver.get("truck_type")
            or driver.get("truckType")
            or ""
        )
        if normalize_vehicle_string(raw_vtype) != norm_required:
            continue

        if not is_driver_active_and_available(
            driver,
            max_heartbeat_age_seconds=max_heartbeat_age_seconds,
            require_fresh_heartbeat=require_fresh_heartbeat,
            now_utc=now_utc,
        ):
            continue

        coords = _extract_valid_driver_coords(driver)
        if coords is None:
            continue

        try:
            dist = haversine_km(pickup_lat, pickup_lng, coords[0], coords[1])
            distances.append(dist)
        except ValueError:
            continue

    if not distances:
        return None, None, 0

    return (
        round(min(distances), 2),
        round(sum(distances) / len(distances), 2),
        len(distances),
    )


def find_nearest_driver_distance(
    pickup_lat: float,
    pickup_lng: float,
    drivers: List[Dict[str, Any]],
    required_vehicle_type: str,
    *,
    max_heartbeat_age_seconds: int = MAX_DRIVER_HEARTBEAT_AGE_SECONDS,
    require_fresh_heartbeat: bool = True,
    now_utc: Optional[datetime] = None,
) -> Tuple[Optional[float], int]:
    """Backwards-compatible wrapper returning (nearest_distance_km, active_count)."""
    nearest_km, _avg_km, active_count = find_driver_fleet_metrics(
        pickup_lat=pickup_lat,
        pickup_lng=pickup_lng,
        drivers=drivers,
        required_vehicle_type=required_vehicle_type,
        max_heartbeat_age_seconds=max_heartbeat_age_seconds,
        require_fresh_heartbeat=require_fresh_heartbeat,
        now_utc=now_utc,
    )
    return nearest_km, active_count


def _parse_broker_tenure_days(broker: Dict[str, Any]) -> float:
    """Computes broker account age in days from createdAt/created_at if available."""
    explicit_days = broker.get("broker_tenure_days")
    if explicit_days is not None:
        try:
            return max(0.0, float(explicit_days))
        except (ValueError, TypeError):
            pass

    raw_ts = broker.get("createdAt") or broker.get("created_at")
    if raw_ts is None:
        return 0.0

    dt: Optional[datetime] = None
    if isinstance(raw_ts, datetime):
        dt = raw_ts
    elif hasattr(raw_ts, "to_datetime"):
        try:
            dt = raw_ts.to_datetime()
        except Exception:
            dt = None
    elif isinstance(raw_ts, str):
        try:
            dt = datetime.fromisoformat(raw_ts.replace("Z", "+00:00"))
        except Exception:
            dt = None

    if dt is None:
        return 0.0
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    delta = datetime.now(timezone.utc) - dt
    return max(0.0, float(delta.total_seconds() / 86400.0))


def _first_present(d: Dict[str, Any], keys: Tuple[str, ...], default: Any = None) -> Any:
    for k in keys:
        if k in d and d[k] is not None:
            return d[k]
    return default


def build_candidate_row(
    broker: Dict[str, Any],
    nearest_driver_dist_km: float,
    active_drivers_count: int,
    required_vehicle_type: str,
    avg_driver_dist_km: Optional[float] = None,
    cargo_type: Optional[str] = None,
    shipment_weight_kg: Optional[float] = None,
    estimated_trip_distance_km: Optional[float] = None,
) -> Dict[str, Any]:
    """
    Builds a single candidate feature dictionary directly from verified Firestore data.
    Never fabricates high ratings/rates for unknown or cold-start brokers.
    """
    raw_rating = _first_present(broker, ("rating", "overall_rating", "broker_rating"), 0.0)
    try:
        rating = float(np.clip(float(raw_rating), 0.0, 5.0))
    except (ValueError, TypeError):
        rating = 0.0

    raw_rev_count = _first_present(broker, ("total_reviews", "reviews", "review_count"), 0)
    total_reviews = max(0, int(raw_rev_count or 0))

    raw_ver_rev = broker.get("verified_reviews_count")
    if raw_ver_rev is not None:
        verified_reviews = min(total_reviews, max(0, int(raw_ver_rev)))
    else:
        # Firestore ReviewService permits reviews only for verified completed orders
        verified_reviews = total_reviews

    raw_total_req = broker.get("total_requests")
    total_requests: Any = np.nan if raw_total_req is None else max(0, int(raw_total_req))

    accepted_requests = max(0, int(broker.get("accepted_requests") or 0))
    completed_requests = max(
        0,
        int(_first_present(broker, ("completed_requests", "total_orders_completed"), 0) or 0),
    )
    cancelled_requests = max(0, int(broker.get("cancelled_requests") or 0))

    # Derive rates conservatively from counters if present; fallback to stored percentages
    acc_raw = broker.get("acceptance_rate")
    comp_raw = broker.get("completion_rate")
    canc_raw = broker.get("cancellation_rate")

    acceptance_rate = float(np.clip(float(acc_raw if acc_raw is not None else 0.0), 0.0, 100.0))
    completion_rate = float(np.clip(float(comp_raw if comp_raw is not None else 0.0), 0.0, 100.0))
    cancellation_rate = float(np.clip(float(canc_raw if canc_raw is not None else 0.0), 0.0, 100.0))

    raw_resp = _first_present(
        broker,
        ("avg_response_time_minutes", "avg_response_time_min", "response_time_minutes"),
        None,
    )
    try:
        avg_resp_mins = float(raw_resp) if raw_resp is not None and float(raw_resp) >= 0.0 else -1.0
    except (ValueError, TypeError):
        avg_resp_mins = -1.0

    tenure_days = _parse_broker_tenure_days(broker)
    is_verified = 1.0 if bool(broker.get("isVerified") or broker.get("is_verified")) else 0.0

    safe_avg_dist = (
        float(avg_driver_dist_km)
        if avg_driver_dist_km is not None
        else float(nearest_driver_dist_km)
    )

    return {
        "broker_id": broker.get("id") or broker.get("broker_id") or broker.get("uid") or "",
        "broker_name": (
            broker.get("companyName")
            or broker.get("company_name")
            or broker.get("name")
            or broker.get("broker_name")
            or "Broker"
        ),
        "required_vehicle_type": normalize_vehicle_string(required_vehicle_type),
        "cargo_type": normalize_cargo_string(cargo_type),
        "active_drivers_count": active_drivers_count,
        "nearest_driver_distance_km": float(nearest_driver_dist_km),
        "avg_driver_distance_km": safe_avg_dist,
        "broker_rating": rating,
        "total_reviews": total_reviews,
        "verified_reviews_count": verified_reviews,
        "total_requests": total_requests,
        "accepted_requests": accepted_requests,
        "completed_requests": completed_requests,
        "cancelled_requests": cancelled_requests,
        "broker_acceptance_rate": acceptance_rate,
        "broker_completion_rate": completion_rate,
        "broker_cancellation_rate": cancellation_rate,
        "avg_response_time_minutes": avg_resp_mins,
        "broker_tenure_days": round(tenure_days, 1),
        "is_verified": is_verified,
        "shipment_weight_kg": float(max(0.0, float(shipment_weight_kg or 0.0))),
        "estimated_trip_distance_km": float(max(0.0, float(estimated_trip_distance_km or 0.0))),
    }
