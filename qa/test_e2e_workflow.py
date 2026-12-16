"""
End-to-End Integration QA Tests (TC-E2E-01 .. TC-E2E-04)

Exercises the real FastAPI app (`api.main.app`), real v001 `BrokerRecommender`,
real Firestore Emulator (`FIRESTORE_EMULATOR_HOST`) enforcing `firestore.rules`,
real `collect_and_sync_genuine_outcomes`, and Admin status priority verification.
"""

from __future__ import annotations

import os
import sys
from datetime import datetime, timezone
from pathlib import Path
from unittest.mock import MagicMock

import pytest
from fastapi.testclient import TestClient
from google.cloud import firestore

ML_ROOT = str(Path(__file__).resolve().parents[1] / "ml")
if ML_ROOT not in sys.path:
    sys.path.insert(0, ML_ROOT)

import api.main as api_main
from api.auth import verify_admin_token, verify_firebase_token
from api.firestore_repository import FirestoreRepository
from api.main import app
from training.real_data_collector import collect_and_sync_genuine_outcomes
from qa.test_firebase_emulator import (
    _clear_emulator,
    _fs_fields,
    _fs_request,
    _make_auth_jwt,
)


@pytest.fixture()
def emulator_repo():
    _clear_emulator()
    client = firestore.Client(project=os.getenv("FIREBASE_PROJECT_ID", "trucklink-ai-orignal"))
    repo = FirestoreRepository.__new__(FirestoreRepository)
    repo.db = client
    repo._initialized = True
    orig_repo = api_main.repository
    api_main.repository = repo
    try:
        yield client, repo
    finally:
        api_main.repository = orig_repo
        _clear_emulator()


def test_tc_e2e_01_full_shipment_to_delivery_review_ml_and_admin_sync(emulator_repo):
    """TC-E2E-01: User request -> AI recommend -> Broker assign Driver -> On Ride -> Complete -> Review -> ML outcome."""
    db, _ = emulator_repo
    now_iso = datetime.now(timezone.utc).isoformat()
    shipper_uid = "e2e_shipper_1"
    broker_id = "e2e_broker_1"
    driver_id = "e2e_driver_1"
    order_id = "ord_e2e_happy_1"

    # Seed Shipper, Broker, and online Truck Driver in Firestore Emulator
    db.collection("User").document(shipper_uid).set({"uid": shipper_uid, "role": "user", "status": "active"})
    db.collection("Broker").document(broker_id).set({
        "broker_id": broker_id,
        "name": "E2E Express Logistics",
        "status": "online",
        "rating": 4.9,
        "total_reviews": 25,
        "total_requests": 50,
        "accepted_requests": 48,
        "completed_requests": 46,
        "cancelled_requests": 1,
        "acceptance_rate": 96.0,
        "completion_rate": 95.8,
        "cancellation_rate": 2.0,
        "avg_response_time_minutes": 8.0,
        "is_verified": True,
    })
    db.collection("Driver").document(driver_id).set({
        "driver_id": driver_id,
        "broker_id": broker_id,
        "vehicle_type": "Truck",
        "status": "active",
        "availability_status": "online",
        "vehicle_available": True,
        "driver_latitude": 31.5300,
        "driver_longitude": 74.3650,
        "last_heartbeat": now_iso,
    })

    # 1. Shipper creates pending shipment in Firestore Emulator (enforcing rules)
    shipper_jwt = _make_auth_jwt(shipper_uid)
    st_ord, _ = _fs_request(
        "POST",
        "Orders",
        query=f"documentId={order_id}",
        body=_fs_fields({
            "order_id": order_id,
            "user_uid": shipper_uid,
            "broker_id": broker_id,
            "selected_broker_id": broker_id,
            "vehicle_type": "Truck",
            "item_type": "Furniture",
            "weight": 1500,
            "quantity": 2,
            "pickup_lat": 31.5204,
            "pickup_lng": 74.3587,
            "drop_lat": 33.6844,
            "drop_lng": 73.0479,
            "status": "pending",
            "created_at": now_iso,
        }),
        token=shipper_jwt,
    )
    assert st_ord == 200

    # 2. FastAPI /recommend evaluates Firestore Emulator candidates with v001 model -> Top-1 Broker
    app.dependency_overrides[verify_firebase_token] = lambda: shipper_uid
    client = TestClient(app)
    try:
        rec_resp = client.post(
            "/recommend",
            json={
                "request_id": order_id,
                "user_uid": shipper_uid,
                "pickup_lat": 31.5204,
                "pickup_lng": 74.3587,
                "drop_lat": 33.6844,
                "drop_lng": 73.0479,
                "required_vehicle_type": "Truck",
                "cargo_type": "Furniture",
                "weight": 1500,
                "quantity": 2,
            },
        )
        assert rec_resp.status_code == 200
        rec_body = rec_resp.json()
        assert rec_body["ai_executed"] is True
        assert len(rec_body["recommendations"]) == 1
        assert rec_body["recommendations"][0]["broker_id"] == broker_id
        assert db.collection("MLRecommendationEvents").document(order_id).get().exists

        # 3. Broker assigns eligible Driver & Driver transitions to active On Ride (`in_transit`)
        broker_jwt = _make_auth_jwt(broker_id)
        driver_jwt = _make_auth_jwt(driver_id)
        st_accept, _ = _fs_request(
            "PATCH",
            f"Orders/{order_id}",
            query="updateMask.fieldPaths=status&updateMask.fieldPaths=assigned_driver_id",
            body=_fs_fields({"status": "driver_offer_sent", "assigned_driver_id": driver_id}),
            token=broker_jwt,
        )
        assert st_accept == 200

        st_transit, _ = _fs_request(
            "PATCH",
            f"Orders/{order_id}",
            query="updateMask.fieldPaths=status",
            body=_fs_fields({"status": "in_transit"}),
            token=driver_jwt,
        )
        assert st_transit == 200

        # Driver cannot be recommended while active ride occupies them, and Admin sees active order
        rec_while_busy = client.post(
            "/recommend",
            json={"user_uid": shipper_uid, "pickup_lat": 31.5204, "pickup_lng": 74.3587, "required_vehicle_type": "Truck"},
        )
        assert rec_while_busy.status_code == 200
        assert rec_while_busy.json()["recommendations"] == []
        # Verify Admin status priority: Driver with active in_transit order => On Ride
        active_orders_snaps = list(db.collection("Orders").where("status", "==", "in_transit").stream())
        assert any(s.to_dict().get("assigned_driver_id") == driver_id for s in active_orders_snaps)
    finally:
        app.dependency_overrides.pop(verify_firebase_token, None)

    # 4. Driver completes the order
    st_done, _ = _fs_request(
        "PATCH",
        f"Orders/{order_id}",
        query="updateMask.fieldPaths=status&updateMask.fieldPaths=completed_counted",
        body=_fs_fields({"status": "completed", "completed_counted": True}),
        token=driver_jwt,
    )
    assert st_done == 200

    # 5. Shipper submits deterministic Review
    rev_id = f"review_order_{order_id}_user_{shipper_uid}_broker_{broker_id}"
    st_rev, _ = _fs_request(
        "POST",
        "Reviews",
        query=f"documentId={rev_id}",
        body=_fs_fields({
            "review_id": rev_id,
            "order_id": order_id,
            "reviewer_id": shipper_uid,
            "reviewer_role": "user",
            "reviewee_id": broker_id,
            "reviewee_role": "broker",
            "rating": 5,
            "comment": "Smooth E2E trip",
        }),
        token=shipper_jwt,
    )
    assert st_rev == 200

    # 6. ML collector records finalized genuine outcome (PII stripped)
    sync = collect_and_sync_genuine_outcomes(db=db)
    assert sync["newly_collected_count"] == 1
    out_snap = db.collection("MLTrainingOutcomes").document(f"{order_id}__{broker_id}").get()
    assert out_snap.exists
    out_data = out_snap.to_dict()
    assert out_data["is_successful"] == 1
    assert out_data["is_synthetic"] is False
    assert "user_uid" not in out_data


def test_tc_e2e_02_negative_no_eligible_brokers_blocks_recommendation(emulator_repo):
    """TC-E2E-02: Offline broker or busy/mismatched drivers yield ai_executed=False and empty list."""
    db, _ = emulator_repo
    db.collection("Broker").document("brk_off_e2e").set({"status": "offline", "rating": 5.0})
    db.collection("Driver").document("drv_off_e2e").set({
        "broker_id": "brk_off_e2e",
        "vehicle_type": "Truck",
        "availability_status": "online",
        "vehicle_available": True,
        "driver_latitude": 31.5204,
        "driver_longitude": 74.3587,
        "last_heartbeat": datetime.now(timezone.utc).isoformat(),
    })

    app.dependency_overrides[verify_firebase_token] = lambda: "e2e_shipper_none"
    client = TestClient(app)
    try:
        resp = client.post(
            "/recommend",
            json={"user_uid": "e2e_shipper_none", "pickup_lat": 31.5204, "pickup_lng": 74.3587, "required_vehicle_type": "Truck"},
        )
        assert resp.status_code == 200
        assert resp.json()["ai_executed"] is False
        assert resp.json()["recommendations"] == []
    finally:
        app.dependency_overrides.pop(verify_firebase_token, None)


def test_tc_e2e_03_shipper_cancellation_blocks_assignment_and_ml_collection(emulator_repo):
    """TC-E2E-03: Cancelled order cannot accept driver assignment and is excluded from ML outcomes."""
    db, _ = emulator_repo
    shipper_uid = "e2e_shipper_can"
    broker_id = "e2e_broker_can"
    order_id = "ord_e2e_cancelled"
    shipper_jwt = _make_auth_jwt(shipper_uid)
    broker_jwt = _make_auth_jwt(broker_id)

    db.collection("User").document(shipper_uid).set({"uid": shipper_uid, "role": "user", "status": "active"})
    db.collection("Orders").document(order_id).set({
        "order_id": order_id,
        "user_uid": shipper_uid,
        "broker_id": broker_id,
        "vehicle_type": "Truck",
        "status": "pending",
    })

    st_can, _ = _fs_request(
        "PATCH",
        f"Orders/{order_id}",
        query="updateMask.fieldPaths=status&updateMask.fieldPaths=cancelled_by&updateMask.fieldPaths=cancelled_by_uid",
        body=_fs_fields({"status": "cancelled", "cancelled_by": "shipper", "cancelled_by_uid": shipper_uid}),
        token=shipper_jwt,
    )
    assert st_can == 200

    # Broker cannot assign a driver to a cancelled order (enforced by keepsCancelledFrozen rule)
    st_assign, _ = _fs_request(
        "PATCH",
        f"Orders/{order_id}",
        query="updateMask.fieldPaths=status&updateMask.fieldPaths=assigned_driver_id",
        body=_fs_fields({"status": "driver_offer_sent", "assigned_driver_id": "drv_x"}),
        token=broker_jwt,
    )
    assert st_assign == 403

    # Shipper-cancelled order must NOT enter MLTrainingOutcomes
    sync = collect_and_sync_genuine_outcomes(db=db)
    assert sync["newly_collected_count"] == 0
    assert not db.collection("MLTrainingOutcomes").document(f"{order_id}__{broker_id}").get().exists


def test_tc_e2e_04_security_boundary_admin_endpoints_and_firestore_rules(emulator_repo):
    """TC-E2E-04: Unauthorized clients blocked at both FastAPI Admin endpoints and Firestore Emulator."""
    db, _ = emulator_repo
    client = TestClient(app)
    app.dependency_overrides.clear()

    # Unauthenticated call to Admin ML control plane fails cleanly
    assert client.get("/admin/ml/status").status_code in (401, 403)
    assert client.post("/admin/ml/sync-outcomes").status_code in (401, 403)

    # Authorized Admin token works against Emulator DB
    app.dependency_overrides[verify_admin_token] = lambda: {
        "uid": "admin_e2e",
        "email": "admin@trucklink.ai",
        "role": "superadmin",
    }
    try:
        st = client.get("/admin/ml/status")
        assert st.status_code == 200
        assert st.json()["active_model_version"] == "v001"
    finally:
        app.dependency_overrides.clear()

    # Non-admin user blocked from writing MLModelRegistry in Firestore Emulator
    user_jwt = _make_auth_jwt("regular_user_1")
    st_reg, _ = _fs_request(
        "PATCH",
        "MLModelRegistry/v999",
        body=_fs_fields({"status": "active"}),
        token=user_jwt,
    )
    assert st_reg == 403
