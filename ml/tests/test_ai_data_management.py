"""
AI data-management backend: stats with quota fallback, full CSV exports,
retraining eligibility/locking, and the GitHub Actions job runner.
Uses an in-memory Firestore fake; never touches the real project.
"""
import csv
import io
from datetime import datetime, timedelta, timezone

import pytest
from fastapi import HTTPException
from fastapi.testclient import TestClient

import api.ai_data_routes as adr
from api.auth import verify_admin_token


# ───────────────────────── in-memory Firestore fake ──────────────────────
class ResourceExhausted(Exception):
    """Same class name google.api_core uses for HTTP 429 quota errors."""


class Snap:
    def __init__(self, doc_id, data):
        self.id, self._d = doc_id, data

    @property
    def exists(self):
        return self._d is not None

    def to_dict(self):
        return dict(self._d) if self._d is not None else None


class DocRef:
    def __init__(self, store, coll, doc_id):
        self.store, self.coll, self.id = store, coll, doc_id

    def get(self, transaction=None):
        self.store.reads += 1
        self.store.maybe_fail()
        return Snap(self.id, self.store.data.get(self.coll, {}).get(self.id))

    def set(self, data, merge=False):
        coll = self.store.data.setdefault(self.coll, {})
        coll[self.id] = {**coll.get(self.id, {}), **data} if merge else dict(data)


class Query:
    def __init__(self, store, coll, limit=None, after=None):
        self.store, self.coll, self._limit, self._after = store, coll, limit, after

    def order_by(self, *_a, **_k):
        return self

    def limit(self, n):
        return Query(self.store, self.coll, n, self._after)

    def start_after(self, snap):
        return Query(self.store, self.coll, self._limit, snap.id)

    def stream(self):
        self.store.maybe_fail()
        ids = sorted(self.store.data.get(self.coll, {}))
        if self._after is not None:
            ids = [i for i in ids if i > self._after]
        if self._limit:
            ids = ids[: self._limit]
        self.store.pages += 1
        return [Snap(i, self.store.data[self.coll][i]) for i in ids]


class Coll(Query):
    def document(self, doc_id):
        return DocRef(self.store, self.coll, doc_id)

    def add(self, data):
        self.store.data.setdefault(self.coll, {})[f"auto{len(self.store.data.get(self.coll, {}))}"] = data


class FakeDB:
    def __init__(self, data=None, fail_after_pages=None):
        self.data = data or {}
        self.reads = self.pages = 0
        self.fail_after_pages = fail_after_pages
        self.fail_all = False

    def maybe_fail(self):
        if self.fail_all or (self.fail_after_pages is not None and self.pages >= self.fail_after_pages):
            raise ResourceExhausted("429 Quota exceeded.")

    def collection(self, name):
        return Coll(self, name)


# ─────────────────────────────── helpers ─────────────────────────────────
@pytest.fixture
def client(monkeypatch):
    from api.main import app

    app.dependency_overrides[verify_admin_token] = lambda: {"uid": "admin1", "email": "a@x.test"}
    yield app
    app.dependency_overrides.clear()
    adr._stats_memory_cache.clear()


def _use_db(monkeypatch, db):
    monkeypatch.setattr(adr, "_db_provider", lambda: db)


# ─────────────────────────────── eligibility ─────────────────────────────
def test_eligibility_uses_only_valid_genuine_outcomes_and_milestones():
    e = adr.retraining_eligibility(499)
    assert e["manual_retraining_allowed"] is False and e["next_milestone"] == 500
    e = adr.retraining_eligibility(500)
    assert e["manual_retraining_allowed"] is True and e["milestone_reached"] is True
    e = adr.retraining_eligibility(700, last_trained_count=500)
    assert e["next_milestone"] == 1000 and e["remaining_to_next_milestone"] == 300
    assert adr.retraining_eligibility(12000, 10000)["next_milestone"] is None


def test_milestones_are_configurable(monkeypatch):
    monkeypatch.setenv("ML_TRAINING_MILESTONES", "200,800")
    assert adr.retraining_eligibility(250)["milestones"] == [200, 800]


def test_quota_error_detection():
    assert adr.is_quota_error(ResourceExhausted("429 Quota exceeded."))
    assert not adr.is_quota_error(ValueError("bad input"))


# ───────────────────────────────── CSV ───────────────────────────────────
def test_export_reads_every_page_without_duplicates_or_secrets():
    db = FakeDB({"Orders": {f"o{i:04d}": {"status": "pending", "weight": i, "fcmToken": "SECRET",
                                          "nested": {"a": 1}, "maybe": None if i % 2 else "x"}
                            for i in range(1203)}})
    body, n = adr.rows_to_csv(adr.iter_collection_pages(db, "Orders", page_size=500))
    rows = list(csv.DictReader(io.StringIO(body)))
    assert n == 1203 == len(rows) == len({r["document_id"] for r in rows})
    assert db.pages == 3  # 500 + 500 + 203: not just the first page
    assert "fcmToken" not in rows[0] and "SECRET" not in body
    assert rows[0]["nested"] == '{"a": 1}' and rows[1]["maybe"] == ""


def test_export_endpoint_returns_csv(monkeypatch, client):
    _use_db(monkeypatch, FakeDB({"Broker": {"b1": {"name": "A"}, "b2": {"name": "B"}}}))
    r = TestClient(client).get("/admin/exports/brokers.csv")
    assert r.status_code == 200 and r.headers["x-export-row-count"] == "2"
    assert "attachment" in r.headers["content-disposition"]


def test_export_quota_failure_midway_is_not_reported_as_success(monkeypatch, client):
    db = FakeDB({"Driver": {f"d{i:04d}": {"x": i} for i in range(1200)}}, fail_after_pages=1)
    monkeypatch.setattr(adr, "EXPORT_PAGE_SIZE", 500)
    _use_db(monkeypatch, db)
    r = TestClient(client).get("/admin/exports/drivers.csv")
    assert r.status_code == 429 and "NOT completed" in r.json()["detail"]


def test_unknown_export_dataset_404(monkeypatch, client):
    _use_db(monkeypatch, FakeDB())
    assert TestClient(client).get("/admin/exports/passwords.csv").status_code == 404


# ─────────────────────────────── data stats ──────────────────────────────
def test_stats_live_then_cached_with_quota_flag(monkeypatch, client):
    db = FakeDB()
    _use_db(monkeypatch, db)
    live = {"orders": {"total_shipment_requests": 41}, "training": {"training_ready_records": 12,
                                                                    "last_trained_at_outcome_count": 0}}
    monkeypatch.setattr(adr, "compute_live_stats", lambda _db: {k: dict(v) for k, v in live.items()})
    r = TestClient(client).get("/admin/ml/data-stats").json()
    assert r["freshness"] == "live" and r["stats"]["orders"]["total_shipment_requests"] == 41
    assert r["stats"]["training"]["eligibility"]["manual_retraining_allowed"] is False

    def boom(_db):
        raise ResourceExhausted("429 Quota exceeded.")

    monkeypatch.setattr(adr, "compute_live_stats", boom)
    adr._stats_memory_cache.clear()  # force the Firestore cache document path
    db.fail_all = False
    r2 = TestClient(client).get("/admin/ml/data-stats").json()
    assert r2["freshness"] == "cached" and r2["quota_exceeded"] is True
    assert r2["synced_at_utc"] == r["synced_at_utc"]


def test_stats_quota_without_any_cache_is_an_error_not_zeroes(monkeypatch, client):
    db = FakeDB()
    _use_db(monkeypatch, db)

    def boom(_db):
        db.fail_all = True
        raise ResourceExhausted("429 Quota exceeded.")

    monkeypatch.setattr(adr, "compute_live_stats", boom)
    assert TestClient(client).get("/admin/ml/data-stats").status_code == 429


# ─────────────────────────────── retraining ──────────────────────────────
def _patch_txn(monkeypatch):
    import google.cloud.firestore as gfs

    class Txn:
        def set(self, ref, data, merge=False):
            ref.set(data, merge=merge)

    monkeypatch.setattr(gfs, "transactional", lambda fn: (lambda txn: fn(txn)))
    monkeypatch.setattr(FakeDB, "transaction", lambda self: Txn(), raising=False)


def test_retrain_refused_below_minimum_genuine_outcomes(monkeypatch, client):
    _patch_txn(monkeypatch)
    _use_db(monkeypatch, FakeDB({"MLPipelineState": {"trigger_state": {"total_collected_eligible_outcomes": 120}}}))
    called = []
    monkeypatch.setattr(adr, "_github_dispatch", lambda *a: called.append(a))
    r = TestClient(client).post("/admin/ml/retrain-request")
    assert r.status_code == 409 and "120 valid" in r.json()["detail"] and not called


def test_retrain_dispatches_once_and_blocks_duplicates(monkeypatch, client):
    _patch_txn(monkeypatch)
    db = FakeDB({"MLPipelineState": {"trigger_state": {"total_collected_eligible_outcomes": 650}}})
    _use_db(monkeypatch, db)
    called = []
    monkeypatch.setattr(adr, "_github_dispatch", lambda job_id, who: called.append(job_id))
    c = TestClient(client)
    r = c.post("/admin/ml/retrain-request")
    assert r.status_code == 200 and r.json()["job"]["status"] == "queued" and len(called) == 1
    r2 = c.post("/admin/ml/retrain-request")
    assert r2.status_code == 409 and len(called) == 1


def test_stale_job_does_not_block_and_dispatch_failure_is_recorded(monkeypatch, client):
    _patch_txn(monkeypatch)
    old = (datetime.now(timezone.utc) - timedelta(hours=5)).isoformat()
    db = FakeDB({"MLPipelineState": {
        "trigger_state": {"total_collected_eligible_outcomes": 650},
        "retrain_job": {"job_id": "old", "status": "running", "requested_at_utc": old}}})
    _use_db(monkeypatch, db)

    def fail(*_a):
        raise HTTPException(503, "Retraining runner is not configured")

    monkeypatch.setattr(adr, "_github_dispatch", fail)
    r = TestClient(client).post("/admin/ml/retrain-request")
    assert r.status_code == 503
    assert db.data["MLPipelineState"]["retrain_job"]["status"] == "failed"


def test_missing_github_token_gives_clear_503(monkeypatch):
    monkeypatch.delenv("GITHUB_DISPATCH_TOKEN", raising=False)
    with pytest.raises(HTTPException) as e:
        adr._github_dispatch("job", "admin")
    assert e.value.status_code == 503 and "GITHUB_DISPATCH_TOKEN" in e.value.detail


# ────────────────────────────── job runner ───────────────────────────────
def test_job_runner_keeps_champion_when_data_insufficient(monkeypatch):
    import training.real_data_collector as rdc
    import training.retrain_pipeline as rp
    from training.run_retrain_job import run_job

    db = FakeDB({"MLPipelineState": {"retrain_job": {"job_id": "j1", "status": "queued"}}})
    monkeypatch.setattr(rdc, "collect_and_sync_genuine_outcomes", lambda db: {"eligible_records_total": 40})
    trained = []
    monkeypatch.setattr(rp, "run_retraining_pipeline", lambda **k: trained.append(k))
    out = run_job(db, "j1", "https://github.com/run/1")
    assert out["status"] == "rejected_insufficient_data" and not trained
    assert db.data["MLPipelineState"]["retrain_job"]["status"] == "rejected_insufficient_data"


def test_job_runner_records_promotion_and_milestone(monkeypatch):
    import training.real_data_collector as rdc
    import training.retrain_pipeline as rp
    from training.run_retrain_job import run_job

    db = FakeDB({"MLPipelineState": {"retrain_job": {"job_id": "j2", "status": "queued"}}})
    monkeypatch.setattr(rdc, "collect_and_sync_genuine_outcomes", lambda db: {"eligible_records_total": 640})
    monkeypatch.setattr(rp, "run_retraining_pipeline",
                        lambda **k: {"status": "promoted", "candidate_version": "v002", "active_version": "v002"})
    out = run_job(db, "j2")
    st = db.data["MLPipelineState"]
    assert out["promoted"] is True and st["retrain_job"]["status"] == "completed"
    assert st["trigger_state"]["last_trained_at_outcome_count"] == 640


def test_job_runner_rejected_candidate_keeps_champion(monkeypatch):
    import training.real_data_collector as rdc
    import training.retrain_pipeline as rp
    from training.run_retrain_job import run_job

    db = FakeDB({"MLPipelineState": {"retrain_job": {"job_id": "j3", "status": "queued"}}})
    monkeypatch.setattr(rdc, "collect_and_sync_genuine_outcomes", lambda db: {"eligible_records_total": 900})
    monkeypatch.setattr(rp, "run_retraining_pipeline",
                        lambda **k: {"status": "rejected", "candidate_version": "v003", "active_version": "v001"})
    out = run_job(db, "j3")
    assert out["promoted"] is False and out["active_version"] == "v001"
    assert "champion stays active" in out["message"]
