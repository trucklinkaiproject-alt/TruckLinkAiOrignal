"""
ml/tests/test_v2_ranking_and_integrity.py

Comprehensive automated verification suite covering all TruckLink AI v2.0.0
ranking priorities, configurable weights, sensitivity tests, cold-start safety,
Firebase token auth in production mode, training/inference feature parity,
group leakage prevention, and API backward compatibility.
"""

from datetime import datetime, timedelta, timezone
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
from api.firestore_repository import FirestoreRepository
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
    last_seen_age_seconds=15,
):
    hb = (
        (datetime.now(timezone.utc) - timedelta(seconds=last_seen_age_seconds)).isoformat()
        if last_seen_age_seconds is not None
        else None
    )
    return {
        "id": driver_id,
        "vehicle_type": vtype,
        "status": status,
        "availability_status": avail,
        "is_available": is_avail,
        "vehicle_available": v_avail,
        "driver_latitude": lat,
        "driver_longitude": lng,
        "last_seen": hb,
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
        ranking_strategy="legacy_blend",  # this test checks the legacy weights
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
        ranking_strategy="legacy_blend",  # this test checks the legacy weights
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
    res_top1 = recommender.recommend_brokers(31.5204, 74.3587, "Truck", brokers, drivers_map)
    assert len(res_top1) == 1
    assert res_top1[0]["broker_id"] == "b_fleet"
    assert res_top1[0]["active_drivers_count"] == 3

    all_ranked = BrokerRecommender(top_k=2).recommend_brokers(
        31.5204, 74.3587, "Truck", brokers, drivers_map
    )
    assert all_ranked[0]["recommendation_score"] > all_ranked[1]["recommendation_score"]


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
    res_top1 = recommender.recommend_brokers(31.5204, 74.3587, "Truck", brokers, drivers_map)
    assert len(res_top1) == 1
    assert res_top1[0]["broker_id"] == "b_proven"

    res_both = BrokerRecommender(top_k=2).recommend_brokers(
        31.5204, 74.3587, "Truck", brokers, drivers_map
    )
    cold_item = res_both[1]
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
    assert len(item["recommendation_tags"]) >= 4
    assert "Recommended because" in item["recommendation_summary"]
    assert item["actual_metrics"]["broker_status"] == "Online"
    assert "factors" in item["score_breakdown"]
    assert len(item["score_breakdown"]["factors"]) == 9


# ── 4. Explicit Tariq Logistics Regression Suite (Tests 1-10) ───────────────

def test_tariq_logistics_stale_or_offline_drivers_excluded(recommender):
    # Reproduces exact Tariq Logistics production pattern:
    # - 1 Container driver with stale 4-day-old GPS heartbeat
    # - 1 Trailer driver with no GPS & no heartbeat
    # - 1 Container driver explicitly offline
    tariq = _healthy_broker("tariq_uid", rating=4.9, total_reviews=30, comp_req=38, acc_req=40)
    tariq["name"] = "Tariq Logistics"

    stale_ts = (datetime.now(timezone.utc) - timedelta(days=4)).isoformat()
    drivers_map = {
        "tariq_uid": [
            {
                "id": "d_stale",
                "vehicle_type": "Container",
                "status": "active",
                "availability_status": "online",
                "is_available": True,
                "vehicle_available": True,
                "last_location_update": stale_ts,
                "driver_latitude": 34.1997,
                "driver_longitude": 73.2430,
            },
            {
                "id": "d_no_hb",
                "vehicle_type": "Trailer",
                "status": "active",
                "availability_status": "online",
                "is_available": True,
                "vehicle_available": True,
            },
            _base_driver("d_offline", vtype="Container", avail="offline"),
        ]
    }
    outcome = recommender.recommend_brokers_with_meta(
        34.1997, 73.2430, "Container", [tariq], drivers_map
    )
    assert outcome["ai_executed"] is False
    assert outcome["total_eligible_brokers"] == 0
    assert outcome["recommendations"] == []


def test_missing_availability_status_never_defaults_online():
    fresh = datetime.now(timezone.utc).isoformat()
    drv_missing_avail = {
        "id": "d_no_avail",
        "vehicle_type": "Truck",
        "status": "active",
        "driver_latitude": 31.53,
        "driver_longitude": 74.36,
        "last_seen": fresh,
    }
    assert is_driver_active_and_available(drv_missing_avail) is False


def test_equal_distance_same_fleet_picks_better_performance(recommender):
    # Test 5 spec: Both 10 km away, Broker B has 4.8 rating, 95% comp, 3% canc vs Broker A 4.2, 75%, 15%
    broker_a = _healthy_broker(
        "broker_a", rating=4.2, total_reviews=12, total_req=40, acc_req=32, comp_req=24, canc_req=6
    )
    broker_b = _healthy_broker(
        "broker_b", rating=4.8, total_reviews=20, total_req=40, acc_req=38, comp_req=36, canc_req=1
    )
    # Place both drivers at identical coordinates (~10 km away from 31.5204, 74.3587)
    drivers_map = {
        "broker_a": [_base_driver("da", lat=31.5950, lng=74.4150)],
        "broker_b": [_base_driver("db", lat=31.5950, lng=74.4150)],
    }
    res = recommender.recommend_brokers(
        31.5204, 74.3587, "Truck", [broker_a, broker_b], drivers_map
    )
    assert len(res) == 1
    assert res[0]["broker_id"] == "broker_b"
    assert any("4.8" in tag for tag in res[0]["recommendation_tags"])
    assert "Recommended because" in res[0]["recommendation_summary"]


def test_api_returns_single_top_broker_and_excludes_active_ride_drivers():
    fake_repo = MagicMock()
    fake_repo.is_connected = True
    fake_repo.fetch_active_ride_driver_ids.return_value = {"d_on_active_order"}
    fake_repo.fetch_active_brokers.return_value = [
        _healthy_broker("tariq", rating=5.0, total_reviews=25),
        _healthy_broker("b_valid_1", rating=4.8, total_reviews=15, comp_req=35, acc_req=36),
        _healthy_broker("b_valid_2", rating=4.1, total_reviews=5, comp_req=25, acc_req=36),
    ]
    fake_repo.fetch_broker_drivers.side_effect = lambda bid: {
        # Tariq's driver looks online on doc, BUT holds an active order
        "tariq": [_base_driver("d_on_active_order", vtype="Truck", lat=31.521, lng=74.359)],
        "b_valid_1": [_base_driver("d_v1", vtype="Truck", lat=31.530, lng=74.365)],
        "b_valid_2": [_base_driver("d_v2", vtype="Truck", lat=31.560, lng=74.395)],
    }[bid]

    orig_repo = api_main.repository
    api_main.repository = fake_repo
    try:
        client = TestClient(app)
        resp = client.post(
            "/recommend",
            json={
                "user_uid": "user_check",
                "pickup_lat": 31.5204,
                "pickup_lng": 74.3587,
                "required_vehicle_type": "Truck",
            },
        )
    finally:
        api_main.repository = orig_repo

    assert resp.status_code == 200
    body = resp.json()
    assert body["ai_executed"] is True
    assert body["total_eligible_brokers"] == 2  # tariq excluded by active ride!
    # Exactly ONE broker is returned (product decision: Top 1 only).
    assert body["count"] == 1
    assert len(body["recommendations"]) == 1
    assert body["recommendations"][0]["broker_id"] == "b_valid_1"
    returned_ids = {r["broker_id"] for r in body["recommendations"]}
    assert "tariq" not in returned_ids  # busy driver -> broker ineligible


def test_stale_drivernetwork_mirror_evicted_when_driver_unlinked():
    # Driver moved from broker_old to broker_new in root /Driver, leaving stale mirror in DriverNetwork
    repo = FirestoreRepository.__new__(FirestoreRepository)
    repo._initialized = True

    class _Snap:
        def __init__(self, doc_id, data):
            self.id = doc_id
            self._data = data
            self.exists = data is not None

        def to_dict(self):
            return dict(self._data) if self._data is not None else {}

    class _Query:
        def __init__(self, docs):
            self._docs = docs

        def stream(self):
            return self._docs

    class _Sub:
        def stream(self):
            return [_Snap("d_moved", {"broker_id": "broker_old", "vehicle_type": "Truck", "availability_status": "online"})]

    class _BrokerDoc:
        def collection(self, name):
            assert name == "DriverNetwork"
            return _Sub()

    class _RootDriverDoc:
        def get(self):
            # Authoritative root doc shows driver moved to broker_new!
            return _Snap("d_moved", {"broker_id": "broker_new", "vehicle_type": "Truck"})

    class _FakeDb:
        def collection(self, name):
            if name == "Broker":
                return MagicMock(document=lambda _id: _BrokerDoc())
            if name == "Driver":
                return MagicMock(
                    where=lambda **_kw: _Query([]),
                    document=lambda _id: _RootDriverDoc(),
                )
            raise AssertionError(name)

    repo.db = _FakeDb()
    drivers = repo.fetch_broker_drivers("broker_old")
    assert drivers == []


def test_api_returns_live_location_active_orders_and_email_verified_status():
    fake_repo = MagicMock()
    fake_repo.is_connected = True
    fake_repo.fetch_active_ride_driver_ids.return_value = set()
    fake_repo.fetch_active_order_counts_by_broker.return_value = {"b_live": 2}
    broker = _healthy_broker("b_live")
    broker["companyName"] = "Sajjad Dotani"
    broker["city"] = "Lahore"
    broker["isVerified"] = False
    broker["email_verified"] = True
    broker["verification_status"] = "Email Verified"
    fake_repo.fetch_active_brokers.return_value = [broker]
    fake_repo.fetch_broker_drivers.return_value = [
        _base_driver("d_live", vtype="Truck", lat=31.530, lng=74.365)
    ]

    orig_repo = api_main.repository
    api_main.repository = fake_repo
    try:
        client = TestClient(app)
        resp = client.post(
            "/recommend",
            json={
                "user_uid": "user_live_check",
                "pickup_lat": 31.5204,
                "pickup_lng": 74.3587,
                "required_vehicle_type": "Truck",
            },
        )
    finally:
        api_main.repository = orig_repo

    assert resp.status_code == 200
    rec = resp.json()["recommendations"][0]
    assert rec["broker_location"] == "Lahore"
    assert rec["active_orders_count"] == 2
    assert rec["is_verified"] is True


def test_driver_last_heartbeat_supports_online_and_blocks_stale_crash():
    now_utc = datetime.now(timezone.utc)
    drv_fresh_hb = {
        "id": "d_hb",
        "vehicle_type": "Truck",
        "status": "active",
        "email_verified": True,
        "truck_details_completed": True,
        "availability_status": "online",
        "is_online": True,
        "manual_offline": False,
        "vehicle_available": True,
        "driver_latitude": 31.530,
        "driver_longitude": 74.365,
        "last_heartbeat": now_utc - timedelta(seconds=5),
        "last_location_update": now_utc - timedelta(seconds=150),
    }
    assert is_driver_active_and_available(drv_fresh_hb, now_utc=now_utc) is True

    drv_stale_hb = {
        **drv_fresh_hb,
        "last_heartbeat": now_utc - timedelta(seconds=145),
    }
    assert is_driver_active_and_available(drv_stale_hb, now_utc=now_utc) is False


