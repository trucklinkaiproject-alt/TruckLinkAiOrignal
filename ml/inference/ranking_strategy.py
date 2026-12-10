"""
Final ranking of ELIGIBLE brokers (hard eligibility filters run before this).

One module is shared by the offline evaluation (training/model_selection_report.py)
and the live /recommend path (inference/recommender.py), so the strategy that was
validated is exactly the strategy that runs in production.

Strategies
----------
  ml_only                  A. predicted success probability alone
  ml_distance              B. probability + driver proximity
  ml_distance_performance  C. probability + proximity + completion rate,
                              genuine rating/reviews and (low) cancellation rate
  legacy_blend             previous production formula (0.4 ML + 0.6 weighted
                           priority score); kept only as a comparison baseline

Business rule: proximity is the highest-priority factor. For B and C this is
enforced, not assumed: the distance weight must be >= every other single weight
(validate_hybrid_weights). The ML probability is still used for every broker, in
the context of the specific shipment.

All inputs are the normalised [0, 1] component scores produced by
training.feature_engineering.compute_priority_component_scores, where higher is
always better (cancellation_score is already "1 - cancellation risk").
"""
from __future__ import annotations

import os
from typing import Dict, Mapping, Optional

import numpy as np
import pandas as pd

RANKING_STRATEGIES = ("ml_only", "ml_distance", "ml_distance_performance", "legacy_blend")

# Weight keys -> component score column (None = the model's probability).
HYBRID_COMPONENTS: Dict[str, Optional[str]] = {
    "distance": "distance_score",
    "ml_success_probability": None,
    "completion_rate": "completion_score",
    "rating_reviews": "rating_review_score",
    "cancellation_rate": "cancellation_score",
}

# Defaults chosen by the validation grid in training/model_selection_report.py
# (see ml/reports/model_selection_report.md). Override with env
# RANKING_WEIGHT_<KEY>=<float> or the admin config endpoint; they are renormalised.
DEFAULT_STRATEGY = "ml_distance_performance"
DEFAULT_HYBRID_WEIGHTS: Dict[str, float] = {
    "distance": 0.30,
    "ml_success_probability": 0.25,
    "completion_rate": 0.15,
    "rating_reviews": 0.05,
    "cancellation_rate": 0.25,
}


def rating_review_score(components: pd.DataFrame) -> np.ndarray:
    """Genuine rating, weighted by how much review evidence backs it."""
    rating = components.get("rating_score", pd.Series(0.0, index=components.index))
    reviews = components.get("review_score", pd.Series(0.0, index=components.index))
    return np.clip(0.7 * rating.to_numpy(float) + 0.3 * reviews.to_numpy(float), 0.0, 1.0)


def validate_hybrid_weights(weights: Mapping[str, float], strategy: str) -> Dict[str, float]:
    """Normalise weights for a strategy and enforce distance as the top priority."""
    if strategy == "ml_only":
        return {"ml_success_probability": 1.0}
    if strategy == "ml_distance":
        keys = ("distance", "ml_success_probability")
    elif strategy == "ml_distance_performance":
        keys = tuple(HYBRID_COMPONENTS)
    else:
        raise ValueError(f"Strategy '{strategy}' has no hybrid weights")
    w = {k: float(weights.get(k, 0.0)) for k in keys}
    if any(v < 0 for v in w.values()):
        raise ValueError("Ranking weights must be non-negative")
    total = sum(w.values())
    if total <= 0:
        raise ValueError("Ranking weights must not all be zero")
    w = {k: v / total for k, v in w.items()}
    if any(w["distance"] <= v + 1e-9 for k, v in w.items() if k != "distance"):
        raise ValueError("Distance must have strictly the highest ranking weight (business priority)")
    return w


def score_candidates(
    strategy: str,
    ml_prob: np.ndarray,
    components: pd.DataFrame,
    weights: Optional[Mapping[str, float]] = None,
    legacy_priority_score: Optional[np.ndarray] = None,
    legacy_ml_weight: float = 0.40,
) -> np.ndarray:
    """Return one final score per candidate row; higher ranks first."""
    ml_prob = np.clip(np.asarray(ml_prob, dtype=float), 0.0, 1.0)
    if strategy == "ml_only":
        return ml_prob
    if strategy == "legacy_blend":
        if legacy_priority_score is None:
            raise ValueError("legacy_blend needs legacy_priority_score")
        return np.clip(
            legacy_ml_weight * ml_prob + (1.0 - legacy_ml_weight) * np.asarray(legacy_priority_score, float),
            0.0,
            1.0,
        )
    w = validate_hybrid_weights(weights or DEFAULT_HYBRID_WEIGHTS, strategy)
    comp = components.copy()
    comp["rating_review_score"] = rating_review_score(comp)
    total = np.zeros(len(comp), dtype=float)
    for key, weight in w.items():
        col = HYBRID_COMPONENTS[key]
        values = ml_prob if col is None else comp[col].to_numpy(float)
        total += weight * np.clip(values, 0.0, 1.0)
    return np.clip(total, 0.0, 1.0)


def strategy_from_env() -> str:
    s = (os.getenv("RANKING_STRATEGY") or DEFAULT_STRATEGY).strip()
    return s if s in RANKING_STRATEGIES else DEFAULT_STRATEGY


def weights_from_env() -> Dict[str, float]:
    w = dict(DEFAULT_HYBRID_WEIGHTS)
    for key in w:
        raw = os.getenv(f"RANKING_WEIGHT_{key.upper()}")
        if raw:
            try:
                w[key] = float(raw)
            except ValueError:
                pass
    return w
