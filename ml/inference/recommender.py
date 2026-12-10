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
    MAX_DRIVER_HEARTBEAT_AGE_SECONDS,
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
from inference.ranking_strategy import (
    RANKING_STRATEGIES,
    score_candidates,
    strategy_from_env,
    validate_hybrid_weights,
    weights_from_env,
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
        top_k: int = 1,
        ranking_weights: Optional[Dict[str, float]] = None,
        ml_blend_weight: float = DEFAULT_ML_BLEND_WEIGHT,
        require_fresh_heartbeat: bool = True,
        max_heartbeat_age_seconds: int = MAX_DRIVER_HEARTBEAT_AGE_SECONDS,
        ranking_strategy: Optional[str] = None,
        hybrid_weights: Optional[Dict[str, float]] = None,
    ):
        self.model_path = model_path
        self.schema_path = schema_path
        self.meta_path = meta_path
        self.max_driver_distance_km = max_driver_distance_km
        self.top_k = max(1, int(top_k))
        self.require_fresh_heartbeat = require_fresh_heartbeat
        self.max_heartbeat_age_seconds = max_heartbeat_age_seconds
        self.ranking_weights = validate_ranking_weights(
            ranking_weights or dict(DEFAULT_RANKING_WEIGHTS)
        )
        if not (0.0 <= ml_blend_weight <= 1.0):
            raise ValueError(f"ml_blend_weight must be in [0.0, 1.0], got {ml_blend_weight}")
        self.ml_blend_weight = float(ml_blend_weight)
        self.priority_blend_weight = round(1.0 - self.ml_blend_weight, 6)
        # Final ranking strategy validated in training/model_selection_report.py.
        self.ranking_strategy = ranking_strategy or strategy_from_env()
        if self.ranking_strategy not in RANKING_STRATEGIES:
            raise ValueError(f"Unknown ranking strategy '{self.ranking_strategy}'")
        self.hybrid_weights = dict(hybrid_weights or weights_from_env())
        if self.ranking_strategy in ("ml_distance", "ml_distance_performance"):
            validate_hybrid_weights(self.hybrid_weights, self.ranking_strategy)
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
    ) -> tuple[List[str], Dict[str, Any], List[str], str, Dict[str, Any]]:
        """
        Builds human-readable ranking explanations, concise actual-metric tags,
        natural recommendation summary, actual metrics dict, and per-factor breakdown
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

        active_drivers = int(row["active_drivers_count"])
        dist = float(row["nearest_driver_distance_km"])
        req_vehicle = str(row["required_vehicle_type"])
        total_req = int(score_row["total_requests"])
        total_reviews = int(row.get("total_reviews", 0))
        rating = float(row["broker_rating"])
        comp_rate = float(score_row["broker_completion_rate"])
        canc_rate = float(score_row["broker_cancellation_rate"])
        acc_rate = float(score_row["broker_acceptance_rate"])
        completed_req = int(score_row["completed_requests"])
        resp_mins = float(row.get("avg_response_time_minutes", -1.0))

        # Actual verified metrics (None when unavailable so UI displays "Not available")
        actual_metrics: Dict[str, Any] = {
            "broker_status": "Online",
            "driver_availability": "Online / Available",
            "required_vehicle": req_vehicle,
            "active_matching_drivers": active_drivers,
            "nearest_driver_distance_km": dist,
            "avg_driver_distance_km": float(row["avg_driver_distance_km"]),
            "broker_rating": round(rating, 1) if rating > 0.0 else None,
            "total_reviews": total_reviews,
            "completion_rate": round(comp_rate, 1) if total_req > 0 else None,
            "cancellation_rate": round(canc_rate, 1) if total_req > 0 else None,
            "acceptance_rate": round(acc_rate, 1) if total_req > 0 else None,
            "completed_requests": completed_req,
            "total_requests": total_req,
            "avg_response_time_minutes": round(resp_mins, 1) if resp_mins >= 0.0 else None,
        }

        # Actual metric tags (strictly from real observed data)
        metric_tags: List[str] = [
            "Online",
            f"{active_drivers} {req_vehicle} Available" if active_drivers > 1 else "Driver Available",
            f"{req_vehicle} Match",
            f"{dist:.1f} km Away",
        ]
        if rating > 0.0:
            metric_tags.append(f"{rating:.1f} \u2605 Rating")
        if total_reviews > 0:
            metric_tags.append(f"{total_reviews} {'Review' if total_reviews == 1 else 'Reviews'}")
        if total_req > 0:
            metric_tags.append(f"{comp_rate:.0f}% Completion")
            metric_tags.append(f"{canc_rate:.0f}% Cancellation")
            metric_tags.append(f"{acc_rate:.0f}% Acceptance")

        # Natural recommendation summary sentence built strictly from verified traits
        clauses: List[str] = []
        if dist <= 15.0:
            clauses.append(
                f"has {'multiple' if active_drivers > 1 else 'an'} available {req_vehicle} driver{'s' if active_drivers > 1 else ''} nearby ({dist:.1f} km away)"
            )
        else:
            clauses.append(
                f"is online with {active_drivers} available {req_vehicle} driver{'s' if active_drivers > 1 else ''} ({dist:.1f} km away)"
            )

        if total_req > 0 and comp_rate >= 80.0:
            clauses.append(f"a {comp_rate:.0f}% completion rate")
        if rating >= 4.0 and total_reviews > 0:
            clauses.append(f"a {rating:.1f} customer rating across {total_reviews} verified {'review' if total_reviews == 1 else 'reviews'}")
        elif rating >= 4.0:
            clauses.append(f"a {rating:.1f} rating")
        if total_req > 0 and canc_rate <= 10.0:
            clauses.append(f"a low {canc_rate:.0f}% cancellation rate")

        if len(clauses) == 1:
            summary = f"Recommended because this Broker {clauses[0]}."
        elif len(clauses) == 2:
            summary = f"Recommended because this Broker {clauses[0]} and {clauses[1]}."
        else:
            summary = f"Recommended because this Broker {', '.join(clauses[:-1])}, and {clauses[-1]}."

        explanations: List[str] = [
            f"Online broker with {active_drivers} available {req_vehicle} driver(s).",
            f"Nearest driver is {dist:.1f} km away (straight-line Haversine distance; fleet avg {row['avg_driver_distance_km']:.1f} km).",
        ]

        if total_reviews > 0 and rating > 0:
            explanations.append(
                f"Rating {rating:.1f}/5.0 across {total_reviews} verified customer review(s)."
            )
        else:
            explanations.append(
                "No verified customer reviews recorded yet (conservative baseline applied)."
            )

        if total_req > 0:
            explanations.append(
                f"Order track record ({total_req} requests): {comp_rate:.1f}% completion, "
                f"{canc_rate:.1f}% cancellation, {acc_rate:.1f}% acceptance."
            )
        else:
            explanations.append(
                "New/cold-start broker with 0 historical orders (conservative baseline applied)."
            )

        if resp_mins >= 0.0:
            explanations.append(
                f"Average response time: {resp_mins:.1f} minutes."
            )

        return explanations, breakdown, metric_tags, summary, actual_metrics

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
        include_candidate_snapshots: bool = False,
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

            # Priority Gate 1 & 3 & 4: Matching vehicle + online available driver + valid GPS + fresh heartbeat
            nearest_dist, avg_dist, active_count = find_driver_fleet_metrics(
                pickup_lat=pickup_lat,
                pickup_lng=pickup_lng,
                drivers=drivers,
                required_vehicle_type=norm_vtype,
                max_heartbeat_age_seconds=self.max_heartbeat_age_seconds,
                require_fresh_heartbeat=self.require_fresh_heartbeat,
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
        final_scores = score_candidates(
            self.ranking_strategy,
            ml_scores,
            df_scores,
            weights=self.hybrid_weights,
            legacy_priority_score=priority_scores,
            legacy_ml_weight=self.ml_blend_weight,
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
            (
                explanations,
                breakdown,
                metric_tags,
                summary,
                actual_metrics,
            ) = self.build_explanation_and_breakdown(
                row=cand,
                score_row=score_row,
                weights=self.ranking_weights,
                ml_score=ml_sc,
                priority_score=pri_sc,
                final_score=fin_sc,
            )

            resp_mins = cand["avg_response_time_minutes"]
            broker_loc = str(
                orig_b.get("city")
                or orig_b.get("location")
                or orig_b.get("address")
                or ""
            ).strip()
            broker_photo = str(
                orig_b.get("profile_image_url")
                or orig_b.get("profileImage")
                or orig_b.get("photoUrl")
                or ""
            ).strip()
            raw_active_orders = orig_b.get("active_orders_count")
            if raw_active_orders is None:
                raw_active_orders = orig_b.get("active_orders")
            if raw_active_orders is None:
                raw_active_orders = max(
                    0,
                    int(score_row["accepted_requests"]) - int(score_row["completed_requests"]),
                )
            verif_str = str(orig_b.get("verification_status") or "").lower().strip()
            is_verif_display = bool(
                cand["is_verified"] >= 0.5
                or orig_b.get("email_verified") is True
                or orig_b.get("email_verified_by_admin") is True
                or "verified" in verif_str
            )
            results.append(
                {
                    "broker_id": cand["broker_id"],
                    "broker_name": cand["broker_name"],
                    "broker_phone": orig_b.get("phone") or orig_b.get("phone_number") or "",
                    "broker_location": broker_loc,
                    "broker_photo_url": broker_photo,
                    "broker_rating": round(float(cand["broker_rating"]), 2),
                    "total_reviews": int(cand["total_reviews"]),
                    "nearest_driver_distance_km": cand["nearest_driver_distance_km"],
                    "avg_driver_distance_km": cand["avg_driver_distance_km"],
                    "active_drivers_count": cand["active_drivers_count"],
                    "active_orders_count": max(0, int(raw_active_orders or 0)),
                    "recommendation_score": round(fin_sc, 4),
                    "ml_score": round(ml_sc, 4),
                    "priority_score": round(pri_sc, 4),
                    "required_vehicle_type": norm_vtype,
                    "reason_codes": reason_codes,
                    "recommendation_tags": metric_tags,
                    "recommendation_summary": summary,
                    "actual_metrics": actual_metrics,
                    "ranking_explanation": explanations,
                    "score_breakdown": breakdown,
                    "distance_metric": "straight_line_haversine_km",
                    "model_version": model_ver,
                    "is_verified": is_verif_display,
                    "completed_requests": int(score_row["completed_requests"]),
                    "total_requests": int(score_row["total_requests"]),
                    "completion_rate": float(score_row["broker_completion_rate"]),
                    "acceptance_rate": float(score_row["broker_acceptance_rate"]),
                    "cancellation_rate": float(score_row["broker_cancellation_rate"]),
                    "avg_response_time_minutes": round(float(resp_mins), 1) if resp_mins >= 0.0 else None,
                    "_tie_rating": float(score_row["rating_score"]),
                }
            )

        # Deterministic sort honoring Priority order & unambiguous tie-breaking
        results.sort(
            key=lambda r: (
                -round(r["recommendation_score"], 6),
                -r["active_drivers_count"],
                r["nearest_driver_distance_km"],
                -r["broker_rating"],
                -r["completion_rate"],
                r["cancellation_rate"],
                -r["acceptance_rate"],
                -r["completed_requests"],
                r["broker_id"],
            ),
        )

        top_recommendations = results[: self.top_k]
        for rank, item in enumerate(top_recommendations, 1):
            item.pop("_tie_rating", None)
            item["rank"] = rank

        response_payload: Dict[str, Any] = {
            "recommendations": top_recommendations,
            "total_eligible_brokers": total_eligible,
            "ai_executed": True,
            "ranking_strategy": self.ranking_strategy,
        }
        if include_candidate_snapshots:
            for item in results:
                item.pop("_tie_rating", None)
            response_payload["candidate_rows"] = [
                {k: v for k, v in cand.items() if k != "original_broker"} for cand in candidates
            ]
            response_payload["all_ranked_results"] = results
        return response_payload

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
