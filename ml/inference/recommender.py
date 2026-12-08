"""
ml/inference/recommender.py

Core inference, hard-eligibility filtering, configurable priority weighting,
and explainable ranking engine for TruckLink AI v2 Broker Recommendations.

Priority Order Enforced:
- Hard Gates (Pre-Filter): Broker Online Status + Matching Available Vehicle Driver + Valid GPS (<= max_driver_distance_km)
- Ranked Factors:
  1. Matching online Driver availability (default 25%)
  2. Nearest & fleet straight-line Haversine distance (default 20%)
  3. Broker rating (default 15%)
  4. Order completion rate (default 15%)
  5. Genuine customer reviews (default 10%)
  6. Low cancellation rate (default 7%)
  7. Acceptance rate (default 4%)
  8. Response time (default 2%)
  9. Experience & verified status (default 2%)
"""

import json
import os
from typing import Any, Dict, List, Optional

import joblib
import numpy as np
import pandas as pd

from config.ranking_weights import (
    DEFAULT_ML_BLEND_WEIGHT,
    DEFAULT_PRIORITY_BLEND_WEIGHT,
    DEFAULT_RANKING_WEIGHTS,
    HUMAN_READABLE_FACTOR_NAMES,
    RANKING_WEIGHT_KEYS,
    WEIGHT_TO_SCORE_COLUMN,
    validate_ranking_weights,
)
from inference.feature_builder import (
    build_candidate_row,
    find_driver_fleet_metrics,
    haversine_km,
    normalize_vehicle_string,
)
from training.feature_engineering import (
    CANONICAL_VEHICLE_TYPES,
    build_feature_matrix,
    compute_priority_component_scores,
    compute_weighted_priority_score,
)

BASE_DIR = os.path.dirname(os.path.dirname(__file__))
DEFAULT_MODEL_PATH = os.path.join(BASE_DIR, "models", "broker_recommender.pkl")
DEFAULT_SCHEMA_PATH = os.path.join(BASE_DIR, "models", "feature_schema.json")
DEFAULT_META_PATH = os.path.join(BASE_DIR, "models", "model_metadata.json")


class BrokerRecommender:
    def __init__(
        self,
        model_path: str = DEFAULT_MODEL_PATH,
        schema_path: str = DEFAULT_SCHEMA_PATH,
        meta_path: str = DEFAULT_META_PATH,
        max_driver_distance_km: float = 150.0,
        top_k: int = 3,
        ranking_weights: Optional[Dict[str, float]] = None,
        ml_blend_weight: float = DEFAULT_ML_BLEND_WEIGHT,
    ):
        self.model_path = model_path
        self.schema_path = schema_path
        self.meta_path = meta_path
        self.max_driver_distance_km = max_driver_distance_km
        self.top_k = top_k
        self.ranking_weights = validate_ranking_weights(
            ranking_weights or dict(DEFAULT_RANKING_WEIGHTS)
        )
        if not (0.0 <= ml_blend_weight <= 1.0):
            raise ValueError(f"ml_blend_weight must be in [0.0, 1.0], got {ml_blend_weight}")
        self.ml_blend_weight = float(ml_blend_weight)
        self.priority_blend_weight = round(1.0 - self.ml_blend_weight, 6)
        self._load_artifacts()

    def _load_artifacts(self) -> None:
        if not os.path.exists(self.model_path):
            raise FileNotFoundError(f"Trained model missing at: {self.model_path}")
        self.model = joblib.load(self.model_path)

        with open(self.schema_path, "r", encoding="utf-8") as f:
            self.schema = json.load(f)

        if os.path.exists(self.meta_path):
            with open(self.meta_path, "r", encoding="utf-8") as f:
                self.metadata = json.load(f)
        else:
            self.metadata = {"model_type": type(self.model).__name__, "version": "2.0.0"}

    def update_ranking_weights(
        self,
        new_weights: Dict[str, float],
        ml_blend_weight: Optional[float] = None,
    ) -> None:
        """Validates and updates ranking weights cleanly at runtime."""
        self.ranking_weights = validate_ranking_weights(new_weights)
        if ml_blend_weight is not None:
            if not (0.0 <= ml_blend_weight <= 1.0):
                raise ValueError(f"ml_blend_weight must be in [0.0, 1.0], got {ml_blend_weight}")
            self.ml_blend_weight = float(ml_blend_weight)
            self.priority_blend_weight = round(1.0 - self.ml_blend_weight, 6)

    @staticmethod
    def is_broker_eligible_status(broker: Dict[str, Any]) -> bool:
        """Returns True iff broker account is active, verified/non-deleted, and online."""
        b_status = str(broker.get("status", "active")).lower().strip()
        if b_status in (
            "blocked",
            "suspended",
            "inactive",
            "offline",
            "deleted",
            "pending",
            "unverified",
            "waiting_for_email_verification",
        ):
            return False

        if broker.get("email_verified") is False:
            return False

        avail_status = str(broker.get("availability_status", "online")).lower().strip()
        if avail_status == "offline":
            return False

        if broker.get("is_online") is False or broker.get("isOnline") is False:
            return False

        return True

    @staticmethod
    def generate_reason_codes(row: Dict[str, Any]) -> List[str]:
        """Generates machine-explainable reason codes grounded strictly in computed data."""
        reasons: List[str] = []
        dist = float(row["nearest_driver_distance_km"])
        active_drivers = int(row["active_drivers_count"])
        rating = float(row["broker_rating"])
        total_reviews = int(row.get("total_reviews", 0))
        comp = float(row["broker_completion_rate"])
        acc = float(row["broker_acceptance_rate"])
        canc = float(row["broker_cancellation_rate"])
        total_req = float(row.get("total_requests") or 0)

        if active_drivers >= 2:
            reasons.append("MULTIPLE_VEHICLES_AVAILABLE")

        if dist <= 20.0:
            reasons.append("DRIVER_CLOSE_PROXIMITY")
        elif dist <= 50.0:
            reasons.append("NEARBY_ACTIVE_DRIVER")

        if rating >= 4.4 and (total_reviews >= 1 or total_req >= 3):
            reasons.append("TOP_RATED_BROKER")

        if total_req >= 3 and comp >= 85.0:
            reasons.append("HIGH_COMPLETION_RATE")

        if total_reviews >= 1 and rating >= 4.0:
            reasons.append("VERIFIED_CUSTOMER_REVIEWS")

        if total_req >= 3 and canc <= 10.0:
            reasons.append("LOW_CANCELLATION_RATE")

        if total_req >= 3 and acc >= 85.0:
            reasons.append("HIGH_ACCEPTANCE_RATE")

        reasons.extend(["MATCHING_DRIVERS_AVAILABLE", "REQUIRED_VEHICLE_VERIFIED"])
        return reasons

    @staticmethod
    def build_explanation_and_breakdown(
        row: Dict[str, Any],
        score_row: pd.Series,
        weights: Dict[str, float],
        ml_score: float,
        priority_score: float,
        final_score: float,
    ) -> tuple[List[str], Dict[str, Any]]:
        """
        Builds human-readable ranking explanations and detailed per-factor breakdown
        derived exclusively from verified inputs (no fabricated claims).
        """
        factors: Dict[str, Any] = {}
        for w_key in RANKING_WEIGHT_KEYS:
            score_col = WEIGHT_TO_SCORE_COLUMN[w_key]
            norm_val = round(float(score_row[score_col]), 4)
            w_val = float(weights[w_key])
            factors[w_key] = {
                "label": HUMAN_READABLE_FACTOR_NAMES[w_key],
                "normalized_score": norm_val,
                "weight_percent": round(w_val * 100.0, 2),
                "weighted_contribution": round(norm_val * w_val, 4),
            }

        breakdown = {
            "final_score": round(float(final_score), 4),
            "ml_score": round(float(ml_score), 4),
            "priority_score": round(float(priority_score), 4),
            "distance_metric": "straight_line_haversine_km",
            "factors": factors,
        }

        explanations: List[str] = [
            f"Online broker with {int(row['active_drivers_count'])} available {row['required_vehicle_type']} driver(s).",
            f"Nearest driver is {row['nearest_driver_distance_km']:.1f} km away (straight-line Haversine distance; fleet avg {row['avg_driver_distance_km']:.1f} km).",
        ]

        total_req = int(score_row["total_requests"])
        if int(row.get("total_reviews", 0)) > 0 and row["broker_rating"] > 0:
            explanations.append(
                f"Rating {row['broker_rating']:.1f}/5.0 across {int(row['total_reviews'])} verified customer review(s)."
            )
        else:
            explanations.append(
                "No verified customer reviews recorded yet (conservative baseline applied)."
            )

        if total_req > 0:
            explanations.append(
                f"Order track record ({total_req} requests): {score_row['broker_completion_rate']:.1f}% completion, "
                f"{score_row['broker_cancellation_rate']:.1f}% cancellation, {score_row['broker_acceptance_rate']:.1f}% acceptance."
            )
        else:
            explanations.append(
                "New/cold-start broker with 0 historical orders (conservative baseline applied)."
            )

        if float(row.get("avg_response_time_minutes", -1.0)) >= 0.0:
            explanations.append(
                f"Average response time: {row['avg_response_time_minutes']:.1f} minutes."
            )

        return explanations, breakdown

    def recommend_brokers_with_meta(
        self,
        pickup_lat: float,
        pickup_lng: float,
        required_vehicle_type: str,
        brokers_data: List[Dict[str, Any]],
        broker_drivers_map: Dict[str, List[Dict[str, Any]]],
        cargo_type: Optional[str] = None,
        weight: Optional[float] = None,
        drop_lat: Optional[float] = None,
        drop_lng: Optional[float] = None,
    ) -> Dict[str, Any]:
        """
        Pre-filters brokers by strict online status, vehicle compatibility, active driver
        availability, and valid driver proximity BEFORE running ML + priority ranking.
        If zero eligible brokers exist, ML inference is SKIPPED (`ai_executed = False`).
        """
        norm_vtype = normalize_vehicle_string(required_vehicle_type)
        if norm_vtype not in CANONICAL_VEHICLE_TYPES:
            raise ValueError(
                f"Unsupported vehicle type '{required_vehicle_type}'. "
                f"Must be one of canonical categories: {CANONICAL_VEHICLE_TYPES}"
            )

        estimated_trip_km: Optional[float] = None
        if (
            drop_lat is not None
            and drop_lng is not None
            and not (abs(drop_lat) < 0.001 and abs(drop_lng) < 0.001)
        ):
            try:
                estimated_trip_km = haversine_km(pickup_lat, pickup_lng, drop_lat, drop_lng)
            except ValueError:
                estimated_trip_km = None

        candidates: List[Dict[str, Any]] = []
        for broker in brokers_data:
            broker_id = broker.get("id") or broker.get("broker_id") or broker.get("uid") or ""
            if not broker_id:
                continue

            # Priority Gate 2: Broker must be online & non-blocked
            if not self.is_broker_eligible_status(broker):
                continue

            drivers = broker_drivers_map.get(broker_id, [])
            if not drivers:
                continue

            # Priority Gate 1 & 3 & 4: Matching vehicle + online available driver + valid GPS
            nearest_dist, avg_dist, active_count = find_driver_fleet_metrics(
                pickup_lat=pickup_lat,
                pickup_lng=pickup_lng,
                drivers=drivers,
                required_vehicle_type=norm_vtype,
            )

            if nearest_dist is None or active_count == 0:
                continue
            if nearest_dist > self.max_driver_distance_km:
                continue

            cand_row = build_candidate_row(
                broker=broker,
                nearest_driver_dist_km=nearest_dist,
                active_drivers_count=active_count,
                required_vehicle_type=norm_vtype,
                avg_driver_dist_km=avg_dist,
                cargo_type=cargo_type,
                shipment_weight_kg=weight,
                estimated_trip_distance_km=estimated_trip_km,
            )
            cand_row["original_broker"] = broker
            candidates.append(cand_row)

        total_eligible = len(candidates)

        # Scenario A: Zero eligible brokers -> DO NOT invoke ML model
        if total_eligible == 0:
            return {
                "recommendations": [],
                "total_eligible_brokers": 0,
                "ai_executed": False,
            }

        df_candidates = pd.DataFrame(candidates)
        df_scores = compute_priority_component_scores(df_candidates)
        X = build_feature_matrix(df_candidates)

        if hasattr(self.model, "predict_proba"):
            ml_scores = self.model.predict_proba(X)[:, 1]
        else:
            raw_pred = np.asarray(self.model.predict(X), dtype=float)
            ml_scores = 1.0 / (1.0 + np.exp(-np.clip(raw_pred, -10.0, 10.0)))

        priority_scores = compute_weighted_priority_score(df_scores, self.ranking_weights)
        final_scores = np.clip(
            self.ml_blend_weight * ml_scores + self.priority_blend_weight * priority_scores,
            0.0,
            1.0,
        )

        results: List[Dict[str, Any]] = []
        model_ver = str(self.metadata.get("version", "2.0.0"))

        for idx in range(len(candidates)):
            cand = candidates[idx]
            score_row = df_scores.iloc[idx]
            orig_b = cand["original_broker"]
            ml_sc = float(ml_scores[idx])
            pri_sc = float(priority_scores[idx])
            fin_sc = float(final_scores[idx])

            reason_codes = self.generate_reason_codes(cand)
            explanations, breakdown = self.build_explanation_and_breakdown(
                row=cand,
                score_row=score_row,
                weights=self.ranking_weights,
                ml_score=ml_sc,
                priority_score=pri_sc,
                final_score=fin_sc,
            )

            resp_mins = cand["avg_response_time_minutes"]
            results.append(
                {
                    "broker_id": cand["broker_id"],
                    "broker_name": cand["broker_name"],
                    "broker_phone": orig_b.get("phone") or orig_b.get("phone_number") or "",
                    "broker_rating": round(float(cand["broker_rating"]), 2),
                    "total_reviews": int(cand["total_reviews"]),
                    "nearest_driver_distance_km": cand["nearest_driver_distance_km"],
                    "avg_driver_distance_km": cand["avg_driver_distance_km"],
                    "active_drivers_count": cand["active_drivers_count"],
                    "recommendation_score": round(fin_sc, 4),
                    "ml_score": round(ml_sc, 4),
                    "priority_score": round(pri_sc, 4),
                    "required_vehicle_type": norm_vtype,
                    "reason_codes": reason_codes,
                    "ranking_explanation": explanations,
                    "score_breakdown": breakdown,
                    "distance_metric": "straight_line_haversine_km",
                    "model_version": model_ver,
                    "is_verified": bool(cand["is_verified"] >= 0.5),
                    "completed_requests": int(score_row["completed_requests"]),
                    "total_requests": int(score_row["total_requests"]),
                    "completion_rate": float(score_row["broker_completion_rate"]),
                    "acceptance_rate": float(score_row["broker_acceptance_rate"]),
                    "cancellation_rate": float(score_row["broker_cancellation_rate"]),
                    "avg_response_time_minutes": round(float(resp_mins), 1) if resp_mins >= 0.0 else None,
                    "_tie_rating": float(score_row["rating_score"]),
                }
            )

        # Deterministic sort honoring Priority 1 & 2 tie-breakers
        results.sort(
            key=lambda r: (
                r["recommendation_score"],
                r["active_drivers_count"],
                -r["nearest_driver_distance_km"],
                r["_tie_rating"],
            ),
            reverse=True,
        )

        top_recommendations = results[: self.top_k]
        for rank, item in enumerate(top_recommendations, 1):
            item.pop("_tie_rating", None)
            item["rank"] = rank

        return {
            "recommendations": top_recommendations,
            "total_eligible_brokers": total_eligible,
            "ai_executed": True,
        }

    def recommend_brokers(
        self,
        pickup_lat: float,
        pickup_lng: float,
        required_vehicle_type: str,
        brokers_data: List[Dict[str, Any]],
        broker_drivers_map: Dict[str, List[Dict[str, Any]]],
        cargo_type: Optional[str] = None,
        weight: Optional[float] = None,
        drop_lat: Optional[float] = None,
        drop_lng: Optional[float] = None,
    ) -> List[Dict[str, Any]]:
        """Backwards-compatible wrapper returning ranked Top-K broker list."""
        outcome = self.recommend_brokers_with_meta(
            pickup_lat=pickup_lat,
            pickup_lng=pickup_lng,
            required_vehicle_type=required_vehicle_type,
            brokers_data=brokers_data,
            broker_drivers_map=broker_drivers_map,
            cargo_type=cargo_type,
            weight=weight,
            drop_lat=drop_lat,
            drop_lng=drop_lng,
        )
        return outcome["recommendations"]
