"""
ml/tests/test_v2_ranking_and_integrity.py

Comprehensive automated verification suite covering all TruckLink AI v2.0.0
ranking priorities, configurable weights, sensitivity tests, cold-start safety,
Firebase token auth in production mode, training/inference feature parity,
group leakage prevention, and API backward compatibility.
"""

import json
import os
from unittest.mock import MagicMock, patch
import numpy as np
import pandas as pd
import pytest
from fastapi.testclient import TestClient
from sklearn.model_selection import GroupShuffleSplit

from config.ranking_weights import (
    DEFAULT_RANKING_WEIGHTS,
    validate_ranking_weights,
    weights_from_percentages,
)
from inference.feature_builder import (
    build_candidate_row,
    find_driver_fleet_metrics,
    is_driver_active_and_available,
)
from inference.recommender import BrokerRecommender
from training.feature_engineering import (
    MODEL_FEATURE_NAMES,
    build_feature_matrix,
    compute_priority_component_scores,
)
import api.main as api_main
from api.main import app


@pytest.fixture(scope="module")
def recommender():
    return BrokerRecommender()


def _base_driver(
    driver_id="d1",
    vtype="Truck",
    lat=31.5300,
    lng=74.3600,
    avail="online",
    status="active",
    is_avail=True,
    v_avail=True,
):
    return {
        "id": driver_id,
        "vehicle_type": vtype,
        "status": status,
        "availability_status": avail,
        "is_available": is_avail,
        "vehicle_available": v_avail,
        "driver_latitude": lat,
        "driver_longitude": lng,
    }


def _healthy_broker(
    broker_id="b1",
    rating=4.5,
    total_reviews=12,
    total_req=40,
    acc_req=36,
    comp_req=34,
    canc_req=2,
    resp_mins=10.0,
    status="online",
    is_verified=True,
):
    return {
        "id": broker_id,
        "name": f"Broker {broker_id}",
        "status": status,
        "availability_status": "online" if status == "online" else "offline",
        "is_online": status == "online",
        "rating": rating,
        "total_reviews": total_reviews,
        "verified_reviews_count": total_reviews,
        "total_requests": total_req,
        "accepted_requests": acc_req,
        "completed_requests": comp_req,
        "cancelled_requests": canc_req,
        "acceptance_rate": round((acc_req / total_req) * 100.0, 1) if total_req else 0.0,
        "completion_rate": round((comp_req / acc_req) * 100.0, 1) if acc_req else 0.0,
        "cancellation_rate": round((canc_req / total_req) * 100.0, 1) if total_req else 0.0,
        "avg_response_time_minutes": resp_mins,
        "broker_tenure_days": 240,
        "isVerified": is_verified,
    }


# ── 1. Configurable Weight Validation & Sensitivity ──────────────────────────

def test_ranking_weights_default_sum_100_percent():
    validated = validate_ranking_weights(DEFAULT_RANKING_WEIGHTS)
    assert pytest.approx(sum(validated.values()), abs=1e-6) == 1.0
    assert validated["matching_driver_availability"] == 0.25
    assert validated["distance"] == 0.20


def test_ranking_weights_validation_rejects_invalid_inputs():
    bad_neg = dict(DEFAULT_RANKING_WEIGHTS)
    bad_neg["distance"] = -0.10
    bad_neg["matching_driver_availability"] = 0.55
    with pytest.raises(ValueError, match="negative"):
        validate_ranking_weights(bad_neg)

    bad_sum = dict(DEFAULT_RANKING_WEIGHTS)
    bad_sum["distance"] = 0.90
    with pytest.raises(ValueError, match="sum strictly"):
        validate_ranking_weights(bad_sum)

    bad_key = dict(DEFAULT_RANKING_WEIGHTS)
    bad_key["unknown_factor"] = 0.0
    with pytest.raises(ValueError, match="Invalid ranking weight keys"):
        validate_ranking_weights(bad_key)


def test_ranking_weight_sensitivity_flips_priority(recommender):
    # Broker A: Close driver (2 km), 2 available drivers, modest rating (3.4)
    # Broker B: Farther driver (55 km), 1 available driver, top rating (5.0) & 25 reviews
    brokers = [
        _healthy_broker("b_close", rating=3.4, total_reviews=5, comp_req=28, acc_req=36),
        _healthy_broker("b_top_rating", rating=5.0, total_reviews=25, comp_req=35, acc_req=36),
    ]
    drivers_map = {
        "b_close": [
            _base_driver("d1", lat=31.535, lng=74.365),
            _base_driver("d2", lat=31.545, lng=74.375),
        ],
        "b_top_rating": [
            _base_driver("d3", lat=31.950, lng=74.750),  # ~60 km away
        ],
    }

    rec_dist_heavy = BrokerRecommender(
        ranking_weights=weights_from_percentages({
            "matching_driver_availability": 40,
            "distance": 45,
            "broker_rating": 5,
            "completion_rate": 5,
            "customer_reviews": 2,
            "cancellation_rate": 1,
            "acceptance_rate": 1,
            "response_time": 0.5,
            "experience_and_other": 0.5,
        }),
        ml_blend_weight=0.10,
    )
    res_close_first = rec_dist_heavy.recommend_brokers(
        31.5204, 74.3587, "Truck", brokers, drivers_map
    )
    assert res_close_first[0]["broker_id"] == "b_close"

    # Flip emphasis heavily to rating + customer reviews
    rec_rating_heavy = BrokerRecommender(
        ranking_weights=weights_from_percentages({
            "matching_driver_availability": 2,
            "distance": 2,
            "broker_rating": 50,
            "completion_rate": 6,
            "customer_reviews": 36,
            "cancellation_rate": 1,
            "acceptance_rate": 1,
            "response_time": 1,
            "experience_and_other": 1,
        }),
        ml_blend_weight=0.10,
    )
    res_rating_first = rec_rating_heavy.recommend_brokers(
        31.5204, 74.3587, "Truck", brokers, drivers_map
    )
    assert res_rating_first[0]["broker_id"] == "b_top_rating"


# ── 2. Eligibility & Real-World Priority Rules ───────────────────────────────

def test_offline_broker_with_5_star_rating_excluded(recommender):
    brokers = [
        _healthy_broker("b_offline", rating=5.0, total_reviews=50, status="offline"),
        _healthy_broker("b_online", rating=4.1, total_reviews=5, status="online"),
    ]
    drivers_map = {
        "b_offline": [_base_driver("d1")],
        "b_online": [_base_driver("d2")],
    }
    res = recommender.recommend_brokers(31.5204, 74.3587, "Truck", brokers, drivers_map)
    ids = [r["broker_id"] for r in res]
    assert "b_offline" not in ids
    assert ids == ["b_online"]


def test_driver_availability_variants_excluded():
    assert is_driver_active_and_available(_base_driver(avail="online")) is True
    assert is_driver_active_and_available(_base_driver(avail="offline")) is False
    assert is_driver_active_and_available(_base_driver(avail="on_ride")) is False
    assert is_driver_active_and_available(_base_driver(status="blocked")) is False
    assert is_driver_active_and_available(_base_driver(is_avail=False)) is False
    assert is_driver_active_and_available(_base_driver(v_avail=False)) is False
    assert is_driver_active_and_available({**_base_driver(), "manual_offline": True}) is False
    assert is_driver_active_and_available({**_base_driver(), "has_active_ride": True}) is False
    assert is_driver_active_and_available({**_base_driver(), "current_order_id": "ord_99"}) is False


def test_multiple_matching_drivers_increase_rank(recommender):
    brokers = [
        _healthy_broker("b_single"),
        _healthy_broker("b_fleet"),
    ]
    drivers_map = {
        "b_single": [_base_driver("d1", lat=31.530, lng=74.365)],
        "b_fleet": [
            _base_driver("d2", lat=31.530, lng=74.365),
            _base_driver("d3", lat=31.531, lng=74.366),
            _base_driver("d4", lat=31.532, lng=74.367),
        ],
    }
    res = recommender.recommend_brokers(31.5204, 74.3587, "Truck", brokers, drivers_map)
    assert res[0]["broker_id"] == "b_fleet"
    assert res[0]["active_drivers_count"] == 3
    assert res[0]["recommendation_score"] > res[1]["recommendation_score"]


def test_completion_rating_reviews_and_cancellation_individual_rankings(recommender):
    # Verify ceteris paribus monotonicity for Rating, Completion, Reviews, Cancellation
    same_driver = {"b_high": [_base_driver("d1")], "b_low": [_base_driver("d2")]}

    # 1. Rating ranking
    res_rating = recommender.recommend_brokers(
        31.5204, 74.3587, "Truck",
        [_healthy_broker("b_low", rating=2.8), _healthy_broker("b_high", rating=4.9)],
        same_driver,
    )
    assert res_rating[0]["broker_id"] == "b_high"

    # 2. Completion rate ranking
    res_comp = recommender.recommend_brokers(
        31.5204, 74.3587, "Truck",
        [_healthy_broker("b_low", comp_req=14, acc_req=36), _healthy_broker("b_high", comp_req=35, acc_req=36)],
        same_driver,
    )
    assert res_comp[0]["broker_id"] == "b_high"

    # 3. Genuine customer reviews count & rating
    res_rev = recommender.recommend_brokers(
        31.5204, 74.3587, "Truck",
        [_healthy_broker("b_low", rating=0.0, total_reviews=0), _healthy_broker("b_high", rating=4.8, total_reviews=20)],
        same_driver,
    )
    assert res_rev[0]["broker_id"] == "b_high"

    # 4. Low cancellation rate ranking
    res_canc = recommender.recommend_brokers(
        31.5204, 74.3587, "Truck",
        [_healthy_broker("b_low", canc_req=18), _healthy_broker("b_high", canc_req=1)],
        same_driver,
    )
    assert res_canc[0]["broker_id"] == "b_high"


def test_cold_start_and_missing_stats_not_inflated(recommender):
    # A new broker with 0 reviews / 0 orders / no response time must score lower
    # than an established reliable broker at identical distance & fleet count,
    # and unknown rating must never become 4.0 or 5.0!
    brokers = [
        {
            "id": "b_cold",
            "name": "Brand New Broker",
            "status": "online",
            "rating": 0.0,
            "total_reviews": 0,
            "total_requests": 0,
            "accepted_requests": 0,
            "completed_requests": 0,
            "cancelled_requests": 0,
        },
        _healthy_broker("b_proven", rating=4.7, total_reviews=18, comp_req=35, acc_req=36, canc_req=1),
    ]
    drivers_map = {
        "b_cold": [_base_driver("d1", lat=31.530, lng=74.365)],
        "b_proven": [_base_driver("d2", lat=31.530, lng=74.365)],
    }
    res = recommender.recommend_brokers(31.5204, 74.3587, "Truck", brokers, drivers_map)
    assert res[0]["broker_id"] == "b_proven"
    cold_item = res[1]
    assert cold_item["broker_id"] == "b_cold"
    assert cold_item["broker_rating"] == 0.0
    assert cold_item["total_reviews"] == 0
    assert cold_item["score_breakdown"]["factors"]["customer_reviews"]["normalized_score"] == 0.0
    assert any("No verified customer reviews" in line for line in cold_item["ranking_explanation"])


def test_gps_invalid_and_999_never_treated_as_valid():
    drivers = [
        _base_driver("d_zero", lat=0.0, lng=0.0),
        _base_driver("d_missing", lat=None, lng=None),
        _base_driver("d_nan", lat="invalid", lng="bad"),
    ]
    near, avg, cnt = find_driver_fleet_metrics(31.5204, 74.3587, drivers, "Truck")
    assert near is None
    assert avg is None
    assert cnt == 0


# ── 3. Training/Inference Feature Parity, Leakage & API Security ────────────

def test_feature_schema_parity_and_no_leakage(recommender):
    ml_dir = os.path.dirname(os.path.dirname(__file__))
    with open(os.path.join(ml_dir, "models", "feature_schema.json"), "r", encoding="utf-8") as f:
        schema = json.load(f)
    with open(os.path.join(ml_dir, "models", "model_metadata.json"), "r", encoding="utf-8") as f:
        meta = json.load(f)

    assert schema["version"] == "2.0.0"
    assert meta["version"] == "2.0.0"
    assert schema["feature_count"] == len(MODEL_FEATURE_NAMES) == recommender.model.n_features_in_
    assert schema["model_features"] == MODEL_FEATURE_NAMES
    assert "is_successful" not in MODEL_FEATURE_NAMES
    assert "relevance_grade" not in MODEL_FEATURE_NAMES

    cand = build_candidate_row(
        broker=_healthy_broker("b_check"),
        nearest_driver_dist_km=12.4,
        avg_driver_dist_km=16.0,
        active_drivers_count=2,
        required_vehicle_type="PickUp Truck",
        cargo_type="Glass",
        shipment_weight_kg=1200.0,
        estimated_trip_distance_km=280.0,
    )
    X = build_feature_matrix(pd.DataFrame([cand]))
    assert list(X.columns) == MODEL_FEATURE_NAMES
    prob = float(recommender.model.predict_proba(X)[0, 1])
    assert 0.0 <= prob <= 1.0


def test_dataset_group_split_zero_leakage():
    ml_dir = os.path.dirname(os.path.dirname(__file__))
    df = pd.read_csv(os.path.join(ml_dir, "data", "history.csv"))
    assert df["request_id"].nunique() >= 10000

    gss = GroupShuffleSplit(n_splits=1, test_size=0.20, random_state=42)
    dev_idx, test_idx = next(gss.split(df, groups=df["request_id"]))
    dev_reqs = set(df.iloc[dev_idx]["request_id"].unique())
    test_reqs = set(df.iloc[test_idx]["request_id"].unique())
    assert len(dev_reqs & test_reqs) == 0


def test_production_auth_rejects_missing_or_invalid_token(monkeypatch):
    monkeypatch.setenv("ENVIRONMENT", "production")
    client = TestClient(app)
    resp = client.post(
        "/recommend",
        json={
            "user_uid": "u1",
            "pickup_lat": 31.5204,
            "pickup_lng": 74.3587,
            "required_vehicle_type": "Truck",
        },
    )
    assert resp.status_code == 401


def test_api_response_includes_explainability_and_v2_metadata():
    fake_repo = MagicMock()
    fake_repo.is_connected = True
    fake_repo.fetch_active_brokers.return_value = [
        _healthy_broker("b1", rating=4.9, total_reviews=14, comp_req=35, acc_req=36)
    ]
    fake_repo.fetch_broker_drivers.return_value = [
        _base_driver("d1", vtype="Shahzore", lat=31.530, lng=74.365),
        _base_driver("d2", vtype="Shahzore", lat=31.545, lng=74.380),
    ]

    orig_repo = api_main.repository
    api_main.repository = fake_repo
    try:
        client = TestClient(app)
        h_resp = client.get("/health")
        assert h_resp.status_code == 200
        assert h_resp.json()["model_version"] == "2.0.0"

        resp = client.post(
            "/recommend",
            json={
                "user_uid": "test_user_1",
                "pickup_lat": 31.5204,
                "pickup_lng": 74.3587,
                "drop_lat": 33.6844,
                "drop_lng": 73.0479,
                "required_vehicle_type": "Shahzore",
                "cargo_type": "Furniture",
                "weight": 800,
                "quantity": 5,
            },
        )
    finally:
        api_main.repository = orig_repo

    assert resp.status_code == 200
    body = resp.json()
    assert body["ai_executed"] is True
    assert body["model_version"] == "2.0.0"
    assert len(body["recommendations"]) == 1
    item = body["recommendations"][0]
    assert item["distance_metric"] == "straight_line_haversine_km"
    assert len(item["ranking_explanation"]) >= 3
    assert "factors" in item["score_breakdown"]
    assert len(item["score_breakdown"]["factors"]) == 9
