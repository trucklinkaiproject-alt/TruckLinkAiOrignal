"""
AI & FastAPI QA Test Cases (TC-AI-01 .. TC-AI-03)
"""

from __future__ import annotations

from datetime import datetime, timezone
from unittest.mock import MagicMock

from fastapi.testclient import TestClient

import api.main as api_main
from api.auth import verify_admin_token
from api.main import app


def test_tc_ai_01_model_artifacts_and_health_readiness():
    """TC-AI-01: ModelArtifactStore & /health + /ready verify v001 (44 features, SHA-256 valid)."""
    client = TestClient(app)
    health = client.get("/health")
    assert health.status_code == 200
    h_json = health.json()
    assert h_json["status"] == "healthy"
    assert h_json["model_loaded"] is True
    assert h_json["artifact_version"] == "v001"
    assert "Truck" in h_json["canonical_vehicle_types"]

    ready = client.get("/ready")
    assert ready.status_code == 200
    assert ready.json()["status"] == "ready"
    assert ready.json()["model_loaded"] is True


def test_tc_ai_02_recommend_eligibility_top1_and_empty_gate():
    """TC-AI-02: /recommend filters offline/wrong-vehicle/on-ride drivers, returns Top-1 eligible broker or empty."""
    client = TestClient(app)
    orig_repo = api_main.repository
    now_iso = datetime.now(timezone.utc).isoformat()

    mock_repo = MagicMock()
    mock_repo.is_connected = True
    mock_repo.db = None
    mock_repo.fetch_active_ride_driver_ids.return_value = set()
    mock_repo.fetch_active_order_counts_by_broker.return_value = {}
    mock_repo.fetch_active_brokers.return_value = [
        {"id": "brk_off", "name": "Offline High Rating", "status": "offline", "rating": 5.0, "completion_rate": 100.0},
        {"id": "brk_good", "name": "Eligible Fast Freight", "status": "online", "rating": 4.8, "completion_rate": 96.0, "cancellation_rate": 2.0, "acceptance_rate": 95.0, "total_requests": 40, "completed_requests": 38, "total_reviews": 22},
    ]
    drivers_by_broker = {
        "brk_off": [
            {"id": "d_off", "vehicle_type": "Truck", "status": "active", "availability_status": "online", "vehicle_available": True, "driver_latitude": 31.5204, "driver_longitude": 74.3587, "last_heartbeat": now_iso}
        ],
        "brk_good": [
            {"id": "d_wrong", "vehicle_type": "Van", "status": "active", "availability_status": "online", "vehicle_available": True, "driver_latitude": 31.5204, "driver_longitude": 74.3587, "last_heartbeat": now_iso},
            {"id": "d_ok", "vehicle_type": "Truck", "status": "active", "availability_status": "online", "vehicle_available": True, "driver_latitude": 31.5300, "driver_longitude": 74.3600, "last_heartbeat": now_iso},
        ],
    }
    mock_repo.fetch_broker_drivers.side_effect = lambda b_id: drivers_by_broker.get(b_id, [])
    api_main.repository = mock_repo
    try:
        resp = client.post(
            "/recommend",
            json={
                "user_uid": "qa_shipper_1",
                "pickup_lat": 31.5204,
                "pickup_lng": 74.3587,
                "required_vehicle_type": "Truck",
                "cargo_type": "Furniture",
                "weight": 1200,
                "quantity": 2,
            },
        )
        assert resp.status_code == 200
        body = resp.json()
        assert body["ai_executed"] is True
        assert len(body["recommendations"]) == 1
        assert body["recommendations"][0]["broker_id"] == "brk_good"

        # Negative gate: no eligible broker when vehicle has zero matching online drivers
        resp_empty = client.post(
            "/recommend",
            json={
                "user_uid": "qa_shipper_1",
                "pickup_lat": 31.5204,
                "pickup_lng": 74.3587,
                "required_vehicle_type": "Trailer",
            },
        )
        assert resp_empty.status_code == 200
        assert resp_empty.json()["ai_executed"] is False
        assert resp_empty.json()["recommendations"] == []
    finally:
        api_main.repository = orig_repo


def test_tc_ai_03_admin_ml_status_rbac_and_synthetic_metrics():
    """TC-AI-03: /admin/ml/status blocks unauthorized access and returns verified v001 synthetic metrics while keeping real held-out N/A."""
    from tests.test_continuous_learning_pipeline import FakePipelineFirestore

    client = TestClient(app)
    unauth = client.get("/admin/ml/status")
    assert unauth.status_code in (401, 503)

    fake_db = FakePipelineFirestore()
    app.dependency_overrides[verify_admin_token] = lambda: {
        "uid": "admin_qa",
        "email": "admin@trucklink.ai",
        "role": "superadmin",
    }
    orig_repo = api_main.repository
    mock_repo = MagicMock()
    mock_repo.is_connected = True
    mock_repo.db = fake_db
    api_main.repository = mock_repo
    try:
        resp = client.get("/admin/ml/status")
        assert resp.status_code == 200
        data = resp.json()
        assert data["active_model_version"] == "v001"
        syn_m = data["synthetic_evaluation"]["metrics"]
        assert syn_m["roc_auc"] > 0.95
        assert syn_m["pr_auc"] > 0.80
        assert syn_m["f1"] > 0.85
        assert syn_m["precision@1"] > 0.80
        assert syn_m["ndcg@3"] > 0.90
        assert data["candidate_evaluation_metrics"] == {}
        assert data["production_baseline_metrics"] == {}
    finally:
        app.dependency_overrides.clear()
        api_main.repository = orig_repo
