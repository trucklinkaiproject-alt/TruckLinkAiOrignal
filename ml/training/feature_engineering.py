"""
ml/training/feature_engineering.py

Shared Feature Engineering & Normalization Pipeline for TruckLink AI v2.
Used identically during offline dataset training AND live Firestore inference
so training-serving skew is eliminated by construction.

Strict Zero-Leakage Guarantee:
- Uses ONLY signals genuinely observable BEFORE order assignment / quote decision.
- Conservative cold-start defaults avoid inflating new or unreviewed brokers.
- Sentinel placeholder distances (>= 900 km / invalid) are never treated as genuine.
"""

from typing import List, Dict, Any
import numpy as np
import pandas as pd

from config.ranking_weights import (
    DEFAULT_RANKING_WEIGHTS,
    WEIGHT_TO_SCORE_COLUMN,
    validate_ranking_weights,
)

# Canonical source-of-truth categories synchronized with Flutter client
CANONICAL_VEHICLE_TYPES: List[str] = [
    "Truck",
    "Van",
    "Trailer",
    "Container",
    "PickUp Truck",
    "Shahzore",
    "Loader Rickshaw",
    "Other",
]

CANONICAL_CARGO_TYPES: List[str] = [
    "Furniture",
    "Plastic",
    "Glass",
    "Iron",
    "Machinery",
    "Other",
]

FEATURE_SCHEMA_VERSION = "2.0.0"

# Validated numeric inputs available prior to broker selection
NUMERIC_FEATURES: List[str] = [
    "active_drivers_count",
    "nearest_driver_distance_km",
    "avg_driver_distance_km",
    "broker_rating",
    "total_reviews",
    "verified_reviews_count",
    "total_requests",
    "accepted_requests",
    "completed_requests",
    "cancelled_requests",
    "broker_acceptance_rate",
    "broker_completion_rate",
    "broker_cancellation_rate",
    "avg_response_time_minutes",
    "broker_tenure_days",
    "is_verified",
    "shipment_weight_kg",
    "estimated_trip_distance_km",
]

# Missingness indicators so tree models distinguish unknown from zero
AVAILABILITY_FLAG_FEATURES: List[str] = [
    "has_reviews",
    "has_response_time",
    "has_history",
]

# Normalized priority factor scores in [0.0, 1.0]
PRIORITY_COMPONENT_FEATURES: List[str] = [
    "availability_score",
    "distance_score",
    "rating_score",
    "completion_score",
    "review_score",
    "cancellation_score",
    "acceptance_score",
    "response_time_score",
    "experience_score",
]

VEHICLE_ONEHOT_FEATURES: List[str] = [
    f"vehicle_{v.lower().replace(' ', '_')}" for v in CANONICAL_VEHICLE_TYPES
]

CARGO_ONEHOT_FEATURES: List[str] = [
    f"cargo_{c.lower().replace(' ', '_')}" for c in CANONICAL_CARGO_TYPES
]

ENGINEERED_FEATURES: List[str] = (
    AVAILABILITY_FLAG_FEATURES + PRIORITY_COMPONENT_FEATURES
)

MODEL_FEATURE_NAMES: List[str] = (
    NUMERIC_FEATURES
    + AVAILABILITY_FLAG_FEATURES
    + PRIORITY_COMPONENT_FEATURES
    + VEHICLE_ONEHOT_FEATURES
    + CARGO_ONEHOT_FEATURES
)


def _num_series(df: pd.DataFrame, col: str, default: float = 0.0) -> pd.Series:
    """Safely extracts a numeric float Series with missing/NaN replaced."""
    if col not in df.columns:
        return pd.Series(default, index=df.index, dtype=float)
    s = pd.to_numeric(df[col], errors="coerce").astype(float)
    return s.replace([np.inf, -np.inf], np.nan).fillna(default)


def compute_priority_component_scores(df: pd.DataFrame) -> pd.DataFrame:
    """
    Computes normalized [0.0, 1.0] priority scores matching the 9 configurable
    ranking factors, using conservative cold-start baselines and empirical-Bayes
    shrinkage so missing or tiny-sample records never score artificially high.
    """
    out = df.copy()

    # ── Numeric Inputs with Safe Bounds ──────────────────────────────────
    active_drivers = _num_series(out, "active_drivers_count", 0.0).clip(lower=0.0)

    # Sentinel distances >= 900 km (no valid driver) -> mark invalid via max cap
    nearest_raw = _num_series(out, "nearest_driver_distance_km", 999.0)
    has_valid_driver = (active_drivers > 0) & (nearest_raw >= 0.0) & (nearest_raw < 900.0)
    nearest_dist = nearest_raw.where(has_valid_driver, 150.0).clip(0.0, 150.0)

    avg_raw = _num_series(out, "avg_driver_distance_km", np.nan)
    avg_dist = avg_raw.where(avg_raw.notna() & (avg_raw >= 0.0) & (avg_raw < 900.0), nearest_dist)
    avg_dist = avg_dist.where(has_valid_driver, 150.0).clip(0.0, 150.0)

    rating = _num_series(out, "broker_rating", 0.0).clip(0.0, 5.0)
    total_reviews = _num_series(out, "total_reviews", 0.0).clip(lower=0.0)
    verified_reviews = _num_series(out, "verified_reviews_count", 0.0).clip(lower=0.0)
    verified_reviews = np.minimum(verified_reviews, total_reviews)

    total_req_missing = (
        out["total_requests"].isna()
        if "total_requests" in out.columns
        else pd.Series(True, index=out.index)
    )
    total_req = _num_series(out, "total_requests", 0.0).clip(lower=0.0)
    accepted_req = _num_series(out, "accepted_requests", 0.0).clip(lower=0.0)
    completed_req = _num_series(out, "completed_requests", 0.0).clip(lower=0.0)
    cancelled_req = _num_series(out, "cancelled_requests", 0.0).clip(lower=0.0)

    acc_rate_raw = _num_series(out, "broker_acceptance_rate", 0.0).clip(0.0, 100.0)
    comp_rate_raw = _num_series(out, "broker_completion_rate", 0.0).clip(0.0, 100.0)
    canc_rate_raw = _num_series(out, "broker_cancellation_rate", 0.0).clip(0.0, 100.0)

    resp_raw = _num_series(out, "avg_response_time_minutes", -1.0)
    has_response_time = (resp_raw >= 0.0).astype(float)
    resp_mins = resp_raw.where(resp_raw >= 0.0, 60.0).clip(0.0, 360.0)

    tenure_days = _num_series(out, "broker_tenure_days", 0.0).clip(lower=0.0)
    is_verified = _num_series(out, "is_verified", 0.0).clip(0.0, 1.0)

    # Historical sample presence indicators
    has_reviews = ((total_reviews > 0) & (rating > 0.0)).astype(float)
    has_history = (total_req > 0).astype(float)

    # Derive rate percentages safely from raw counters when available to avoid >100% bugs
    eff_total = np.maximum(total_req, accepted_req)
    eff_accepted = np.maximum(accepted_req, completed_req)
    implicit_rate_supplied = total_req_missing & ((comp_rate_raw > 0) | (acc_rate_raw > 0))
    eff_hist_n = np.where(eff_total > 0, eff_total, np.where(implicit_rate_supplied, 5.0, 0.0))

    # Completion denominator = eligible accepted shipments (or completed if counter lagging)
    raw_comp_frac = np.where(
        eff_accepted > 0,
        np.clip(completed_req / eff_accepted, 0.0, 1.0),
        np.where(
            (eff_total > 0) | implicit_rate_supplied,
            np.clip(comp_rate_raw / 100.0, 0.0, 1.0),
            0.0,
        ),
    )
    raw_acc_frac = np.where(
        (eff_total > 0) & (accepted_req > 0),
        np.clip(accepted_req / eff_total, 0.0, 1.0),
        np.where(
            (eff_total > 0) | implicit_rate_supplied,
            np.clip(acc_rate_raw / 100.0, 0.0, 1.0),
            0.0,
        ),
    )
    raw_canc_frac = np.where(
        (eff_total > 0) & (cancelled_req > 0),
        np.clip(cancelled_req / eff_total, 0.0, 1.0),
        np.where(
            (eff_total > 0) | implicit_rate_supplied,
            np.clip(canc_rate_raw / 100.0, 0.0, 1.0),
            0.0,
        ),
    )

    # Keep numeric columns clean on the output dataframe as well
    out["active_drivers_count"] = active_drivers
    out["nearest_driver_distance_km"] = np.where(has_valid_driver, nearest_dist, 999.0)
    out["avg_driver_distance_km"] = np.where(has_valid_driver, avg_dist, 999.0)
    out["broker_rating"] = rating
    out["total_reviews"] = total_reviews
    out["verified_reviews_count"] = verified_reviews
    out["total_requests"] = eff_total
    out["accepted_requests"] = eff_accepted
    out["completed_requests"] = completed_req
    out["cancelled_requests"] = cancelled_req
    out["broker_acceptance_rate"] = np.round(raw_acc_frac * 100.0, 2)
    out["broker_completion_rate"] = np.round(raw_comp_frac * 100.0, 2)
    out["broker_cancellation_rate"] = np.round(raw_canc_frac * 100.0, 2)
    out["avg_response_time_minutes"] = np.where(has_response_time > 0.5, resp_mins, -1.0)
    out["broker_tenure_days"] = tenure_days
    out["is_verified"] = is_verified
    out["shipment_weight_kg"] = _num_series(out, "shipment_weight_kg", 0.0).clip(0.0, 50000.0)
    out["estimated_trip_distance_km"] = _num_series(out, "estimated_trip_distance_km", 0.0).clip(0.0, 3000.0)

    out["has_reviews"] = has_reviews
    out["has_response_time"] = has_response_time
    out["has_history"] = has_history

    # ── Priority 1: Matching Online Driver Availability (weight = 25%) ────
    # Strictly monotonic with active_drivers_count (0 -> 0.0, 1 -> ~0.39, 3 -> ~0.78, 5 -> ~0.92)
    availability_score = np.where(
        has_valid_driver,
        1.0 - np.exp(-0.50 * active_drivers),
        0.0,
    )
    out["availability_score"] = np.clip(availability_score, 0.0, 1.0)

    # ── Priority 2: Driver Distance (weight = 20%) ────────────────────────
    # Straight-line great-circle distance decay (closer driver = closer to 1.0).
    # Zeroed if no valid eligible driver exists.
    nearest_decay = np.exp(-nearest_dist / 35.0)
    avg_decay = np.exp(-avg_dist / 45.0)
    dist_score = np.where(
        has_valid_driver,
        0.75 * nearest_decay + 0.25 * avg_decay,
        0.0,
    )
    out["distance_score"] = np.clip(dist_score, 0.0, 1.0)

    # ── Priority 3: Broker Rating (weight = 15%) ──────────────────────────
    # Never treat missing/0.0 rating as 5 stars.
    # Conservative unknown baseline = 0.40 (~2.0/5). When reviews exist, shrinks toward 2.75/5.
    prior_rating_norm = 0.55  # 2.75 / 5.0
    observed_rating_norm = np.clip(rating / 5.0, 0.0, 1.0)
    # Effective sample evidence from reviews or completed order feedback
    eff_rating_n = np.where(
        total_reviews > 0,
        total_reviews,
        np.where(rating > 0.0, np.maximum(1.0, np.minimum(completed_req, 5.0)), 0.0),
    )
    rating_score = np.where(
        rating > 0.0,
        (eff_rating_n * observed_rating_norm + 3.0 * prior_rating_norm) / (eff_rating_n + 3.0),
        0.40,
    )
    out["rating_score"] = np.clip(rating_score, 0.0, 1.0)

    # ── Priority 4: Order Completion Rate (weight = 15%) ──────────────────
    # Conservative cold-start baseline = 0.45 when no accepted orders exist.
    # Empirical Bayes shrinkage (m=5 toward 0.55) stops 1/1 (100%) beating 19/20 (95%).
    comp_prior = 0.55
    comp_score = np.where(
        eff_accepted > 0,
        (eff_accepted * raw_comp_frac + 5.0 * comp_prior) / (eff_accepted + 5.0),
        np.where(
            eff_hist_n > 0,
            (eff_hist_n * raw_comp_frac + 5.0 * comp_prior) / (eff_hist_n + 5.0),
            0.45,
        ),
    )
    out["completion_score"] = np.clip(comp_score, 0.0, 1.0)

    # ── Priority 5: Genuine Customer Reviews (weight = 10%) ───────────────
    # Zero reviews = 0.0 score (never fabricate review bonus).
    star_quality = np.clip((rating - 1.0) / 4.0, 0.0, 1.0)
    vol_conf = np.clip(np.log1p(total_reviews) / np.log1p(25.0), 0.0, 1.0)
    verified_ratio = np.where(
        total_reviews > 0, np.clip(verified_reviews / total_reviews, 0.0, 1.0), 0.0
    )
    review_score = np.where(
        (total_reviews > 0) & (rating > 0.0),
        star_quality * (0.25 + 0.60 * vol_conf + 0.15 * verified_ratio),
        0.0,
    )
    out["review_score"] = np.clip(review_score, 0.0, 1.0)

    # ── Priority 6: Cancellation Rate (weight = 7%) ───────────────────────
    # Lower cancellation = higher score. Unknown history = 0.45 (not 1.0!).
    low_canc = 1.0 - raw_canc_frac
    canc_prior = 0.50
    canc_score = np.where(
        eff_hist_n > 0,
        (eff_hist_n * low_canc + 5.0 * canc_prior) / (eff_hist_n + 5.0),
        0.45,
    )
    out["cancellation_score"] = np.clip(canc_score, 0.0, 1.0)

    # ── Priority 7: Acceptance Rate (weight = 4%) ─────────────────────────
    acc_prior = 0.50
    acc_score = np.where(
        eff_hist_n > 0,
        (eff_hist_n * raw_acc_frac + 5.0 * acc_prior) / (eff_hist_n + 5.0),
        0.45,
    )
    out["acceptance_score"] = np.clip(acc_score, 0.0, 1.0)

    # ── Priority 8: Response Time (weight = 2%) ───────────────────────────
    # Faster response -> higher score. Missing response time -> conservative 0.40.
    resp_score = np.where(
        has_response_time > 0.5,
        np.exp(-resp_mins / 45.0),
        0.40,
    )
    out["response_time_score"] = np.clip(resp_score, 0.0, 1.0)

    # ── Priority 9: Experience & Other Verified Factors (weight = 2%) ─────
    exp_orders = np.clip(np.log1p(completed_req) / np.log1p(100.0), 0.0, 1.0)
    exp_reqs = np.clip(np.log1p(eff_total) / np.log1p(150.0), 0.0, 1.0)
    exp_tenure = np.clip(tenure_days / 365.0, 0.0, 1.0)
    exp_score = 0.50 * exp_orders + 0.25 * exp_reqs + 0.15 * exp_tenure + 0.10 * is_verified
    out["experience_score"] = np.clip(exp_score, 0.0, 1.0)

    return out


def compute_weighted_priority_score(
    df_scores: pd.DataFrame,
    weights: Dict[str, float] | None = None,
) -> np.ndarray:
    """
    Computes the configurable linear priority score in [0.0, 1.0] across
    precomputed priority component scores.
    """
    valid_weights = validate_ranking_weights(weights or DEFAULT_RANKING_WEIGHTS)
    total = np.zeros(len(df_scores), dtype=float)
    for w_key, w_val in valid_weights.items():
        score_col = WEIGHT_TO_SCORE_COLUMN[w_key]
        total += w_val * df_scores[score_col].values.astype(float)
    return np.clip(total, 0.0, 1.0)


def build_feature_matrix(df: pd.DataFrame) -> pd.DataFrame:
    """
    Transforms candidate records into the exact ordered 29+14=44-column numeric
    feature matrix consumed identically by model training and live inference.
    """
    df_feat = compute_priority_component_scores(df)

    # One-hot encode canonical vehicle types cleanly
    req_veh = (
        df_feat["required_vehicle_type"].astype(str).str.strip().str.lower()
        if "required_vehicle_type" in df_feat.columns
        else pd.Series("", index=df_feat.index)
    )
    for v in CANONICAL_VEHICLE_TYPES:
        col_name = f"vehicle_{v.lower().replace(' ', '_')}"
        df_feat[col_name] = (req_veh == v.lower()).astype(float)

    # One-hot encode canonical cargo types cleanly
    cargo_raw = (
        df_feat["cargo_type"].astype(str).str.strip().str.lower()
        if "cargo_type" in df_feat.columns
        else pd.Series("other", index=df_feat.index)
    )
    known_cargos = {c.lower() for c in CANONICAL_CARGO_TYPES}
    cargo_clean = cargo_raw.where(cargo_raw.isin(known_cargos), "other")
    for c in CANONICAL_CARGO_TYPES:
        col_name = f"cargo_{c.lower().replace(' ', '_')}"
        df_feat[col_name] = (cargo_clean == c.lower()).astype(float)

    return df_feat[MODEL_FEATURE_NAMES].fillna(0.0)


def get_feature_schema() -> Dict[str, Any]:
    """Returns metadata describing canonical categories and exact ordered features."""
    return {
        "version": FEATURE_SCHEMA_VERSION,
        "canonical_vehicle_types": CANONICAL_VEHICLE_TYPES,
        "canonical_cargo_types": CANONICAL_CARGO_TYPES,
        "numeric_features": NUMERIC_FEATURES,
        "availability_flag_features": AVAILABILITY_FLAG_FEATURES,
        "priority_component_features": PRIORITY_COMPONENT_FEATURES,
        "engineered_features": ENGINEERED_FEATURES,
        "model_features": MODEL_FEATURE_NAMES,
        "feature_count": len(MODEL_FEATURE_NAMES),
        "target_columns": ["is_successful", "relevance_grade"],
    }
