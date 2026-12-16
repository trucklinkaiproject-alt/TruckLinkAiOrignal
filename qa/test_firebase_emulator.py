"""
Firebase & Database Integration QA Tests (TC-FB-01 .. TC-FB-04)

Executed directly against a live Firebase Firestore Emulator enforcing
`TruckLinkAiOrignal/firestore.rules`. Never touches production Firestore.
"""

from __future__ import annotations

import base64
import json
import os
import time
import urllib.error
import urllib.request

import pytest

EMULATOR_HOST = os.getenv("FIRESTORE_EMULATOR_HOST", "127.0.0.1:8080")
PROJECT_ID = os.getenv("FIREBASE_PROJECT_ID", "trucklink-ai-orignal")
BASE_URL = f"http://{EMULATOR_HOST}/v1/projects/{PROJECT_ID}/databases/(default)/documents"


def _b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def _make_auth_jwt(uid: str, *, admin: bool = False) -> str:
    now = int(time.time())
    header = {"alg": "none", "typ": "JWT"}
    payload = {
        "iss": f"https://securetoken.google.com/{PROJECT_ID}",
        "aud": PROJECT_ID,
        "auth_time": now,
        "user_id": uid,
        "sub": uid,
        "iat": now,
        "exp": now + 3600,
        "firebase": {"sign_in_provider": "password"},
    }
    if admin:
        payload["admin"] = True
    return f"{_b64url(json.dumps(header).encode())}.{_b64url(json.dumps(payload).encode())}."


def _to_fs_value(val):
    if val is None:
        return {"nullValue": None}
    if isinstance(val, bool):
        return {"booleanValue": val}
    if isinstance(val, int):
        return {"integerValue": str(val)}
    if isinstance(val, float):
        return {"doubleValue": val}
    if isinstance(val, str):
        return {"stringValue": val}
    if isinstance(val, list):
        return {"arrayValue": {"values": [_to_fs_value(x) for x in val]}}
    if isinstance(val, dict):
        return {"mapValue": {"fields": {k: _to_fs_value(v) for k, v in val.items()}}}
    return {"stringValue": str(val)}


def _fs_fields(doc: dict) -> dict:
    return {"fields": {k: _to_fs_value(v) for k, v in doc.items()}}


def _fs_request(
    method: str,
    rel_path: str,
    *,
    body: dict | None = None,
    token: str | None = None,
    query: str = "",
):
    url = f"{BASE_URL}/{rel_path.lstrip('/')}"
    if query:
        url = f"{url}?{query}"
    data = json.dumps(body).encode("utf-8") if body is not None else None
    headers = {"Content-Type": "application/json"}
    if token is not None:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            raw = resp.read().decode("utf-8")
            return resp.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        raw = e.read().decode("utf-8")
        try:
            parsed = json.loads(raw)
        except Exception:
            parsed = {"error": raw}
        return e.code, parsed


def _clear_emulator():
    url = f"http://{EMULATOR_HOST}/emulator/v1/projects/{PROJECT_ID}/databases/(default)/documents"
    req = urllib.request.Request(url, method="DELETE")
    with urllib.request.urlopen(req, timeout=10):
        pass


@pytest.fixture(autouse=True)
def clean_emulator_db():
    _clear_emulator()
    yield
    _clear_emulator()


def test_tc_fb_01_authenticated_shipper_create_read_and_unauth_denied():
    """TC-FB-01: Authenticated Shipper creates & reads own order; unauthenticated read/write denied (403)."""
    shipper_uid = "fb_shipper_1"
    # Seed User/{uid} as owner (required by firestore.rules Orders create)
    st, _ = _fs_request(
        "PATCH",
        f"User/{shipper_uid}",
        body=_fs_fields({"uid": shipper_uid, "role": "user", "status": "active", "name": "Test Shipper"}),
        token="owner",
    )
    assert st == 200

    shipper_jwt = _make_auth_jwt(shipper_uid)
    order_doc = {
        "order_id": "ord_fb_1",
        "user_uid": shipper_uid,
        "broker_id": "fb_broker_1",
        "status": "pending",
        "vehicle_type": "Truck",
        "weight": 1500,
        "quantity": 2,
    }
    st_create, _ = _fs_request(
        "POST",
        "Orders",
        query="documentId=ord_fb_1",
        body=_fs_fields(order_doc),
        token=shipper_jwt,
    )
    assert st_create == 200

    st_read_own, doc_own = _fs_request("GET", "Orders/ord_fb_1", token=shipper_jwt)
    assert st_read_own == 200
    assert doc_own["fields"]["status"]["stringValue"] == "pending"

    # Unauthenticated read & write must be rejected
    st_unauth_read, _ = _fs_request("GET", "Orders/ord_fb_1", token=None)
    st_unauth_write, _ = _fs_request(
        "POST",
        "Orders",
        query="documentId=ord_fb_unauth",
        body=_fs_fields(order_doc),
        token=None,
    )
    assert st_unauth_read == 403
    assert st_unauth_write == 403


def test_tc_fb_02_cross_user_isolation_and_ml_collection_protection():
    """TC-FB-02: Non-participant cannot read foreign order; clients cannot write ML governance collections."""
    _fs_request(
        "PATCH",
        "Orders/ord_fb_private",
        body=_fs_fields({
            "order_id": "ord_fb_private",
            "user_uid": "owner_shipper",
            "broker_id": "owner_broker",
            "status": "pending",
        }),
        token="owner",
    )

    stranger_jwt = _make_auth_jwt("other_user_99")
    st_read_foreign, _ = _fs_request("GET", "Orders/ord_fb_private", token=stranger_jwt)
    assert st_read_foreign == 403

    # Non-admin client cannot write MLPipelineState, MLModelRegistry, or MLTrainingOutcomes
    for path in (
        "MLPipelineState/active_model",
        "MLModelRegistry/v999",
        "MLTrainingOutcomes/fake_outcome",
    ):
        st_ml, _ = _fs_request(
            "PATCH",
            path,
            body=_fs_fields({"tampered": True}),
            token=stranger_jwt,
        )
        assert st_ml == 403


def test_tc_fb_03_shipper_cancellation_rules_pre_vs_post_driver_assignment():
    """TC-FB-03: Shipper cancels pending order (200), but cancellation after driver assignment is rejected (403)."""
    shipper_uid = "fb_shipper_cancel"
    shipper_jwt = _make_auth_jwt(shipper_uid)

    # 1. Pending order (no driver) -> shipper cancellation allowed
    _fs_request(
        "PATCH",
        "Orders/ord_fb_can_ok",
        body=_fs_fields({
            "order_id": "ord_fb_can_ok",
            "user_uid": shipper_uid,
            "broker_id": "fb_broker_1",
            "status": "pending",
        }),
        token="owner",
    )
    mask = "updateMask.fieldPaths=status&updateMask.fieldPaths=cancelled_by&updateMask.fieldPaths=cancelled_by_uid"
    st_ok, _ = _fs_request(
        "PATCH",
        "Orders/ord_fb_can_ok",
        query=mask,
        body=_fs_fields({
            "status": "cancelled",
            "cancelled_by": "shipper",
            "cancelled_by_uid": shipper_uid,
        }),
        token=shipper_jwt,
    )
    assert st_ok == 200

    # 2. Assigned/In-transit order -> shipper cancellation denied by firestore.rules
    _fs_request(
        "PATCH",
        "Orders/ord_fb_can_blocked",
        body=_fs_fields({
            "order_id": "ord_fb_can_blocked",
            "user_uid": shipper_uid,
            "broker_id": "fb_broker_1",
            "assigned_driver_id": "fb_driver_1",
            "status": "in_transit",
        }),
        token="owner",
    )
    st_blocked, _ = _fs_request(
        "PATCH",
        "Orders/ord_fb_can_blocked",
        query=mask,
        body=_fs_fields({
            "status": "cancelled",
            "cancelled_by": "shipper",
            "cancelled_by_uid": shipper_uid,
        }),
        token=shipper_jwt,
    )
    assert st_blocked == 403


def test_tc_fb_04_deterministic_review_uniqueness_and_role_guards():
    """TC-FB-04: Single deterministic review succeeds on completed order; duplicate & foreign-UID reviews fail."""
    shipper_uid = "fb_shipper_rev"
    broker_id = "fb_broker_rev"
    order_id = "ord_fb_rev_1"
    shipper_jwt = _make_auth_jwt(shipper_uid)

    _fs_request(
        "PATCH",
        f"Orders/{order_id}",
        body=_fs_fields({
            "order_id": order_id,
            "user_uid": shipper_uid,
            "broker_id": broker_id,
            "assigned_driver_id": "drv_rev_1",
            "status": "completed",
        }),
        token="owner",
    )

    rev_id = f"review_order_{order_id}_user_{shipper_uid}_broker_{broker_id}"
    rev_payload = _fs_fields({
        "review_id": rev_id,
        "order_id": order_id,
        "reviewer_id": shipper_uid,
        "reviewer_role": "user",
        "reviewee_id": broker_id,
        "reviewee_role": "broker",
        "rating": 5,
        "comment": "Timely and safe freight delivery",
    })
    st_first, _ = _fs_request(
        "POST",
        "Reviews",
        query=f"documentId={rev_id}",
        body=rev_payload,
        token=shipper_jwt,
    )
    assert st_first == 200

    # Duplicate create with same deterministic ID rejected (409 ALREADY_EXISTS)
    st_dup, _ = _fs_request(
        "POST",
        "Reviews",
        query=f"documentId={rev_id}",
        body=rev_payload,
        token=shipper_jwt,
    )
    assert st_dup == 409

    # Another user trying to submit review for this order rejected (403 PERMISSION_DENIED)
    other_jwt = _make_auth_jwt("attacker_uid")
    bad_rev_id = f"review_order_{order_id}_user_attacker_uid_broker_{broker_id}"
    st_attacker, _ = _fs_request(
        "POST",
        "Reviews",
        query=f"documentId={bad_rev_id}",
        body=_fs_fields({
            "order_id": order_id,
            "reviewer_id": "attacker_uid",
            "reviewer_role": "user",
            "reviewee_id": broker_id,
            "reviewee_role": "broker",
            "rating": 1,
        }),
        token=other_jwt,
    )
    assert st_attacker == 403
