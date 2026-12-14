"""
ml/training/real_data_collector.py

Collects genuine, anonymized production shipment outcomes from Cloud Firestore
(`Orders`, `MLRecommendationEvents`, `Broker`, `Reviews`) for continuous learning.

Strict Integrity & Privacy Guarantees:
1. Completed shipments (`completed` / `delivered`) produce positive labels (`1`)
   ONLY when genuinely completed; rejected/cancelled/failed shipments produce `0`.
2. Never infers negative labels for unselected candidate brokers.
3. Never fabricates fake outcomes, synthetic records, or fake driver GPS distances.
4. Strictly excludes synthetic docs (`is_synthetic=True`, `syn_*` prefixes).
5. Anonymizes customer/PII fields (no names, emails, phones, raw customer UIDs).
6. Idempotent per `(request_id, broker_id)` pair so outcomes are never double-counted.
"""

from __future__ import annotations

import hashlib
import logging
import math
import os
import sys
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional, Tuple

ML_ROOT = os.path.dirname(os.path.dirname(__file__))
if ML_ROOT not in sys.path:
    sys.path.insert(0, ML_ROOT)

from config.retraining_config import RetrainingConfig, with_firestore_retry
from inference.feature_builder import haversine_km, normalize_cargo_string, normalize_vehicle_string
from training.feature_engineering import CANONICAL_VEHICLE_TYPES

logger = logging.getLogger("trucklink.retrain.collector")

FINAL_SUCCESS_STATUSES = {"completed", "delivered"}
FINAL_FAILURE_STATUSES = {
    "rejected",
    "cancelled",
    "canceled",
    "failed",
    "rejected_by_driver",
    "declined",
}
NON_FINAL_STATUSES = {
    "",
    "pending",
    "fare_offered",
    "offer_sent",
    "offer_sent_by_broker",
    "quoted",
    "waiting_for_shipper",
    "accepted",
    "confirmed",
    "assigned",
    "driver_assigned",
    "driver_offer_sent",
    "accepted_by_driver",
    "in_transit",
    "in_progress",
    "arrived_at_pickup",
    "heading_to_drop",
    "picked_up",
    "started",
    "en_route",
}

EVENT_COLLECTION = "MLRecommendationEvents"
OUTCOME_COLLECTION = "MLTrainingOutcomes"


def _utc_now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


def _to_iso_utc(raw: Any) -> Optional[str]:
    if raw is None:
        return None
    if isinstance(raw, datetime):
        dt = raw if raw.tzinfo else raw.replace(tzinfo=timezone.utc)
        return dt.astimezone(timezone.utc).isoformat()
    if hasattr(raw, "to_datetime"):
        try:
            dt = raw.to_datetime()
            if dt.tzinfo is None:
                dt = dt.replace(tzinfo=timezone.utc)
            return dt.astimezone(timezone.utc).isoformat()
        except Exception:
            return None
    if isinstance(raw, str) and raw.strip():
        return raw.strip()
    return None


def _to_float_or_none(raw: Any) -> Optional[float]:
    if raw is None or isinstance(raw, bool):
        return None
    try:
        val = float(raw)
        return val if math.isfinite(val) else None
    except (TypeError, ValueError):
        return None


def _to_int_or_zero(raw: Any) -> int:
    if raw is None or isinstance(raw, bool):
        return 0
    try:
        return max(0, int(float(raw)))
    except (TypeError, ValueError):
        return 0


def anonymize_identifier(raw_id: Any) -> Optional[str]:
    """One-way truncated SHA-256 hash so user identities never appear in ML logs/datasets."""
    val = str(raw_id or "").strip()
    if not val:
        return None
    return hashlib.sha256(val.encode("utf-8")).hexdigest()[:16]


def build_outcome_doc_id(request_id: str, broker_id: str) -> str:
    safe_req = str(request_id).strip().replace("/", "_")
    safe_brk = str(broker_id).strip().replace("/", "_")
    return f"{safe_req}__{safe_brk}"


def is_synthetic_record(record: Dict[str, Any]) -> bool:
    if record.get("is_synthetic") is True:
        return True
    source = str(record.get("data_source") or record.get("dataset_source") or "").lower().strip()
    if "synthetic" in source:
        return True
    for key in ("order_id", "orderId", "request_id", "broker_id", "brokerId"):
        val = str(record.get(key) or "").strip().lower()
        if val.startswith("syn_"):
            return True
    return False


def is_test_record(record: Dict[str, Any]) -> bool:
    """Identifies test/staging/mock records that must never count as genuine outcomes."""
    if (
        record.get("is_test") is True
        or record.get("isTest") is True
        or record.get("test_mode") is True
        or record.get("is_dummy") is True
    ):
        return True
    env = str(record.get("environment") or record.get("env") or "").lower().strip()
    if env in {"test", "testing", "staging", "sandbox", "dev"}:
        return True
    source = str(record.get("data_source") or record.get("dataset_source") or "").lower().strip()
    if any(tok in source for tok in ("test", "dummy", "mock", "sandbox")):
        return True
    for key in ("order_id", "orderId", "request_id", "broker_id", "brokerId"):
        val = str(record.get(key) or "").strip().lower()
        if val.startswith(("test_", "dummy_", "mock_")):
            return True
    return False


def derive_genuine_outcome_label(order: Dict[str, Any]) -> Optional[Tuple[int, int, str]]:
    """
    Derives strict binary label & multi-grade relevance strictly from verified terminal status.
    Returns (is_successful, relevance_grade, outcome_category) or None if non-final / ambiguous.
    """
    raw_status = str(order.get("status") or "").lower().strip()
    if raw_status in NON_FINAL_STATUSES or not raw_status:
        return None

    if raw_status in {"shipper_cancelled", "cancelled_by_shipper"}:
        return None

    # Cancelled / rejected overrides even stale flags if both were ever written
    if raw_status in FINAL_FAILURE_STATUSES:
        rejection_actor = str(order.get("rejection_actor") or "").lower().strip()
        shipper_dec = str(order.get("shipper_decision") or "").lower().strip()
        cancel_reason = str(order.get("cancel_reason") or "").lower().strip()
        cancelled_by = str(order.get("cancelled_by") or "").lower().strip()
        # Shipper-initiated outcomes say nothing about the broker's quality
        # (the shipper changed plans or declined the price). Labelling them 0
        # would teach the model to penalise the broker (audit ML-07), so
        # they are excluded from training like other ambiguous outcomes.
        if (
            cancelled_by in {"shipper", "user", "customer"}
            or rejection_actor in {"shipper", "user", "customer"}
            or shipper_dec == "rejected"
            or "shipper" in cancel_reason
        ):
            return None
        if raw_status == "rejected_by_driver":
            cat = "driver_rejected"
        elif raw_status == "rejected" or cancel_reason == "broker_rejected":
            cat = "broker_rejected"
        elif raw_status in ("cancelled", "canceled"):
            cat = "cancelled"
        else:
            cat = "failed"
        return 0, 0, cat

    if raw_status in FINAL_SUCCESS_STATUSES:
        # Must be genuinely completed (not aborted after the fact)
        if order.get("cancelled_counted") is True and order.get("completed_counted") is not True:
            return None
        ride_phase = str(order.get("ride_phase") or "").lower().strip()
        if ride_phase in ("cancelled", "aborted"):
            return None

        has_driver_rejection = bool(order.get("driver_rejected") is True)
        rating_val = _to_float_or_none(order.get("broker_user_rating") or order.get("review_rating"))
        if rating_val is not None and rating_val < 3.0:
            grade = 1
        elif (rating_val is not None and rating_val >= 4.0) or not has_driver_rejection:
            grade = 3 if not has_driver_rejection else 2
        else:
            grade = 2
        return 1, grade, "completed"

    return None


def log_recommendation_event_to_firestore(
    db: Any,
    *,
    request_id: Optional[str],
    user_uid: str,
    pickup_lat: float,
    pickup_lng: float,
    drop_lat: Optional[float],
    drop_lng: Optional[float],
    required_vehicle_type: str,
    cargo_type: Optional[str],
    weight: Optional[float],
    quantity: Optional[int],
    model_version: str,
    candidates: List[Dict[str, Any]],
    ranked_results: List[Dict[str, Any]],
) -> Optional[str]:
    """
    Logs non-PII point-in-time broker candidate features cleanly during `/recommend`
    so future shipment outcomes never suffer from missing candidate context or
    post-outcome data leakage. Never stores names/emails/phones.
    """
    if db is None:
        return None
    req_id = str(request_id or "").strip()
    if not req_id:
        return None

    score_map = {str(r.get("broker_id") or ""): r for r in ranked_results}
    candidate_ids: List[str] = []
    candidate_snapshots: Dict[str, Dict[str, Any]] = {}

    for cand in candidates[:25]:
        b_id = str(cand.get("broker_id") or "").strip()
        if not b_id:
            continue
        candidate_ids.append(b_id)
        ranked_item = score_map.get(b_id, {})
        candidate_snapshots[b_id] = {
            "broker_id": b_id,
            "broker_is_online": 1,
            "driver_availability_recorded": True,
            "active_drivers_count": _to_int_or_zero(cand.get("active_drivers_count")),
            "nearest_driver_distance_km": _to_float_or_none(cand.get("nearest_driver_distance_km")),
            "avg_driver_distance_km": _to_float_or_none(cand.get("avg_driver_distance_km")),
            "broker_rating": _to_float_or_none(cand.get("broker_rating")) or 0.0,
            "total_reviews": _to_int_or_zero(cand.get("total_reviews")),
            "verified_reviews_count": _to_int_or_zero(cand.get("verified_reviews_count")),
            "total_requests": _to_float_or_none(cand.get("total_requests")),
            "accepted_requests": _to_int_or_zero(cand.get("accepted_requests")),
            "completed_requests": _to_int_or_zero(cand.get("completed_requests")),
            "cancelled_requests": _to_int_or_zero(cand.get("cancelled_requests")),
            "broker_acceptance_rate": _to_float_or_none(cand.get("broker_acceptance_rate")) or 0.0,
            "broker_completion_rate": _to_float_or_none(cand.get("broker_completion_rate")) or 0.0,
            "broker_cancellation_rate": _to_float_or_none(cand.get("broker_cancellation_rate")) or 0.0,
            "avg_response_time_minutes": _to_float_or_none(cand.get("avg_response_time_minutes")),
            "broker_tenure_days": _to_float_or_none(cand.get("broker_tenure_days")) or 0.0,
            "is_verified": _to_float_or_none(cand.get("is_verified")) or 0.0,
            "ml_score": _to_float_or_none(ranked_item.get("ml_score")),
            "priority_score": _to_float_or_none(ranked_item.get("priority_score")),
            "recommendation_score": _to_float_or_none(ranked_item.get("recommendation_score")),
            "rank": ranked_item.get("rank"),
        }

    top_broker_id = str(ranked_results[0].get("broker_id") or "") if ranked_results else None
    event_doc = {
        "request_id": req_id,
        "user_hash": anonymize_identifier(user_uid),
        "pickup_lat": round(float(pickup_lat), 5),
        "pickup_lng": round(float(pickup_lng), 5),
        "drop_lat": round(float(drop_lat), 5) if drop_lat is not None else None,
        "drop_lng": round(float(drop_lng), 5) if drop_lng is not None else None,
        "required_vehicle_type": normalize_vehicle_string(required_vehicle_type),
        "cargo_type": normalize_cargo_string(cargo_type),
        "shipment_weight_kg": max(0.0, float(weight or 0.0)),
        "quantity": max(0, int(quantity or 0)),
        "model_version": str(model_version),
        "recommended_broker_id": top_broker_id,
        "candidate_broker_ids": candidate_ids,
        "candidate_count": len(candidate_ids),
        "candidate_snapshots": candidate_snapshots,
        "evaluated_at_utc": _utc_now_iso(),
        "is_synthetic": False,
    }

    with_firestore_retry(
        lambda: db.collection(EVENT_COLLECTION).document(req_id).set(event_doc, merge=True),
        op_name=f"log_rec_event_{req_id}",
    )
    return req_id


def extract_genuine_outcome_record(
    *,
    order_id: str,
    order_data: Dict[str, Any],
    rec_event: Optional[Dict[str, Any]] = None,
    broker_doc: Optional[Dict[str, Any]] = None,
) -> Optional[Dict[str, Any]]:
    """
    Transforms a genuine production Firestore order (plus optional point-in-time
    recommendation event & broker baseline metadata) into a deduplicated, anonymized,
    non-fabricated training outcome record compatible with `feature_engineering.py`.
    Returns None if synthetic, non-finalized, or missing core identifying metadata.
    """
    if not order_id or not isinstance(order_data, dict):
        return None
    if is_synthetic_record({**order_data, "order_id": order_id}) or is_test_record({**order_data, "order_id": order_id}):
        return None
    if rec_event and (is_synthetic_record(rec_event) or is_test_record(rec_event)):
        return None

    label_info = derive_genuine_outcome_label(order_data)
    if label_info is None:
        return None
    is_successful, relevance_grade, outcome_category = label_info

    req_id = str(
        order_data.get("order_id")
        or order_data.get("orderId")
        or order_data.get("request_id")
        or order_id
    ).strip()
    broker_id = str(
        order_data.get("selected_broker_id")
        or order_data.get("broker_id")
        or order_data.get("brokerId")
        or ""
    ).strip()
    if not req_id or not broker_id:
        return None
    if is_synthetic_record({"broker_id": broker_id}):
        return None

    raw_vtype = (
        order_data.get("vehicle_type")
        or order_data.get("vehicleType")
        or (rec_event or {}).get("required_vehicle_type")
        or ""
    )
    norm_vtype = normalize_vehicle_string(str(raw_vtype))
    if norm_vtype not in CANONICAL_VEHICLE_TYPES:
        return None

    raw_cargo = (
        order_data.get("item_type")
        or order_data.get("itemType")
        or order_data.get("cargo_type")
        or (rec_event or {}).get("cargo_type")
    )
    norm_cargo = normalize_cargo_string(str(raw_cargo) if raw_cargo is not None else None)

    pickup_lat = _to_float_or_none(
        order_data.get("pickup_lat")
        or order_data.get("pickupLat")
        or order_data.get("pickupLatitude")
        or (rec_event or {}).get("pickup_lat")
    )
    pickup_lng = _to_float_or_none(
        order_data.get("pickup_lng")
        or order_data.get("pickupLng")
        or order_data.get("pickupLongitude")
        or (rec_event or {}).get("pickup_lng")
    )
    drop_lat = _to_float_or_none(
        order_data.get("drop_lat")
        or order_data.get("dropLat")
        or order_data.get("dropLatitude")
        or (rec_event or {}).get("drop_lat")
    )
    drop_lng = _to_float_or_none(
        order_data.get("drop_lng")
        or order_data.get("dropLng")
        or order_data.get("dropLongitude")
        or (rec_event or {}).get("drop_lng")
    )

    est_trip_km: float = 0.0
    if (
        pickup_lat is not None
        and pickup_lng is not None
        and drop_lat is not None
        and drop_lng is not None
        and not (abs(pickup_lat) < 0.001 and abs(pickup_lng) < 0.001)
        and not (abs(drop_lat) < 0.001 and abs(drop_lng) < 0.001)
    ):
        try:
            est_trip_km = round(haversine_km(pickup_lat, pickup_lng, drop_lat, drop_lng), 2)
        except ValueError:
            est_trip_km = 0.0

    # Resolve pre-decision candidate snapshot cleanly:
    # Priority 1: MLRecommendationEvents/{req_id}.candidate_snapshots[broker_id]
    # Priority 2: Orders/{order_id}.recommendation_snapshot (captured on submission)
    # Priority 3: Order embedded snapshot / non-leaking broker metadata (marked as fallback)
    event_snaps = (rec_event or {}).get("candidate_snapshots") or {}
    snap_from_event = event_snaps.get(broker_id) if isinstance(event_snaps, dict) else None
    snap_from_order = (
        order_data.get("recommendation_snapshot")
        if isinstance(order_data.get("recommendation_snapshot"), dict)
        else None
    )

    point_in_time_snap = snap_from_event or snap_from_order
    has_point_in_time_snapshot = point_in_time_snap is not None
    src_map = point_in_time_snap or {}
    fallback_broker = broker_doc or {}

    def _pick(key: str, *alt_keys: str, default: Any = None) -> Any:
        for k in (key, *alt_keys):
            if k in src_map and src_map[k] is not None:
                return src_map[k]
        for k in (key, *alt_keys):
            if k in order_data and order_data[k] is not None:
                return order_data[k]
        for k in (key, *alt_keys):
            if k in fallback_broker and fallback_broker[k] is not None:
                return fallback_broker[k]
        return default

    nearest_dist = _to_float_or_none(
        _pick("nearest_driver_distance_km", "nearestDriverDistanceKm")
    )
    avg_dist = _to_float_or_none(_pick("avg_driver_distance_km", "avgDriverDistanceKm"))
    active_drivers = _pick("active_drivers_count", "onlineMatchingDriverCount", "activeDriversCount")
    if active_drivers is None:
        if order_data.get("assigned_driver_id") or order_data.get("driver_id"):
            active_drivers_int = 1
        else:
            active_drivers_int = 0
    else:
        active_drivers_int = _to_int_or_zero(active_drivers)

    # Preserve sentinel distance = 999.0 if point-in-time distance wasn't logged (never invent km!)
    driver_availability_recorded = bool(
        point_in_time_snap is not None
        or "nearest_driver_distance_km" in order_data
        or "active_drivers_count" in order_data
        or bool(order_data.get("assigned_driver_id"))
    )

    broker_rating = _to_float_or_none(_pick("broker_rating", "rating", "overall_rating")) or 0.0
    total_reviews = _to_int_or_zero(_pick("total_reviews", "reviews", "review_count"))
    verified_reviews = min(
        total_reviews,
        _to_int_or_zero(_pick("verified_reviews_count", default=total_reviews)),
    )
    total_requests = _to_float_or_none(_pick("total_requests"))
    accepted_requests = _to_int_or_zero(_pick("accepted_requests"))
    completed_requests = _to_int_or_zero(_pick("completed_requests", "total_orders_completed"))
    cancelled_requests = _to_int_or_zero(_pick("cancelled_requests"))
    acc_rate = _to_float_or_none(_pick("broker_acceptance_rate", "acceptance_rate")) or 0.0
    comp_rate = _to_float_or_none(_pick("broker_completion_rate", "completion_rate")) or 0.0
    canc_rate = _to_float_or_none(_pick("broker_cancellation_rate", "cancellation_rate")) or 0.0
    resp_mins = _to_float_or_none(
        _pick("avg_response_time_minutes", "avg_response_time_min", "response_time_minutes")
    )
    tenure_days = _to_float_or_none(_pick("broker_tenure_days")) or 0.0
    is_verif = _pick("is_verified", "isVerified", "email_verified")
    is_verif_float = 1.0 if bool(is_verif and is_verif is not False) else 0.0

    weight_kg = _to_float_or_none(
        order_data.get("weight") or (rec_event or {}).get("shipment_weight_kg")
    ) or 0.0
    qty = _to_int_or_zero(order_data.get("quantity") or (rec_event or {}).get("quantity"))

    candidate_ids: List[str] = []
    if rec_event and isinstance(rec_event.get("candidate_broker_ids"), list):
        candidate_ids = [str(c).strip() for c in rec_event["candidate_broker_ids"] if str(c).strip()]
    elif isinstance(order_data.get("candidate_broker_ids"), list):
        candidate_ids = [
            str(c).strip() for c in order_data["candidate_broker_ids"] if str(c).strip()
        ]
    elif broker_id:
        candidate_ids = [broker_id]

    request_created_iso = (
        _to_iso_utc(order_data.get("created_at") or order_data.get("createdAt"))
        or _to_iso_utc((rec_event or {}).get("evaluated_at_utc"))
        or str(order_data.get("date") or "").strip()
        or None
    )

    accepted_at = _to_iso_utc(order_data.get("accepted_at"))
    driver_offer_sent_at = _to_iso_utc(order_data.get("driver_offer_sent_at"))
    driver_accepted_at = _to_iso_utc(order_data.get("driver_accepted_at"))
    driver_rejected_at = _to_iso_utc(order_data.get("driver_rejected_at"))
    completed_at = _to_iso_utc(order_data.get("completed_at"))
    rejected_at = _to_iso_utc(order_data.get("rejected_at"))
    updated_at = _to_iso_utc(order_data.get("updated_at") or order_data.get("updatedAt"))

    broker_outcome = "accepted" if accepted_at or raw_status_in_accepted(order_data) else (
        "rejected" if outcome_category in ("broker_rejected", "shipper_rejected_quote") else "unknown"
    )
    if order_data.get("assigned_driver_id") and is_successful == 1:
        driver_outcome = "completed"
    elif order_data.get("driver_rejected") is True or outcome_category == "driver_rejected":
        driver_outcome = "rejected_by_driver"
    elif order_data.get("assigned_driver_id") or order_data.get("driver_id"):
        driver_outcome = "assigned"
    else:
        driver_outcome = "unassigned"

    outcome_id = build_outcome_doc_id(req_id, broker_id)
    anon_user = anonymize_identifier(
        order_data.get("user_uid")
        or order_data.get("userUid")
        or order_data.get("user_id")
        or order_data.get("userId")
        or (rec_event or {}).get("user_hash")
    )

    return {
        "outcome_id": outcome_id,
        "request_id": req_id,
        "broker_id": broker_id,
        "selected_broker_id": broker_id,
        "candidate_broker_ids": candidate_ids,
        "recommended_broker_id": str(
            (rec_event or {}).get("recommended_broker_id")
            or order_data.get("recommended_broker_id")
            or ""
        ).strip()
        or None,
        "was_ai_recommended": bool(
            order_data.get("was_ai_recommended")
            or (
                rec_event is not None
                and str(rec_event.get("recommended_broker_id") or "").strip() == broker_id
            )
        ),
        "user_hash": anon_user,
        "required_vehicle_type": norm_vtype,
        "cargo_type": norm_cargo,
        "shipment_weight_kg": max(0.0, float(weight_kg)),
        "quantity": qty,
        "estimated_trip_distance_km": est_trip_km,
        "broker_is_online": 1,
        "driver_availability_recorded": driver_availability_recorded,
        "has_point_in_time_snapshot": has_point_in_time_snapshot,
        "nearest_driver_distance_km": nearest_dist if nearest_dist is not None else 999.0,
        "avg_driver_distance_km": (
            avg_dist
            if avg_dist is not None
            else (nearest_dist if nearest_dist is not None else 999.0)
        ),
        "active_drivers_count": active_drivers_int,
        "broker_rating": broker_rating,
        "total_reviews": total_reviews,
        "verified_reviews_count": verified_reviews,
        "total_requests": total_requests,
        "accepted_requests": accepted_requests,
        "completed_requests": completed_requests,
        "cancelled_requests": cancelled_requests,
        "broker_acceptance_rate": acc_rate,
        "broker_completion_rate": comp_rate,
        "broker_cancellation_rate": canc_rate,
        "avg_response_time_minutes": resp_mins if resp_mins is not None else -1.0,
        "broker_tenure_days": tenure_days,
        "is_verified": is_verif_float,
        "request_created_at_utc": request_created_iso,
        "accepted_at_utc": accepted_at,
        "driver_offer_sent_at_utc": driver_offer_sent_at,
        "driver_accepted_at_utc": driver_accepted_at,
        "driver_rejected_at_utc": driver_rejected_at,
        "completed_at_utc": completed_at,
        "rejected_at_utc": rejected_at,
        "updated_at_utc": updated_at,
        "final_status": str(order_data.get("status") or "").lower().strip(),
        "broker_outcome": broker_outcome,
        "driver_outcome": driver_outcome,
        "outcome_category": outcome_category,
        "is_successful": int(is_successful),
        "relevance_grade": int(relevance_grade),
        "is_synthetic": False,
        "data_source": "production_firestore",
        "eligible_for_training": True,
    }


def raw_status_in_accepted(order_data: Dict[str, Any]) -> bool:
    st = str(order_data.get("status") or "").lower().strip()
    return st in FINAL_SUCCESS_STATUSES or st in (
        "accepted",
        "driver_offer_sent",
        "accepted_by_driver",
        "in_transit",
        "in_progress",
        "arrived_at_pickup",
        "heading_to_drop",
    )


def collect_and_sync_genuine_outcomes(
    db: Any,
    config: Optional[RetrainingConfig] = None,
) -> Dict[str, Any]:
    """
    Idempotently collects genuine finalized shipment outcomes from Firestore `Orders`
    (joined with `MLRecommendationEvents` and non-PII `Broker` stats), deduplicates
    strictly on `(request_id, broker_id)`, persists anonymized normalized records in
    `MLTrainingOutcomes`, and updates `MLPipelineState/trigger_state`.
    """
    if db is None:
        return {
            "connected": False,
            "total_orders_scanned": 0,
            "eligible_records_total": 0,
            "newly_collected_count": 0,
            "new_eligible_since_last_train": 0,
            "duplicates_skipped": 0,
            "in_progress_skipped": 0,
            "invalid_or_synthetic_skipped": 0,
            "threshold": (config.retrain_threshold_new_outcomes if config else 500),
            "threshold_reached": False,
        }

    cfg = config or RetrainingConfig.load(db=db)
    orders_list = with_firestore_retry(
        lambda: list(db.collection("Orders").stream()),
        retries=cfg.max_firestore_retries,
        backoff_seconds=cfg.retry_backoff_seconds,
        op_name="scan_orders",
    )

    events_by_req: Dict[str, Dict[str, Any]] = {}
    try:
        event_snaps = with_firestore_retry(
            lambda: list(db.collection(EVENT_COLLECTION).stream()),
            retries=cfg.max_firestore_retries,
            backoff_seconds=cfg.retry_backoff_seconds,
            op_name="scan_rec_events",
        )
        for es in event_snaps:
            events_by_req[es.id] = es.to_dict() or {}
    except Exception as exc:
        logger.debug(f"MLRecommendationEvents scan notice: {exc}")

    brokers_by_id: Dict[str, Dict[str, Any]] = {}
    try:
        broker_snaps = with_firestore_retry(
            lambda: list(db.collection("Broker").stream()),
            retries=cfg.max_firestore_retries,
            backoff_seconds=cfg.retry_backoff_seconds,
            op_name="scan_brokers",
        )
        for bs in broker_snaps:
            brokers_by_id[bs.id] = bs.to_dict() or {}
    except Exception as exc:
        logger.debug(f"Broker metadata scan notice: {exc}")

    existing_outcomes: Dict[str, Dict[str, Any]] = {}
    for osnap in with_firestore_retry(
        lambda: list(db.collection(OUTCOME_COLLECTION).stream()),
        retries=cfg.max_firestore_retries,
        backoff_seconds=cfg.retry_backoff_seconds,
        op_name="scan_existing_outcomes",
    ):
        existing_outcomes[osnap.id] = osnap.to_dict() or {}

    seen_in_scan: set[str] = set()
    newly_collected = 0
    duplicates_skipped = 0
    in_progress_skipped = 0
    invalid_or_synthetic_skipped = 0
    synthetic_skipped = 0
    invalid_skipped = 0

    for doc in orders_list:
        raw_order = doc.to_dict() or {}
        if is_synthetic_record({**raw_order, "order_id": doc.id}):
            invalid_or_synthetic_skipped += 1
            synthetic_skipped += 1
            continue
        if is_test_record({**raw_order, "order_id": doc.id}):
            invalid_or_synthetic_skipped += 1
            invalid_skipped += 1
            continue

        req_key = str(
            raw_order.get("order_id")
            or raw_order.get("orderId")
            or raw_order.get("request_id")
            or doc.id
        ).strip()
        broker_key = str(
            raw_order.get("selected_broker_id")
            or raw_order.get("broker_id")
            or raw_order.get("brokerId")
            or ""
        ).strip()

        raw_status = str(raw_order.get("status") or "").lower().strip()
        if raw_status in NON_FINAL_STATUSES or not raw_status:
            in_progress_skipped += 1
            continue

        extracted = extract_genuine_outcome_record(
            order_id=doc.id,
            order_data=raw_order,
            rec_event=events_by_req.get(req_key),
            broker_doc=brokers_by_id.get(broker_key),
        )
        if extracted is None:
            invalid_or_synthetic_skipped += 1
            invalid_skipped += 1
            continue

        oid = extracted["outcome_id"]
        if oid in seen_in_scan or oid in existing_outcomes:
            duplicates_skipped += 1
            continue

        seen_in_scan.add(oid)
        record_to_store = {
            **extracted,
            "collected_at_utc": _utc_now_iso(),
            "counted_in_training_run_id": None,
        }
        with_firestore_retry(
            lambda r=record_to_store, k=oid: db.collection(OUTCOME_COLLECTION).document(k).set(r),
            retries=cfg.max_firestore_retries,
            backoff_seconds=cfg.retry_backoff_seconds,
            op_name=f"write_outcome_{oid}",
        )
        existing_outcomes[oid] = record_to_store
        newly_collected += 1

    # Recompute authoritative counters from deduplicated MLTrainingOutcomes collection
    eligible_records = [
        r
        for r in existing_outcomes.values()
        if r.get("eligible_for_training") is True
        and not is_synthetic_record(r)
        and not is_test_record(r)
    ]
    uncounted_eligible = [
        r for r in eligible_records if not r.get("counted_in_training_run_id")
    ]

    total_eligible = len(eligible_records)
    new_eligible_count = len(uncounted_eligible)
    threshold = int(cfg.retrain_threshold_new_outcomes)
    records_remaining = max(0, threshold - new_eligible_count)
    now_iso = _utc_now_iso()

    trigger_update = {
        "total_collected_eligible_outcomes": total_eligible,
        "total_genuine_outcome_records": sum(
            1
            for r in existing_outcomes.values()
            if not is_synthetic_record(r) and not is_test_record(r)
        ),
        "new_eligible_outcomes_since_last_train": new_eligible_count,
        "retrain_threshold_new_outcomes": threshold,
        "records_remaining_before_retrain": records_remaining,
        "threshold_reached": new_eligible_count >= threshold,
        "last_sync_at_utc": now_iso,
        "last_sync_summary": {
            "orders_scanned": len(orders_list),
            "newly_collected": newly_collected,
            "duplicates_skipped": duplicates_skipped,
            "in_progress_skipped": in_progress_skipped,
            "invalid_or_synthetic_skipped": invalid_or_synthetic_skipped,
            "synthetic_skipped": synthetic_skipped,
            "invalid_skipped": invalid_skipped,
        },
    }
    with_firestore_retry(
        lambda: db.collection("MLPipelineState").document("trigger_state").set(
            trigger_update, merge=True
        ),
        retries=cfg.max_firestore_retries,
        backoff_seconds=cfg.retry_backoff_seconds,
        op_name="update_trigger_state_on_sync",
    )

    return {
        "connected": True,
        "total_orders_scanned": len(orders_list),
        "eligible_records_total": total_eligible,
        "newly_collected_count": newly_collected,
        "new_eligible_since_last_train": new_eligible_count,
        "records_remaining_before_retrain": records_remaining,
        "duplicates_skipped": duplicates_skipped,
        "in_progress_skipped": in_progress_skipped,
        "invalid_or_synthetic_skipped": invalid_or_synthetic_skipped,
            "synthetic_skipped": synthetic_skipped,
            "invalid_skipped": invalid_skipped,
        "threshold": threshold,
        "threshold_reached": new_eligible_count >= threshold,
        "synced_at_utc": now_iso,
    }
