"""Business rules of the final ranking (strategy C) and the Top-1 contract."""
import numpy as np
import pandas as pd
import pytest

from inference.ranking_strategy import (
    DEFAULT_HYBRID_WEIGHTS,
    score_candidates,
    validate_hybrid_weights,
)
from inference.recommender import BrokerRecommender


def _components(**cols):
    base = {"distance_score": [0.5, 0.5], "completion_score": [0.5, 0.5], "rating_score": [0.5, 0.5],
            "review_score": [0.5, 0.5], "cancellation_score": [0.5, 0.5]}
    base.update(cols)
    return pd.DataFrame(base)


def test_shipped_weights_keep_distance_strictly_highest():
    w = validate_hybrid_weights(DEFAULT_HYBRID_WEIGHTS, "ml_distance_performance")
    assert abs(sum(w.values()) - 1.0) < 1e-9
    assert all(w["distance"] > v for k, v in w.items() if k != "distance")


def test_weights_that_demote_distance_are_rejected():
    with pytest.raises(ValueError):
        validate_hybrid_weights({"distance": 0.2, "ml_success_probability": 0.5, "completion_rate": 0.1,
                                 "rating_reviews": 0.1, "cancellation_rate": 0.1}, "ml_distance_performance")
    with pytest.raises(ValueError):  # a tie is not "highest"
        validate_hybrid_weights({"distance": 0.5, "ml_success_probability": 0.5}, "ml_distance")


def test_closer_driver_wins_when_everything_else_is_equal():
    s = score_candidates("ml_distance_performance", np.array([0.6, 0.6]),
                         _components(distance_score=[0.9, 0.4]))
    assert s[0] > s[1]


def test_higher_success_probability_wins_when_everything_else_is_equal():
    s = score_candidates("ml_distance_performance", np.array([0.9, 0.3]), _components())
    assert s[0] > s[1]


@pytest.mark.parametrize("col", ["completion_score", "rating_score", "review_score", "cancellation_score"])
def test_each_broker_performance_signal_is_represented(col):
    # cancellation_score is "1 - cancellation risk", so higher = lower cancellation rate
    s = score_candidates("ml_distance_performance", np.array([0.5, 0.5]), _components(**{col: [0.9, 0.1]}))
    assert s[0] > s[1]


def test_scores_are_valid_and_bounded():
    s = score_candidates("ml_distance_performance", np.array([1.5, -0.2]), _components())
    assert np.all((s >= 0) & (s <= 1))


def test_ml_only_and_legacy_strategies_still_available_for_comparison():
    p = np.array([0.2, 0.8])
    assert list(score_candidates("ml_only", p, _components())) == [0.2, 0.8]
    legacy = score_candidates("legacy_blend", p, _components(), legacy_priority_score=np.array([1.0, 0.0]))
    assert legacy[0] > legacy[1]


def _broker(bid, rating=4.5):
    return {"id": bid, "status": "active", "is_online": True, "availability_status": "online",
            "is_verified": True, "rating": rating, "total_reviews": 10, "total_requests": 20,
            "accepted_requests": 18, "completed_requests": 16, "cancelled_requests": 1}


def _driver(did, lat, lng, vehicle="Truck", **over):
    from datetime import datetime, timezone
    d = {"id": did, "driver_id": did, "vehicle_type": vehicle, "is_online": True, "is_available": True,
         "availability_status": "online", "status": "active", "tracking_enabled": True,
         "driver_latitude": lat, "driver_longitude": lng,
         "last_heartbeat": datetime.now(timezone.utc), "last_location_update": datetime.now(timezone.utc)}
    d.update(over)
    return d


def test_recommender_returns_exactly_one_broker_and_skips_ineligible():
    rec = BrokerRecommender(top_k=1)
    brokers = [_broker("near"), _broker("far"), _broker("wrong_vehicle"), _broker("offline_driver")]
    drivers = {
        "near": [_driver("d1", 31.53, 74.36)],
        "far": [_driver("d2", 31.95, 74.75)],
        "wrong_vehicle": [_driver("d3", 31.521, 74.359, vehicle="Van")],
        "offline_driver": [_driver("d4", 31.521, 74.359, is_online=False, availability_status="offline")],
    }
    res = rec.recommend_brokers_with_meta(31.5204, 74.3587, "Truck", brokers, drivers)
    assert res["total_eligible_brokers"] == 2
    assert len(res["recommendations"]) == 1
    assert res["recommendations"][0]["broker_id"] == "near"
    assert res["ranking_strategy"] == "ml_distance_performance"


def test_no_eligible_broker_returns_safe_empty_response():
    rec = BrokerRecommender(top_k=1)
    res = rec.recommend_brokers_with_meta(
        31.52, 74.35, "Truck", [_broker("b")], {"b": [_driver("d", 31.52, 74.35, vehicle="Van")]})
    assert res == {"recommendations": [], "total_eligible_brokers": 0, "ai_executed": False}
