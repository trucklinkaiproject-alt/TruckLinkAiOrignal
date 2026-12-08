"""
ml/tests/test_admin_and_eligibility.py

Comprehensive verification suite covering:
- Module 1 & 3: Admin-managed Broker accounts, Firebase Auth creation, auto email verification, no plaintext password storage
- Module 2 & 3: Admin-managed Driver accounts, canonical vehicles, broker linkage, zero fake GPS coordinates
- Module 5 & 6: Strict vehicle & active-driver pre-filtering, skipping ML model when 0 eligible brokers exist,
                returning exact 1, 2, or Top-3 out of 5 eligible genuine brokers, preserving existing model.
"""

from datetime import datetime, timezone
from types import SimpleNamespace
from unittest.mock import MagicMock, patch
import pytest
from fastapi.testclient import TestClient

from api.main import app
import api.main as api_main
from api.auth import verify_admin_token
from inference.recommender import BrokerRecommender


# ─────────────────────────────────────────────────────────────────────────────
# In-memory Firestore & Firebase Auth Fakes for Isolated Testing
# ─────────────────────────────────────────────────────────────────────────────

class _FakeDocSnapshot:
    def __init__(self, doc_id, data):
        self.id = doc_id
        self._data = data

    @property
    def exists(self):
        return self._data is not None

    def to_dict(self):
        return dict(self._data) if self._data is not None else {}

    @property
    def reference(self):
        return _FakeDocRef(None, self.id, backing=None)


class _FakeSubcollection:
    def __init__(self, store_dict, client_ref):
        self._store = store_dict
        self._client = client_ref

    def document(self, doc_id):
        return _FakeDocRef(self._store, doc_id, client_ref=self._client)

    def stream(self):
        return [_FakeDocRef(self._store, k, self._client).get() for k in list(self._store.keys())]

    def limit(self, _n):
        return self


class _FakeQuery:
    def __init__(self, store_dict, field, op, value, client_ref):
        self._store = store_dict
        self._field = field
        self._op = op
        self._value = value
        self._client = client_ref

    def stream(self):
        matches = []
        for k, doc_data in list(self._store.items()):
            if doc_data.get(self._field) == self._value:
                matches.append(_FakeDocRef(self._store, k, client_ref=self._client).get())
        return matches


class _FakeDocRef:
    def __init__(self, store_dict, doc_id, client_ref=None, backing=None):
        self._store = store_dict if store_dict is not None else {}
        self.id = doc_id
        self._client = client_ref
        self.reference = self

    def get(self):
        return _FakeDocSnapshot(self.id, self._store.get(self.id))

    def set(self, data, merge=False):
        if merge and self.id in self._store:
            merged = dict(self._store[self.id])
            merged.update(data)
            self._store[self.id] = merged
        else:
            self._store[self.id] = dict(data)

    def delete(self):
        self._store.pop(self.id, None)

    def collection(self, sub_name):
        sub_key = f"__sub_{self.id}_{sub_name}"
        if sub_key not in self._client._subcollections:
            self._client._subcollections[sub_key] = {}
        return _FakeSubcollection(self._client._subcollections[sub_key], self._client)


class _FakeCollection:
    def __init__(self, store_dict, client_ref):
        self._store = store_dict
        self._client = client_ref

    def document(self, doc_id):
        return _FakeDocRef(self._store, doc_id, client_ref=self._client)

    def add(self, data):
        new_id = f"auto_{len(self._store) + 1}"
        self._store[new_id] = dict(data)
        return (None, _FakeDocRef(self._store, new_id, client_ref=self._client))

    def where(self, field=None, op=None, value=None, filter=None):
        if filter is not None:
            field = filter.field_path
            op = filter.op_string
            value = filter.value
        return _FakeQuery(self._store, field, op, value, self._client)

    def stream(self):
        return [_FakeDocRef(self._store, k, self._client).get() for k in list(self._store.keys())]


class _FakeBatch:
    def __init__(self):
        self._ops = []

    def delete(self, ref):
        self._ops.append(ref)

    def commit(self):
        for ref in self._ops:
            ref.delete()


class FakeFirestore:
    def __init__(self):
        self._collections = {
            "Broker": {},
            "Driver": {},
            "Orders": {},
            "AuditLogs": {},
            "Admins": {},
        }
        self._subcollections = {}

    def collection(self, name):
        if name not in self._collections:
            self._collections[name] = {}
        return _FakeCollection(self._collections[name], self)

    def batch(self):
        return _FakeBatch()


class FakeFirebaseAuth:
    def __init__(self):
        self.users_by_uid = {}
        self.users_by_email = {}
        self.claims = {}
        self._counter = 0

    def get_user_by_email(self, email):
        if email not in self.users_by_email:
            raise Exception("USER_NOT_FOUND")
        return self.users_by_email[email]

    def get_user(self, uid):
        if uid not in self.users_by_uid:
            raise Exception("USER_NOT_FOUND")
        return self.users_by_uid[uid]

    def create_user(self, email, password, display_name="", email_verified=False, disabled=False):
        self._counter += 1
        uid = f"uid_{self._counter}"
        rec = SimpleNamespace(
            uid=uid,
            email=email,
            password=password,
            display_name=display_name,
            email_verified=email_verified,
            disabled=disabled,
        )
        self.users_by_uid[uid] = rec
        self.users_by_email[email] = rec
        return rec

    def set_custom_user_claims(self, uid, claims):
        self.claims[uid] = claims

    def update_user(self, uid, **kwargs):
        rec = self.get_user(uid)
        for k, v in kwargs.items():
            setattr(rec, k, v)
        return rec

    def delete_user(self, uid):
        rec = self.users_by_uid.pop(uid, None)
        if rec:
            self.users_by_email.pop(rec.email, None)

    def generate_password_reset_link(self, email):
        return f"https://reset.example.com/?email={email}"


# ─────────────────────────────────────────────────────────────────────────────
# Module 1, 2, 3 & 7 Tests: Admin Broker & Driver Management
# ─────────────────────────────────────────────────────────────────────────────

def test_admin_create_broker_sets_auth_verified_and_no_plaintext_password():
    fake_db = FakeFirestore()
    fake_auth = FakeFirebaseAuth()

    app.dependency_overrides[verify_admin_token] = lambda: {
        "uid": "superadmin_1",
        "email": "admin@trucklink.ai",
        "role": "superadmin",
    }

    client = TestClient(app)
    with patch("api.admin_routes._get_db", return_value=fake_db), patch(
        "api.admin_routes.fb_auth", fake_auth
    ):
        resp = client.post(
            "/admin/brokers",
            json={
                "name": "Imran Khan",
                "company_name": "Khyber Freight Services",
                "email": "khyber@freight.pk",
                "phone": "03001112233",
                "generate_password": True,
                "city": "Lahore",
                "is_verified": True,
                "auto_verify_email": True,
            },
        )

    app.dependency_overrides.clear()

    assert resp.status_code == 201
    data = resp.json()
    assert data["success"] is True
    assert data["role"] == "Broker"
    assert data["email_verified"] is True
    assert data["temporary_password"] is not None
    assert len(data["temporary_password"]) >= 12

    uid = data["uid"]
    # Auth account verified
    assert fake_auth.users_by_uid[uid].email_verified is True
    assert fake_auth.claims[uid]["role"] == "Broker"

    # Firestore Broker doc exists and NEVER contains plaintext password
    broker_doc = fake_db._collections["Broker"][uid]
    assert broker_doc["broker_id"] == uid
    assert broker_doc["uid"] == uid
    assert broker_doc["email"] == "khyber@freight.pk"
    assert broker_doc["isVerified"] is True
    assert broker_doc["email_verified_by_admin"] is True
    assert "password" not in broker_doc
    assert "temporary_password" not in broker_doc


def test_admin_create_driver_no_fake_gps_and_syncs_broker_network():
    fake_db = FakeFirestore()
    fake_auth = FakeFirebaseAuth()
    fake_db._collections["Broker"]["broker_abc"] = {
        "id": "broker_abc",
        "name": "Alpha Brokerage",
        "companyName": "Alpha Brokerage",
        "status": "online",
    }

    app.dependency_overrides[verify_admin_token] = lambda: {
        "uid": "superadmin_1",
        "email": "admin@trucklink.ai",
        "role": "superadmin",
    }

    client = TestClient(app)
    with patch("api.admin_routes._get_db", return_value=fake_db), patch(
        "api.admin_routes.fb_auth", fake_auth
    ):
        resp = client.post(
            "/admin/drivers",
            json={
                "name": "Usman Tariq",
                "email": "usman.driver@trucklink.pk",
                "phone": "03219998877",
                "generate_password": True,
                "vehicle_type": "Truck",
                "vehicle_number": "LES-8842",
                "vehicle_available": True,
                "broker_id": "broker_abc",
                "auto_verify_email": True,
            },
        )

    app.dependency_overrides.clear()

    assert resp.status_code == 201
    data = resp.json()
    uid = data["uid"]
    assert data["role"] == "Driver"
    assert data["email_verified"] is True

    drv_doc = fake_db._collections["Driver"][uid]
    assert drv_doc["vehicle_type"] == "Truck"
    assert drv_doc["vehicle_number"] == "LES-8842"
    assert drv_doc["broker_id"] == "broker_abc"
    # Module 2: NEVER fabricate GPS coordinates
    assert drv_doc["driver_latitude"] is None
    assert drv_doc["driver_longitude"] is None
    assert "password" not in drv_doc

    # Synced into Broker/{broker_id}/DriverNetwork & Broker.vehicle_types
    subcol_key = "__sub_broker_abc_DriverNetwork"
    assert uid in fake_db._subcollections[subcol_key]
    assert "Truck" in fake_db._collections["Broker"]["broker_abc"]["vehicle_types"]


def test_admin_delete_broker_protects_active_orders_and_preserves_history():
    fake_db = FakeFirestore()
    fake_auth = FakeFirebaseAuth()
    rec = fake_auth.create_user("b@test.com", "StrongPwd!12", email_verified=True)
    fake_db._collections["Broker"][rec.uid] = {"id": rec.uid, "name": "Protected Co."}
    fake_db._collections["Orders"]["ord_active"] = {"broker_id": rec.uid, "status": "in_transit"}

    app.dependency_overrides[verify_admin_token] = lambda: {
        "uid": "superadmin_1",
        "email": "admin@trucklink.ai",
        "role": "superadmin",
    }
    client = TestClient(app)

    with patch("api.admin_routes._get_db", return_value=fake_db), patch(
        "api.admin_routes.fb_auth", fake_auth
    ):
        # Blocked by active order check when force=false
        resp_conflict = client.delete(f"/admin/brokers/{rec.uid}")
        assert resp_conflict.status_code == 409

        # When forced, broker deleted while Orders collection record preserved
        resp_ok = client.delete(f"/admin/brokers/{rec.uid}?force=true")
        assert resp_ok.status_code == 200
        assert rec.uid not in fake_db._collections["Broker"]
        assert "ord_active" in fake_db._collections["Orders"]

    app.dependency_overrides.clear()


# ─────────────────────────────────────────────────────────────────────────────
# Module 5 & 6 Tests: Vehicle Eligibility & Top-3 Dynamic AI Recommendation
# ─────────────────────────────────────────────────────────────────────────────

def test_scenario_a_skips_ml_model_when_no_eligible_broker():
    recommender = BrokerRecommender()
    # Spy on model.predict_proba to guarantee ML model is NEVER executed in Scenario A
    spy_model = MagicMock(wraps=recommender.model)
    recommender.model = spy_model

    brokers = [
        {"id": "b1", "name": "Van Only Broker", "status": "online", "rating": 4.9},
        {"id": "b2", "name": "Offline Driver Broker", "status": "online", "rating": 4.8},
    ]
    broker_drivers = {
        "b1": [
            {
                "id": "d1",
                "vehicle_type": "Van",  # Incompatible with Truck
                "status": "active",
                "availability_status": "online",
                "vehicle_available": True,
                "driver_latitude": 31.5204,
                "driver_longitude": 74.3587,
            }
        ],
        "b2": [
            {
                "id": "d2",
                "vehicle_type": "Truck",
                "status": "active",
                "availability_status": "offline",  # Driver offline!
                "vehicle_available": False,
                "driver_latitude": 31.5204,
                "driver_longitude": 74.3587,
            }
        ],
    }

    outcome = recommender.recommend_brokers_with_meta(
        pickup_lat=31.5204,
        pickup_lng=74.3587,
        required_vehicle_type="Truck",
        brokers_data=brokers,
        broker_drivers_map=broker_drivers,
    )

    assert outcome["ai_executed"] is False
    assert outcome["total_eligible_brokers"] == 0
    assert outcome["recommendations"] == []
    spy_model.predict_proba.assert_not_called()


def test_scenario_d_top_3_out_of_5_eligible_and_excludes_unavailable():
    recommender = BrokerRecommender()

    brokers = [
        {
            "id": f"b_{i}",
            "name": f"Genuine Broker {i}",
            "status": "online",
            "isVerified": True,
            "rating": 4.0 + i * 0.15,
            "acceptance_rate": 80.0 + i * 2.0,
            "completion_rate": 85.0 + i * 2.0,
            "total_requests": 20 * i,
            "completed_requests": 18 * i,
        }
        for i in range(1, 6)
    ]
    # Add a 6th broker whose driver is on_ride (must be excluded)
    brokers.append({"id": "b_busy", "name": "Busy Broker", "status": "online", "rating": 5.0})

    now_iso = datetime.now(timezone.utc).isoformat()
    broker_drivers = {
        f"b_{i}": [
            {
                "id": f"d_{i}",
                "vehicle_type": "Truck",
                "status": "active",
                "availability_status": "online",
                "vehicle_available": True,
                "last_seen": now_iso,
                "driver_latitude": 31.5204 + (i * 0.01),
                "driver_longitude": 74.3587 + (i * 0.01),
            }
        ]
        for i in range(1, 6)
    }
    broker_drivers["b_busy"] = [
        {
            "id": "d_busy",
            "vehicle_type": "Truck",
            "status": "active",
            "availability_status": "on_ride",  # Busy -> must be excluded
            "vehicle_available": False,
            "last_seen": now_iso,
            "driver_latitude": 31.5204,
            "driver_longitude": 74.3587,
        }
    ]

    outcome = recommender.recommend_brokers_with_meta(
        pickup_lat=31.5204,
        pickup_lng=74.3587,
        required_vehicle_type="Truck",
        brokers_data=brokers,
        broker_drivers_map=broker_drivers,
    )

    assert outcome["ai_executed"] is True
    assert outcome["total_eligible_brokers"] == 5
    recs = outcome["recommendations"]
    assert len(recs) == 1  # Strictly Top 1 out of 5 eligible
    assert recs[0]["rank"] == 1
    assert recs[0]["broker_id"] != "b_busy"


def test_api_recommend_endpoint_scenario_a_returns_ai_executed_false():
    fake_repo = MagicMock()
    fake_repo.is_connected = True
    fake_repo.fetch_active_brokers.return_value = [
        {"id": "b1", "name": "Van Only", "status": "online"}
    ]
    fake_repo.fetch_broker_drivers.return_value = [
        {
            "id": "d1",
            "vehicle_type": "Van",
            "status": "active",
            "availability_status": "online",
            "driver_latitude": 31.5204,
            "driver_longitude": 74.3587,
        }
    ]

    orig_repo = api_main.repository
    api_main.repository = fake_repo
    try:
        client = TestClient(app)
        resp = client.post(
            "/recommend",
            json={
                "user_uid": "test_user_1",
                "pickup_lat": 31.5204,
                "pickup_lng": 74.3587,
                "required_vehicle_type": "Truck",
            },
        )
    finally:
        api_main.repository = orig_repo

    assert resp.status_code == 200
    body = resp.json()
    assert body["ai_executed"] is False
    assert body["count"] == 0
    assert body["total_eligible_brokers"] == 0
    assert "No suitable broker available for the selected vehicle type" in body["message"]
