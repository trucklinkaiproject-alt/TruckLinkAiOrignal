"""
Admin check while the Firestore daily quota is exhausted: must say so (HTTP 429),
must still refuse access, and must not change any other admin-check outcome.
"""
import types

import pytest
from fastapi.testclient import TestClient
from google.api_core.exceptions import ResourceExhausted

import api.auth as auth
from api.main import app

URL = "/admin/ml/data-stats"
HEADERS = {"Authorization": "Bearer x", "Origin": "https://trucklinkai-adminpanal.vercel.app"}


def _wire(monkeypatch, *, claims=None, get=None):
    monkeypatch.setattr(auth.firebase_admin, "_apps", {"x": 1})
    monkeypatch.setattr(auth.fb_auth, "verify_id_token",
                        lambda t, check_revoked=False: claims or {"uid": "u429", "admin": True})
    ref = types.SimpleNamespace(get=get)
    db = types.SimpleNamespace(collection=lambda n: types.SimpleNamespace(document=lambda u: ref))
    monkeypatch.setattr(auth.fb_firestore, "client", lambda: db)


def _raise(exc):
    def get():
        raise exc
    return get


def test_quota_is_reported_clearly_and_access_still_refused(monkeypatch):
    _wire(monkeypatch, get=_raise(ResourceExhausted("Quota exceeded.")))
    r = TestClient(app).get(URL, headers=HEADERS)
    assert r.status_code == 429
    assert r.json()["detail"] == auth.ADMIN_CHECK_QUOTA_MESSAGE
    assert "stats" not in r.text


def test_other_lookup_failures_are_not_called_quota(monkeypatch):
    # a uid that merely contains the digits 429 must not look like a quota error
    _wire(monkeypatch, get=_raise(RuntimeError("lookup failed for u429abc")))
    r = TestClient(app).get(URL, headers=HEADERS)
    assert r.status_code == 500 and r.json()["detail"] == "Failed to verify admin record."


@pytest.mark.parametrize("claims,doc,code", [
    ({"uid": "u1"}, None, 403),                                  # not an admin
    (None, {"exists": False}, 403),                              # no admin record
    (None, {"exists": True, "status": "suspended"}, 403),        # suspended
])
def test_refusals_unchanged(monkeypatch, claims, doc, code):
    snap = types.SimpleNamespace(exists=(doc or {}).get("exists"), to_dict=lambda: doc)
    _wire(monkeypatch, claims=claims, get=lambda: snap)
    assert TestClient(app).get(URL, headers=HEADERS).status_code == code


def test_quota_inside_an_admin_route_is_429_with_cors(monkeypatch):
    import api.ml_admin_routes as routes

    app.dependency_overrides[auth.verify_admin_token] = lambda: {"uid": "a", "email": "a@x.test"}
    monkeypatch.setattr(routes, "_resolve_db", _raise(ResourceExhausted("Quota exceeded.")))
    try:
        r = TestClient(app, raise_server_exceptions=False).get("/admin/ml/status", headers=HEADERS)
    finally:
        app.dependency_overrides.clear()
    assert r.status_code == 429, r.text
    assert "daily limit" in r.json()["detail"]
    # without CORS headers the browser would only show "Failed to fetch"
    assert r.headers.get("access-control-allow-origin")
