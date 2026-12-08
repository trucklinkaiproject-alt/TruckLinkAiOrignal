"""
ml/config/ranking_weights.py

Centralized, validated ranking-weight configuration for the TruckLink AI
Broker Recommendation Engine.

Note on mandatory eligibility gates vs. weighted ranking:
- Broker online status and matching online vehicle availability are mandatory
  pre-filters enforced BEFORE scoring/ranking. Offline brokers or brokers with
  zero available matching drivers are never admitted into recommendations.
- Once eligible, candidates are scored using these normalized priority factors
  combined with the trained ML ranking probability.
"""

import math
from typing import Dict

# Priority-ordered factor keys matching business specification
RANKING_WEIGHT_KEYS = (
    "matching_driver_availability",  # Priority 1 (25%)
    "distance",                      # Priority 2 (20%)
    "broker_rating",                 # Priority 3 (15%)
    "completion_rate",               # Priority 4 (15%)
    "customer_reviews",              # Priority 5 (10%)
    "cancellation_rate",             # Priority 6 (7%)
    "acceptance_rate",               # Priority 7 (4%)
    "response_time",                 # Priority 8 (2%)
    "experience_and_other",          # Priority 9 (2%)
)

# Default normalized weights (must sum strictly to 1.00 / 100%)
DEFAULT_RANKING_WEIGHTS: Dict[str, float] = {
    "matching_driver_availability": 0.25,
    "distance": 0.20,
    "broker_rating": 0.15,
    "completion_rate": 0.15,
    "customer_reviews": 0.10,
    "cancellation_rate": 0.07,
    "acceptance_rate": 0.04,
    "response_time": 0.02,
    "experience_and_other": 0.02,
}

# Mapping between weight keys and normalized score column names produced by
# feature_engineering.compute_priority_component_scores()
WEIGHT_TO_SCORE_COLUMN: Dict[str, str] = {
    "matching_driver_availability": "availability_score",
    "distance": "distance_score",
    "broker_rating": "rating_score",
    "completion_rate": "completion_score",
    "customer_reviews": "review_score",
    "cancellation_rate": "cancellation_score",
    "acceptance_rate": "acceptance_score",
    "response_time": "response_time_score",
    "experience_and_other": "experience_score",
}

HUMAN_READABLE_FACTOR_NAMES: Dict[str, str] = {
    "matching_driver_availability": "Matching Online Driver Availability",
    "distance": "Nearest & Fleet Driver Distance",
    "broker_rating": "Verified Broker Rating",
    "completion_rate": "Order Completion Rate",
    "customer_reviews": "Customer Reviews",
    "cancellation_rate": "Low Cancellation Rate",
    "acceptance_rate": "Request Acceptance Rate",
    "response_time": "Response Time",
    "experience_and_other": "Experience & Verification",
}

# Balance between trained ML score and configurable weighted priority score
# during production ranking (sum = 1.0). Both components live in [0.0, 1.0].
DEFAULT_ML_BLEND_WEIGHT: float = 0.40
DEFAULT_PRIORITY_BLEND_WEIGHT: float = 0.60


def validate_ranking_weights(weights: Dict[str, float]) -> Dict[str, float]:
    """
    Validates that a ranking weight mapping contains exact expected keys,
    all finite non-negative weights, and sums to 1.0 (100%).
    """
    if not isinstance(weights, dict):
        raise ValueError("Ranking weights must be provided as a dictionary.")

    expected_keys = set(RANKING_WEIGHT_KEYS)
    provided_keys = set(weights.keys())
    if provided_keys != expected_keys:
        missing = sorted(expected_keys - provided_keys)
        extra = sorted(provided_keys - expected_keys)
        raise ValueError(
            f"Invalid ranking weight keys. Missing={missing}, Unexpected={extra}"
        )

    cleaned: Dict[str, float] = {}
    for key in RANKING_WEIGHT_KEYS:
        val = weights[key]
        try:
            fval = float(val)
        except (TypeError, ValueError) as exc:
            raise ValueError(f"Weight '{key}' must be numeric, got {val!r}") from exc

        if not math.isfinite(fval):
            raise ValueError(f"Weight '{key}' must be finite, got {fval}")
        if fval < 0.0:
            raise ValueError(f"Weight '{key}' cannot be negative ({fval})")
        cleaned[key] = fval

    total = sum(cleaned.values())
    if not math.isclose(total, 1.0, abs_tol=1e-5):
        raise ValueError(
            f"Ranking weights must sum strictly to 1.0 (100%), got {total:.6f}"
        )

    return cleaned


def weights_from_percentages(percentages: Dict[str, float]) -> Dict[str, float]:
    """Converts 0-100 percentage weights into validated [0.0, 1.0] fractions."""
    if not isinstance(percentages, dict):
        raise ValueError("Percentages must be provided as a dictionary.")
    fractions = {k: float(v) / 100.0 for k, v in percentages.items()}
    return validate_ranking_weights(fractions)


def get_ranking_weights_percent(weights: Dict[str, float] | None = None) -> Dict[str, float]:
    """Returns validated weights formatted as 0-100 percentages for API/metadata."""
    valid = validate_ranking_weights(weights or DEFAULT_RANKING_WEIGHTS)
    return {k: round(v * 100.0, 2) for k, v in valid.items()}


# Validate defaults eagerly at import time so misconfiguration fails fast
validate_ranking_weights(DEFAULT_RANKING_WEIGHTS)
