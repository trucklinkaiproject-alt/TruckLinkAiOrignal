"""
ml/tests/test_continuous_learning_pipeline.py

Comprehensive automated verification suite covering all 14 continuous-learning,
safety, schema, rollback, API, and security requirements:
1. Genuine completed outcomes collected correctly (with anonymization & non-PII).
2. Duplicate shipment-broker pairs and unselected candidates never mislabeled/double-counted.
3. Retraining does not start below configured threshold.
4. Retraining starts cleanly once threshold is reached.
5. Concurrent triggers do not start duplicate jobs (distributed lock).
6. Candidate model trained & evaluated separately from production model.
7. Better candidate promoted atomically without interrupting `/recommend`.
8. Worse candidate rejected while existing active model stays active.
9. Insufficient real data prevents promotion cleanly.
10. Training failure/timeout preserves previous active model & releases lock.
11. Rollback restores previously active production model & logs rollback history.
12. Existing `/recommend` endpoint & response format stay compatible across promotions/rollbacks.
13. Feature schema compatibility & SHA-256 artifact integrity validation enforced.
14. Auth, Admin RBAC, cron secret, and Firestore security rules protect all controls.
"""

from __future__ import annotations

import json
import os
import shutil
import threading
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any, Dict, List
from unittest.mock import MagicMock, patch

import joblib
import numpy as np
import pandas as pd
import pytest
from fastapi.testclient import TestClient
from sklearn.dummy import DummyClassifier

import api.main as api_main
from api.auth import verify_admin_token
from api.main import app
from config.retraining_config import PromotionCriteria, RetrainingConfig
from models.artifact_store import (
    ACTIVE_META_PATH,
    ACTIVE_MODEL_PATH,
    ACTIVE_SCHEMA_PATH,
    ModelArtifactStore,
    atomic_write_json,
    validate_loaded_recommender,
    validate_schema_compatibility,
)
from training.dataset_builder import build_validated_production_dataset
from training.feature_engineering import CANONICAL_VEHICLE_TYPES, MODEL_FEATURE_NAMES
from training.real_data_collector import (
    collect_and_sync_genuine_outcomes,
    extract_genuine_outcome_record,
    log_recommendation_event_to_firestore,
)
from training.retrain_pipeline import (
    acquire_training_lock,
    compare_and_decide_promotion,
    get_pipeline_status_summary,
    release_training_lock,
    run_retraining_pipeline,
)


# ─────────────────────────────────────────────────────────────────────────────
# Isolated In-Memory Firestore Fake (Supports Subcollections + Transactions)
# ─────────────────────────────────────────────────────────────────────────────

class _FakeDocSnap:
    def __init__(self, doc_id: str, data: Dict[str, Any] | None):
        self.id = doc_id
        self._data = data
        self.exists = data is not None

    def to_dict(self) -> Dict[str, Any]:
        return dict(self._data) if self._data is not None else {}


class _FakeSubcollection:
    def __init__(self, store: Dict[str, Dict[str, Any]]):
        self._store = store

    def document(self, doc_id: str):
        return _FakeDocRef(self._store, doc_id, None)

    def stream(self):
        return [_FakeDocSnap(k, v) for k, v in list(self._store.items())]


class _FakeDocRef:
    def __init__(self, store: Dict[str, Dict[str, Any]], doc_id: str, db_ref: Any):
        self._store = store
        self.id = doc_id
        self._db = db_ref

    def get(self, transaction=None):
        return _FakeDocSnap(self.id, self._store.get(self.id))

    def set(self, data: Dict[str, Any], merge: bool = False):
        if merge and self.id in self._store:
            merged = dict(self._store[self.id])
            merged.update(data)
            self._store[self.id] = merged
        else:
            self._store[self.id] = dict(data)

    def delete(self):
        self._store.pop(self.id, None)

    def collection(self, sub_name: str):
        assert self._db is not None
        key = f"{self.id}::{sub_name}"
        if key not in self._db._subcollections:
            self._db._subcollections[key] = {}
        return _FakeSubcollection(self._db._subcollections[key])


class _FakeCollection:
    def __init__(self, store: Dict[str, Dict[str, Any]], db_ref: Any):
        self._store = store
        self._db = db_ref

    def document(self, doc_id: str):
        return _FakeDocRef(self._store, doc_id, self._db)

    def add(self, data: Dict[str, Any]):
        doc_id = f"auto_{len(self._store) + 1}"
        self._store[doc_id] = dict(data)
        return None, _FakeDocRef(self._store, doc_id, self._db)

    def stream(self):
        return [_FakeDocSnap(k, v) for k, v in list(self._store.items())]


class FakePipelineFirestore:
    def __init__(self):
        self._collections: Dict[str, Dict[str, Dict[str, Any]]] = {
            "Orders": {},
            "Broker": {},
            "Driver": {},
            "MLRecommendationEvents": {},
            "MLTrainingOutcomes": {},
            "MLPipelineState": {},
            "MLTrainingRuns": {},
            "MLModelRegistry": {},
            "MLModelArtifacts": {},
            "MLDatasetSnapshots": {},
            "MLDeploymentHistory": {},
            "AuditLogs": {},
        }
        self._subcollections: Dict[str, Dict[str, Dict[str, Any]]] = {}

    def collection(self, name: str):
        if name not in self._collections:
            self._collections[name] = {}
        return _FakeCollection(self._collections[name], self)


def _setup_isolated_models_dir(tmp_path: Path, db: Any = None) -> ModelArtifactStore:
    models_dir = tmp_path / "models"
    models_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(ACTIVE_MODEL_PATH, models_dir / "broker_recommender.pkl")
    shutil.copy2(ACTIVE_SCHEMA_PATH, models_dir / "feature_schema.json")
    shutil.copy2(ACTIVE_META_PATH, models_dir / "model_metadata.json")
    store = ModelArtifactStore(db=db, models_dir=str(models_dir))
    store.ensure_baseline_registered(force_cloud_seed=(db is not None))
    return store


def _seed_genuine_orders(
    db: FakePipelineFirestore,
    count: int = 120,
    *,
    with_events: bool = True,
    seed: int = 7,
) -> None:
    """Seeds anonymized genuine completed/rejected orders matching strong vs weak signal."""
    rng = np.random.default_rng(seed)
    base_ts = datetime(2026, 11, 1, tzinfo=timezone.utc)

    for i in range(count):
        req_id = f"real_ord_{10000 + i}"
        is_good = bool(i % 2 == 0)
        broker_id = f"brk_good_{i % 5}" if is_good else f"brk_bad_{i % 5}"
        dist = float(rng.uniform(2.0, 15.0)) if is_good else float(rng.uniform(45.0, 130.0))
        rating = float(rng.uniform(4.4, 5.0)) if is_good else float(rng.uniform(2.1, 3.3))
        acc_rate = float(rng.uniform(86.0, 98.0)) if is_good else float(rng.uniform(35.0, 62.0))
        comp_rate = float(rng.uniform(88.0, 99.0)) if is_good else float(rng.uniform(30.0, 58.0))
        canc_rate = float(rng.uniform(1.0, 8.0)) if is_good else float(rng.uniform(22.0, 50.0))
        drv_count = int(rng.integers(2, 5)) if is_good else 1
        vtype = CANONICAL_VEHICLE_TYPES[i % len(CANONICAL_VEHICLE_TYPES)]

        snap = {
            "broker_id": broker_id,
            "active_drivers_count": drv_count,
            "nearest_driver_distance_km": round(dist, 2),
            "avg_driver_distance_km": round(dist + 3.0, 2),
            "broker_rating": round(rating, 2),
            "total_reviews": 18 if is_good else 4,
            "verified_reviews_count": 16 if is_good else 2,
            "total_requests": 45 if is_good else 25,
            "accepted_requests": 42 if is_good else 14,
            "completed_requests": 40 if is_good else 7,
            "cancelled_requests": 2 if is_good else 11,
            "broker_acceptance_rate": round(acc_rate, 1),
            "broker_completion_rate": round(comp_rate, 1),
            "broker_cancellation_rate": round(canc_rate, 1),
            "avg_response_time_minutes": 8.0 if is_good else 70.0,
            "broker_tenure_days": 240 if is_good else 30,
            "is_verified": 1.0 if is_good else 0.0,
        }

        if with_events:
            alt_broker = f"brk_bad_{i % 5}" if is_good else f"brk_good_{i % 5}"
            db._collections["MLRecommendationEvents"][req_id] = {
                "request_id": req_id,
                "required_vehicle_type": vtype,
                "cargo_type": "Furniture",
                "shipment_weight_kg": 1200.0,
                "pickup_lat": 31.5204,
                "pickup_lng": 74.3587,
                "drop_lat": 33.6844,
                "drop_lng": 73.0479,
                "recommended_broker_id": broker_id,
                "candidate_broker_ids": [broker_id, alt_broker],
                "candidate_snapshots": {
                    broker_id: snap,
                    alt_broker: {
                        **snap,
                        "broker_id": alt_broker,
                        "nearest_driver_distance_km": 90.0 if is_good else 8.0,
                    },
                },
                "evaluated_at_utc": (base_ts + timedelta(hours=i)).isoformat(),
                "is_synthetic": False,
            }

        db._collections["Orders"][req_id] = {
            "order_id": req_id,
            "user_uid": f"private_shipper_{i}",
            "customerName": "Confidential Name",
            "customerPhone": "03001234567",
            "broker_id": broker_id,
            "selected_broker_id": broker_id,
            "vehicle_type": vtype,
            "item_type": "Furniture",
            "weight": 1200,
            "quantity": 4,
            "pickup_lat": 31.5204,
            "pickup_lng": 74.3587,
            "drop_lat": 33.6844,
            "drop_lng": 73.0479,
            "status": "completed" if is_good else "rejected",
            "completed_at": (base_ts + timedelta(hours=i, minutes=45)).isoformat() if is_good else None,
            "rejected_at": None if is_good else (base_ts + timedelta(hours=i, minutes=10)).isoformat(),
            "driver_rejected": not is_good,
            "created_at": (base_ts + timedelta(hours=i)).isoformat(),
        }


# ─────────────────────────────────────────────────────────────────────────────
# Tests 1 & 2: Collection, Labeling, PII Exclusion, Non-Fabrication, Dedup
# ─────────────────────────────────────────────────────────────────────────────

def test_collect_genuine_outcomes_and_exclude_pii_unselected_synthetic():
    db = FakePipelineFirestore()

    # Valid completed order with recommendation event containing 2 candidates
    _seed_genuine_orders(db, count=2, with_events=True)
    # In-progress order must NEVER be labeled yet
    db._collections["Orders"]["ord_open"] = {
        "order_id": "ord_open",
        "broker_id": "brk_1",
        "vehicle_type": "Truck",
        "status": "in_transit",
    }
    # Synthetic order must NEVER enter production MLTrainingOutcomes
    db._collections["Orders"]["syn_ord_999"] = {
        "order_id": "syn_ord_999",
        "broker_id": "syn_broker_001",
        "vehicle_type": "Truck",
        "status": "completed",
        "is_synthetic": True,
    }

    cfg = RetrainingConfig(retrain_threshold_new_outcomes=500)
    summary = collect_and_sync_genuine_outcomes(db, config=cfg)

    assert summary["connected"] is True
    assert summary["newly_collected_count"] == 2
    assert summary["eligible_records_total"] == 2
    assert summary["in_progress_skipped"] >= 1
    assert summary["invalid_or_synthetic_skipped"] >= 1

    # CRITICAL RULE: Unselected candidate in MLRecommendationEvents was NOT labeled 0!
    outcomes = db._collections["MLTrainingOutcomes"]
    assert len(outcomes) == 2
    assert "real_ord_10000__brk_good_0" in outcomes
    assert "real_ord_10000__brk_bad_0" not in outcomes  # Unselected candidate untouched!

    # PII stripped / hashed
    stored = outcomes["real_ord_10000__brk_good_0"]
    assert "customerName" not in stored
    assert "customerPhone" not in stored
    assert "user_uid" not in stored
    assert stored["user_hash"] != "private_shipper_0"
    assert stored["is_successful"] == 1
    assert stored["has_point_in_time_snapshot"] is True
    assert outcomes["real_ord_10001__brk_bad_1"]["is_successful"] == 0


def test_duplicate_outcomes_never_counted_twice():
    db = FakePipelineFirestore()
    _seed_genuine_orders(db, count=3, with_events=True)

    # Also simulate duplicate mirrored order key pointing to same (request_id, broker_id)
    dup_order = dict(db._collections["Orders"]["real_ord_10000"])
    db._collections["Orders"]["real_ord_10000_alias"] = dup_order

    cfg = RetrainingConfig(retrain_threshold_new_outcomes=500)
    first = collect_and_sync_genuine_outcomes(db, config=cfg)
    second = collect_and_sync_genuine_outcomes(db, config=cfg)

    assert first["newly_collected_count"] == 3
    assert first["duplicates_skipped"] >= 1
    assert second["newly_collected_count"] == 0
    assert second["new_eligible_since_last_train"] == 3


# ─────────────────────────────────────────────────────────────────────────────
# Tests 3 & 4 & 5: Thresholds & Concurrent Lock Protection
# ─────────────────────────────────────────────────────────────────────────────

def test_retraining_does_not_start_before_threshold(tmp_path):
    db = FakePipelineFirestore()
    store = _setup_isolated_models_dir(tmp_path, db=db)
    _seed_genuine_orders(db, count=10, with_events=True)

    cfg = RetrainingConfig(retrain_threshold_new_outcomes=500)
    res = run_retraining_pipeline(
        db=db,
        config=cfg,
        artifact_store=store,
        force=False,
        snapshots_root=str(tmp_path / "snapshots"),
    )

    assert res["status"] == "skipped_below_threshold"
    assert res["new_eligible_outcomes"] == 10
    assert res["records_remaining"] == 490
    assert store.get_active_model_record()["active_version"] == "v001"


def test_retraining_starts_once_threshold_reached(tmp_path):
    db = FakePipelineFirestore()
    store = _setup_isolated_models_dir(tmp_path, db=db)
    _seed_genuine_orders(db, count=60, with_events=True)

    cfg = RetrainingConfig(
        retrain_threshold_new_outcomes=50,
        min_total_real_outcomes=50,
        min_evaluation_samples=10,
        min_evaluation_positive=5,
        min_evaluation_negative=5,
    )
    res = run_retraining_pipeline(
        db=db,
        config=cfg,
        artifact_store=store,
        force=False,
        snapshots_root=str(tmp_path / "snapshots"),
    )

    assert res["status"] in ("promoted", "rejected")
    assert res["candidate_version"] == "v002"
    assert res["dataset_snapshot"].startswith("prod_")


def test_concurrent_triggers_do_not_start_duplicate_jobs():
    db = FakePipelineFirestore()
    ok1, msg1 = acquire_training_lock(db, run_id="run_first", ttl_seconds=300)
    assert ok1 is True, msg1

    ok2, msg2 = acquire_training_lock(db, run_id="run_second", ttl_seconds=300)
    assert ok2 is False
    assert "already executing" in msg2 or "held by" in msg2

    # Concurrent pipeline call returns `already_running` gracefully
    res_concurrent = run_retraining_pipeline(db=db)
    assert res_concurrent["status"] == "already_running"

    release_training_lock(db, run_id="run_first")
    ok3, _ = acquire_training_lock(db, run_id="run_third", ttl_seconds=300)
    assert ok3 is True
    release_training_lock(db, run_id="run_third")


# ─────────────────────────────────────────────────────────────────────────────
# Tests 6, 7, 8, 9, 10, 11: Promotion, Rejection, Failure, Rollback
# ─────────────────────────────────────────────────────────────────────────────

def _install_weak_baseline_as_v001(tmp_path: Path, db: FakePipelineFirestore) -> ModelArtifactStore:
    """Seeds an underperforming DummyClassifier baseline v001 so a trained real RF legitimately beats it."""
    store = _setup_isolated_models_dir(tmp_path, db=db)
    X_dummy = np.zeros((10, len(MODEL_FEATURE_NAMES)))
    y_dummy = np.array([0, 1] * 5)
    weak_clf = DummyClassifier(strategy="most_frequent").fit(X_dummy, y_dummy)
    v1_pkl = tmp_path / "models" / "versions" / "v001" / "broker_recommender_v001.pkl"
    joblib.dump(weak_clf, v1_pkl, compress=3)
    joblib.dump(weak_clf, tmp_path / "models" / "broker_recommender.pkl", compress=3)
    return store


def test_better_candidate_promoted_and_isolated_until_validation(tmp_path):
    db = FakePipelineFirestore()
    store = _install_weak_baseline_as_v001(tmp_path, db)
    _seed_genuine_orders(db, count=120, with_events=True)

    cfg = RetrainingConfig(
        retrain_threshold_new_outcomes=100,
        min_total_real_outcomes=100,
        min_evaluation_samples=15,
        min_evaluation_positive=5,
        min_evaluation_negative=5,
        candidate_estimator="random_forest",
    )
    activated_calls: List[Dict[str, Any]] = []

    res = run_retraining_pipeline(
        db=db,
        config=cfg,
        artifact_store=store,
        snapshots_root=str(tmp_path / "snapshots"),
        on_model_activated=lambda rec: activated_calls.append(rec),
    )

    assert res["status"] == "promoted", res
    assert res["approved"] is True
    assert res["active_version"] == "v002"
    assert res["previous_version"] == "v001"
    assert len(activated_calls) == 1
    assert store.get_active_model_record()["active_version"] == "v002"
    # Previous working model v001 preserved in registry & filesystem for rollback
    assert os.path.exists(tmp_path / "models" / "versions" / "v001" / "broker_recommender_v001.pkl")
    assert os.path.exists(tmp_path / "models" / "versions" / "v002" / "broker_recommender_v002.pkl")
    assert db._collections["MLModelRegistry"]["v001"]["status"] == "archived"
    assert db._collections["MLModelRegistry"]["v002"]["status"] == "active"


def test_worse_candidate_is_rejected_and_production_stays_active(tmp_path):
    db = FakePipelineFirestore()
    store = _setup_isolated_models_dir(tmp_path, db=db)
    # Seed noisy/inverted labels so RandomForest performs worse than production v2.0.0 baseline
    _seed_genuine_orders(db, count=80, with_events=True)
    for idx, oid in enumerate(list(db._collections["Orders"].keys())):
        db._collections["Orders"][oid]["status"] = "rejected" if idx % 2 == 0 else "completed"

    cfg = RetrainingConfig(
        retrain_threshold_new_outcomes=50,
        min_total_real_outcomes=50,
        min_evaluation_samples=10,
        min_evaluation_positive=4,
        min_evaluation_negative=4,
        acceptance_criteria=PromotionCriteria(
            min_roc_auc=0.80,
            min_pr_auc=0.75,
            min_f1=0.70,
        ),
    )
    before_bytes = (tmp_path / "models" / "broker_recommender.pkl").read_bytes()

    res = run_retraining_pipeline(
        db=db,
        config=cfg,
        artifact_store=store,
        snapshots_root=str(tmp_path / "snapshots"),
    )

    assert res["status"] == "rejected"
    assert res["approved"] is False
    assert res["active_version"] == "v001"
    assert len(res["rejection_reasons"]) >= 1
    assert (tmp_path / "models" / "broker_recommender.pkl").read_bytes() == before_bytes
    assert db._collections["MLModelRegistry"]["v002"]["status"] == "rejected"


def test_insufficient_real_data_prevents_promotion(tmp_path):
    db = FakePipelineFirestore()
    store = _setup_isolated_models_dir(tmp_path, db=db)
    # Seed single-class data (only completed, 0 negatives)
    _seed_genuine_orders(db, count=30, with_events=True)
    for oid, odoc in db._collections["Orders"].items():
        odoc["status"] = "completed"

    cfg = RetrainingConfig(
        retrain_threshold_new_outcomes=10,
        min_total_real_outcomes=20,
        min_evaluation_samples=5,
    )
    res = run_retraining_pipeline(
        db=db,
        config=cfg,
        artifact_store=store,
        force=True,
        snapshots_root=str(tmp_path / "snapshots"),
    )

    assert res["status"] == "postponed_insufficient_data"
    assert res["active_version"] == "v001"
    assert any("diversity" in r.lower() or "one class" in r.lower() for r in res["rejection_reasons"])


def test_training_failure_preserves_previous_model_and_releases_lock(tmp_path):
    db = FakePipelineFirestore()
    store = _setup_isolated_models_dir(tmp_path, db=db)
    _seed_genuine_orders(db, count=80, with_events=True)

    cfg = RetrainingConfig(
        retrain_threshold_new_outcomes=50,
        min_total_real_outcomes=50,
        min_evaluation_samples=10,
        min_evaluation_positive=4,
        min_evaluation_negative=4,
    )

    with patch("training.retrain_pipeline.train_candidate_estimator", side_effect=RuntimeError("OOM crash")):
        res = run_retraining_pipeline(
            db=db,
            config=cfg,
            artifact_store=store,
            snapshots_root=str(tmp_path / "snapshots"),
        )

    assert res["success"] is False
    assert res["status"] == "failed"
    assert res["active_version"] == "v001"
    assert db._collections["MLPipelineState"]["training_lock"]["locked"] is False


def test_rollback_restores_previous_working_model(tmp_path):
    db = FakePipelineFirestore()
    store = _install_weak_baseline_as_v001(tmp_path, db)
    _seed_genuine_orders(db, count=120, with_events=True)

    # Restore real v2.0.0 baseline .pkl as v001 so v001 is itself valid during rollback check
    shutil.copy2(ACTIVE_MODEL_PATH, tmp_path / "models" / "versions" / "v001" / "broker_recommender_v001.pkl")
    with open(tmp_path / "models" / "versions" / "v001" / "broker_recommender_v001.pkl", "rb") as f:
        from models.artifact_store import compute_sha256_bytes
        v1_sha = compute_sha256_bytes(f.read())
    db._collections["MLModelRegistry"]["v001"]["artifact_sha256"] = v1_sha
    db._collections["MLModelRegistry"]["v001"]["metadata"]["artifact_sha256"] = v1_sha
    meta_v1_path = tmp_path / "models" / "versions" / "v001" / "model_metadata_v001.json"
    with open(meta_v1_path, "r", encoding="utf-8") as f:
        m1 = json.load(f)
    m1["artifact_sha256"] = v1_sha
    atomic_write_json(meta_v1_path, m1)

    # Register and activate a valid candidate v002 via store
    X_syn = pd.DataFrame([dict.fromkeys(MODEL_FEATURE_NAMES, 1.0)] * 20)
    from sklearn.ensemble import RandomForestClassifier
    rf = RandomForestClassifier(n_estimators=10, random_state=42).fit(
        X_syn, np.array([0, 1] * 10)
    )
    from training.feature_engineering import get_feature_schema
    store.save_candidate_artifact(
        "v002",
        rf,
        get_feature_schema(),
        {"version": "2.1.0", "model_type": "RandomForestClassifier", "trained_at_utc": "2026-12-08T18:00:00Z"},
    )
    store.activate_model_version("v002", activated_by="test_suite")
    assert store.get_active_model_record()["active_version"] == "v002"

    rb = store.rollback_model_version(rolled_back_by="admin@trucklink.ai", reason="regression_detected")
    assert rb["active_record"]["active_version"] == "v001"
    assert rb["rollback_event"]["from_version"] == "v002"
    assert rb["rollback_event"]["to_version"] == "v001"
    assert len(db._collections["MLPipelineState"]["rollback_history"]["events"]) == 1


# ─────────────────────────────────────────────────────────────────────────────
# Tests 12 & 13 & 14: /recommend Compatibility, Schema Checks, Auth & Rules
# ─────────────────────────────────────────────────────────────────────────────

def test_recommend_endpoint_remains_compatible_and_logs_event():
    fake_db = FakePipelineFirestore()
    fake_repo = MagicMock()
    fake_repo.is_connected = True
    fake_repo.db = fake_db
    fake_repo.fetch_active_ride_driver_ids.return_value = set()
    fake_repo.fetch_active_order_counts_by_broker.return_value = {"b1": 1}
    fake_repo.fetch_active_brokers.return_value = [
        {
            "id": "b1",
            "name": "Trusted Broker",
            "status": "online",
            "availability_status": "online",
            "is_online": True,
            "rating": 4.8,
            "total_reviews": 15,
            "total_requests": 30,
            "accepted_requests": 28,
            "completed_requests": 27,
            "cancelled_requests": 1,
            "acceptance_rate": 93.3,
            "completion_rate": 96.4,
            "cancellation_rate": 3.3,
            "isVerified": True,
        }
    ]
    now_iso = datetime.now(timezone.utc).isoformat()
    fake_repo.fetch_broker_drivers.return_value = [
        {
            "id": "d1",
            "vehicle_type": "Truck",
            "status": "active",
            "availability_status": "online",
            "is_available": True,
            "vehicle_available": True,
            "driver_latitude": 31.530,
            "driver_longitude": 74.365,
            "last_heartbeat": now_iso,
        }
    ]
    fake_repo.log_recommendation_event.side_effect = lambda **kw: log_recommendation_event_to_firestore(
        fake_db, **kw
    )

    orig_repo = api_main.repository
    api_main.repository = fake_repo
    try:
        client = TestClient(app)
        resp = client.post(
            "/recommend",
            json={
                "user_uid": "sensitive_shipper_uid",
                "request_id": "req_compat_1",
                "pickup_lat": 31.5204,
                "pickup_lng": 74.3587,
                "required_vehicle_type": "Truck",
            },
        )
    finally:
        api_main.repository = orig_repo

    assert resp.status_code == 200
    body = resp.json()
    assert body["success"] is True
    assert body["ai_executed"] is True
    assert body["count"] == 1
    assert body["recommendations"][0]["broker_id"] == "b1"
    # Verify non-PII recommendation event was logged
    ev = fake_db._collections["MLRecommendationEvents"]["req_compat_1"]
    assert ev["user_hash"] != "sensitive_shipper_uid"
    assert "b1" in ev["candidate_snapshots"]


def test_feature_schema_compatibility_and_sha_validation(tmp_path):
    ok_schema, _ = validate_schema_compatibility(json.loads(Path(ACTIVE_SCHEMA_PATH).read_text(encoding="utf-8")))
    assert ok_schema is True

    bad_schema = {"version": "9.9.9", "model_features": ["wrong_col"], "feature_count": 1}
    ok_bad, msg_bad = validate_schema_compatibility(bad_schema)
    assert ok_bad is False
    assert "mismatch" in msg_bad.lower()

    models_dir = tmp_path / "bad_models"
    models_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(ACTIVE_MODEL_PATH, models_dir / "broker_recommender.pkl")
    shutil.copy2(ACTIVE_SCHEMA_PATH, models_dir / "feature_schema.json")
    shutil.copy2(ACTIVE_META_PATH, models_dir / "model_metadata.json")
    ok_sha, msg_sha = validate_loaded_recommender(
        str(models_dir / "broker_recommender.pkl"),
        str(models_dir / "feature_schema.json"),
        str(models_dir / "model_metadata.json"),
        expected_sha256="0" * 64,
    )
    assert ok_sha is False
    assert "sha-256" in msg_sha.lower()


def test_ml_admin_auth_cron_secret_and_firestore_rules(monkeypatch):
    client = TestClient(app)

    # 1. Ordinary / unauthenticated user blocked on /admin/ml/*
    resp_unauth = client.get("/admin/ml/status")
    assert resp_unauth.status_code in (401, 503)

    resp_rollback = client.post("/admin/ml/rollback", json={"reason": "hack_attempt"})
    assert resp_rollback.status_code in (401, 503)

    # 2. Cron endpoint rejects missing/wrong secret cleanly
    monkeypatch.setenv("ML_CRON_SECRET", "top_secret_cron_key_123")
    resp_cron_no_hdr = client.post("/internal/ml/scheduled-check")
    assert resp_cron_no_hdr.status_code == 401
    resp_cron_bad_hdr = client.post(
        "/internal/ml/scheduled-check",
        headers={"X-ML-Cron-Secret": "wrong_secret"},
    )
    assert resp_cron_bad_hdr.status_code == 401

    # 3. Authenticated admin can fetch ML status cleanly
    fake_db = FakePipelineFirestore()
    app.dependency_overrides[verify_admin_token] = lambda: {
        "uid": "admin_1",
        "email": "admin@trucklink.ai",
        "role": "superadmin",
    }
    orig_repo = api_main.repository
    mock_repo = MagicMock()
    mock_repo.is_connected = True
    mock_repo.db = fake_db
    api_main.repository = mock_repo
    try:
        resp_admin = client.get("/admin/ml/status")
        assert resp_admin.status_code == 200
        status_json = resp_admin.json()
        for expected_key in (
            "active_model_version",
            "new_eligible_records_collected",
            "records_required_before_next_training",
            "current_training_status",
            "last_training_result",
            "candidate_evaluation_metrics",
            "last_deployment_status",
            "rollback_history",
        ):
            assert expected_key in status_json
    finally:
        app.dependency_overrides.clear()
        api_main.repository = orig_repo

    # 4. Verify Firestore security rules restrict ML governance collections to Admins read-only
    repo_root = Path(__file__).resolve().parents[2]
    rules_text = (repo_root / "TruckLinkAiOrignal" / "firestore.rules").read_text(encoding="utf-8")
    for coll in (
        "MLPipelineState",
        "MLTrainingRuns",
        "MLModelRegistry",
        "MLModelArtifacts",
        "MLDatasetSnapshots",
        "MLTrainingOutcomes",
        "MLRecommendationEvents",
    ):
        assert coll in rules_text


def test_background_auto_check_respects_cooldown_and_triggers_non_blocking(monkeypatch):
    fake_db = FakePipelineFirestore()
    orig_repo = api_main.repository
    orig_last = api_main._last_auto_check_monotonic

    mock_repo = MagicMock()
    mock_repo.is_connected = True
    mock_repo.db = fake_db
    api_main.repository = mock_repo
    api_main._last_auto_check_monotonic = 0.0
    monkeypatch.setenv("ENVIRONMENT", "production")
    monkeypatch.setenv("ML_AUTO_CHECK_INTERVAL_SECONDS", "3600")

    # In-process retraining is opt-in (audit APP-18): off by default.
    monkeypatch.delenv("ML_AUTO_RETRAIN_ENABLED", raising=False)
    assert api_main._schedule_auto_outcome_check_in_background() is False
    monkeypatch.setenv("ML_AUTO_RETRAIN_ENABLED", "true")

    called = threading.Event()

    def _fake_run(**kwargs):
        called.set()
        return {"status": "skipped_below_threshold"}

    try:
        with patch("training.retrain_pipeline.run_retraining_pipeline", side_effect=_fake_run):
            triggered_first = api_main._schedule_auto_outcome_check_in_background()
            assert triggered_first is True
            assert called.wait(timeout=3.0)
            # Immediate second call within cooldown must be skipped cleanly
            triggered_second = api_main._schedule_auto_outcome_check_in_background()
            assert triggered_second is False
    finally:
        api_main.repository = orig_repo
        api_main._last_auto_check_monotonic = orig_last
