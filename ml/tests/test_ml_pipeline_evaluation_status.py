"""
Targeted verification tests for Admin Panel AI Model Pipeline evaluation metrics,
dataset separation (synthetic vs genuine held-out), version registry updates,
missing-metric N/A handling, and genuine mature outcome filtering.
"""

from __future__ import annotations

import json
import shutil
from datetime import datetime, timezone
from pathlib import Path
from unittest.mock import MagicMock

from fastapi.testclient import TestClient

import api.main as api_main
from api.auth import verify_admin_token
from api.main import app
from config.retraining_config import RetrainingConfig
from models.artifact_store import (
    ACTIVE_META_PATH,
    ACTIVE_MODEL_PATH,
    ACTIVE_SCHEMA_PATH,
    ModelArtifactStore,
)
from training.real_data_collector import collect_and_sync_genuine_outcomes
from training.retrain_pipeline import (
    extract_model_evaluation_summary,
    get_pipeline_status_summary,
)
from tests.test_continuous_learning_pipeline import FakePipelineFirestore


def _isolated_store(tmp_path: Path, db: FakePipelineFirestore) -> ModelArtifactStore:
    models_dir = tmp_path / "models"
    models_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(ACTIVE_MODEL_PATH, models_dir / "broker_recommender.pkl")
    shutil.copy2(ACTIVE_SCHEMA_PATH, models_dir / "feature_schema.json")
    shutil.copy2(ACTIVE_META_PATH, models_dir / "model_metadata.json")
    store = ModelArtifactStore(db=db, models_dir=str(models_dir))
    store.ensure_baseline_registered(seed_cloud_if_missing=False)
    return store


def test_v001_synthetic_metrics_loaded_dynamically_and_real_stays_empty(tmp_path):
    db = FakePipelineFirestore()
    store = _isolated_store(tmp_path, db)

    with open(ACTIVE_META_PATH, "r", encoding="utf-8") as f:
        expected_meta = json.load(f)

    status = get_pipeline_status_summary(db=db, artifact_store=store)

    assert status["active_model_version"] == "v001"
    syn = status["synthetic_evaluation"]
    assert syn is not None
    assert syn["version_id"] == "v001"
    assert syn["is_synthetic_training_data"] is True
    assert syn["dataset_type"] == "synthetic"
    assert syn["is_active_model"] is True
    assert syn["has_metrics"] is True

    m = syn["metrics"]
    exp_eval = expected_meta["evaluation_metrics"]
    exp_rank = exp_eval["test"]["ranking_eligible_only"]
    assert m["roc_auc"] == exp_eval["roc_auc"]
    assert m["pr_auc"] == exp_eval["average_precision"]
    assert m["accuracy"] == exp_eval["accuracy"]
    assert m["precision"] == exp_eval["precision"]
    assert m["recall"] == exp_eval["recall"]
    assert m["f1"] == exp_eval["f1"]
    assert m["precision@1"] == exp_rank["precision@1"]
    assert m["ndcg@3"] == exp_rank["ndcg@3"]
    assert m["mrr"] == exp_rank["mrr"]
    assert m["map"] == exp_rank["map"]
    assert m["evaluated_request_groups"] == exp_rank["evaluated_request_groups"]
    assert syn["evaluated_records_count"] == 16306
    assert syn["evaluated_requests_count"] == 2500
    assert syn["classification_threshold"] == 0.5
    assert syn["evaluated_at_utc"] is not None
    # v001 metadata does not contain ndcg@1: must stay None (N/A in UI), never fabricated!
    assert m["ndcg@1"] is None

    # 5-fold GroupKFold CV stored cleanly with per-fold breakdown & mean +/- std
    cv = syn["cross_validation"]
    assert cv is not None
    assert cv["n_splits"] == 5
    assert cv["cv_requests"] == 10000
    assert cv["roc_auc_mean"] == expected_meta["cross_validation_5fold_groupkfold"]["roc_auc"]["mean"]
    assert cv["pr_auc_mean"] == expected_meta["cross_validation_5fold_groupkfold"]["average_precision"]["mean"]
    assert len(cv["folds"]) == 5

    # Version registry entry matches synthetic evaluation identically (no N/A gaps)
    v001_entry = status["versions"][0]
    assert v001_entry["version_id"] == "v001"
    assert v001_entry["unique_requests_total"] == 12500
    assert v001_entry["candidate_rows_total"] == 81126
    assert v001_entry["splits"]["train_requests"] == 8125
    assert v001_entry["splits"]["validation_requests"] == 1875
    assert v001_entry["splits"]["test_requests"] == 2500
    assert v001_entry["summary_metrics"]["roc_auc"] == m["roc_auc"]
    assert v001_entry["summary_metrics"]["pr_auc"] == m["pr_auc"]
    assert v001_entry["summary_metrics"]["f1"] == m["f1"]
    assert v001_entry["summary_metrics"]["precision@1"] == m["precision@1"]
    assert v001_entry["summary_metrics"]["ndcg@3"] == m["ndcg@3"]
    assert len(v001_entry["cross_validation_5fold_groupkfold"]["folds"]) == 5

    # Never substitute trained_at_utc for evaluated_at_utc when evaluation timestamp is absent
    no_eval_ts_summary = extract_model_evaluation_summary(
        {"artifact_version": "v999", "trained_at_utc": "2026-12-01T00:00:00+00:00"}
    )
    assert no_eval_ts_summary["trained_at_utc"] == "2026-12-01T00:00:00+00:00"
    assert no_eval_ts_summary["evaluated_at_utc"] is None

    # Held-out real evaluation must remain empty when no valid real candidate exists
    assert status["candidate_version"] is None
    assert status["candidate_decision"] is None
    assert status["candidate_evaluation_metrics"] == {}
    assert status["production_baseline_metrics"] == {}


def test_registry_merge_preserves_local_cv_folds_when_cloud_meta_partial(tmp_path):
    db = FakePipelineFirestore()
    store = _isolated_store(tmp_path, db)
    db._collections["MLModelRegistry"]["v001"] = {
        "version_id": "v001",
        "model_version": "2.0.0",
        "is_synthetic_training_data": True,
        "status": "active",
        "metadata": {
            "artifact_version": "v001",
            "evaluation_metrics": {"roc_auc": 0.9678},
            "cross_validation_5fold_groupkfold": {"roc_auc": {"mean": 0.9656, "std": 0.0013}},
        },
    }

    merged = store.get_version_metadata("v001")
    assert merged["evaluated_records_count"] == 16306
    assert len(merged["cross_validation_5fold_groupkfold"]["folds"]) == 5


def test_real_evaluation_rejects_misflagged_synthetic_metrics(tmp_path):
    db = FakePipelineFirestore()
    store = _isolated_store(tmp_path, db)
    db._collections["MLPipelineState"]["trigger_state"] = {
        "last_candidate_version": "v002",
        "last_candidate_decision": "approved",
        "last_evaluation_is_synthetic": True,
        "last_candidate_metrics": {"roc_auc": 0.99},
        "last_production_baseline_metrics": {"roc_auc": 0.96},
    }

    status = get_pipeline_status_summary(db=db, artifact_store=store)
    assert status["candidate_version"] is None
    assert status["candidate_evaluation_metrics"] == {}
    assert status["production_baseline_metrics"] == {}


def test_missing_metrics_return_none_for_na_display():
    summary = extract_model_evaluation_summary(
        {
            "artifact_version": "v009",
            "version": "2.9.0",
            "model_type": "RandomForestClassifier",
            "is_synthetic_training_data": True,
            "evaluation_metrics": {"roc_auc": 0.912},
        },
        version_id="v009",
    )
    assert summary["has_metrics"] is True
    assert summary["metrics"]["roc_auc"] == 0.912
    assert summary["metrics"]["pr_auc"] is None
    assert summary["metrics"]["precision"] is None
    assert summary["metrics"]["recall"] is None
    assert summary["metrics"]["f1"] is None
    assert summary["metrics"]["precision@1"] is None
    assert summary["metrics"]["ndcg@1"] is None


def test_new_model_version_registration_updates_status_automatically(tmp_path):
    db = FakePipelineFirestore()
    store = _isolated_store(tmp_path, db)

    # Register a new synthetic version v002 in Firestore MLModelRegistry and activate it
    db._collections["MLModelRegistry"]["v002"] = {
        "version_id": "v002",
        "model_version": "2.1.0",
        "model_type": "RandomForestClassifier",
        "dataset_version": "2.1.0",
        "dataset_source": "synthetic_simulation",
        "is_synthetic_training_data": True,
        "status": "active",
        "created_at_utc": "2026-12-14T10:00:00+00:00",
        "metadata": {
            "artifact_version": "v002",
            "version": "2.1.0",
            "model_type": "RandomForestClassifier",
            "is_synthetic_training_data": True,
            "dataset_source": "synthetic_simulation",
            "trained_at_utc": "2026-12-14T10:00:00+00:00",
            "evaluation_metrics": {
                "roc_auc": 0.9712,
                "pr_auc": 0.8811,
                "accuracy": 0.931,
                "precision": 0.81,
                "recall": 0.96,
                "f1": 0.8787,
                "precision@1": 0.892,
                "ndcg@1": 0.9105,
            },
        },
    }
    db._collections["MLPipelineState"]["active_model"] = {
        "active_version": "v002",
        "previous_version": "v001",
        "model_version": "2.1.0",
        "model_type": "RandomForestClassifier",
        "deployment_status": "deployed_active",
    }

    status = get_pipeline_status_summary(db=db, artifact_store=store)
    assert status["active_model_version"] == "v002"
    assert status["synthetic_evaluation"]["version_id"] == "v002"
    assert status["synthetic_evaluation"]["metrics"]["roc_auc"] == 0.9712
    assert status["synthetic_evaluation"]["metrics"]["ndcg@1"] == 0.9105
    assert status["versions"][0]["version_id"] == "v002"


def test_retraining_progress_excludes_pending_test_duplicate_shipper_cancelled_invalid():
    db = FakePipelineFirestore()
    base_ts = datetime(2026, 12, 1, tzinfo=timezone.utc).isoformat()

    # 1. Valid genuine completed order -> COUNTED
    db._collections["Orders"]["ord_valid_1"] = {
        "order_id": "ord_valid_1",
        "broker_id": "brk_real_1",
        "vehicle_type": "Truck",
        "status": "completed",
        "created_at": base_ts,
    }
    # 2. Duplicate of ord_valid_1 under another doc key -> NOT double counted
    db._collections["Orders"]["ord_valid_1_dup"] = dict(db._collections["Orders"]["ord_valid_1"])
    # 3. Pending order -> EXCLUDED
    db._collections["Orders"]["ord_pending"] = {
        "order_id": "ord_pending",
        "broker_id": "brk_real_1",
        "vehicle_type": "Truck",
        "status": "pending",
    }
    # 4. Test order -> EXCLUDED
    db._collections["Orders"]["ord_test_flag"] = {
        "order_id": "ord_test_flag",
        "broker_id": "brk_real_1",
        "vehicle_type": "Truck",
        "status": "completed",
        "is_test": True,
    }
    db._collections["Orders"]["test_ord_prefix"] = {
        "order_id": "test_ord_prefix",
        "broker_id": "brk_real_1",
        "vehicle_type": "Truck",
        "status": "completed",
    }
    # 5. Shipper-cancelled order -> EXCLUDED
    db._collections["Orders"]["ord_shipper_cancel"] = {
        "order_id": "ord_shipper_cancel",
        "broker_id": "brk_real_1",
        "vehicle_type": "Truck",
        "status": "cancelled",
        "cancelled_by": "shipper",
    }
    # 6. Synthetic order -> EXCLUDED
    db._collections["Orders"]["syn_ord_1"] = {
        "order_id": "syn_ord_1",
        "broker_id": "syn_brk_1",
        "vehicle_type": "Truck",
        "status": "completed",
        "is_synthetic": True,
    }
    # 7. Invalid order (missing vehicle_type) -> EXCLUDED
    db._collections["Orders"]["ord_invalid"] = {
        "order_id": "ord_invalid",
        "broker_id": "brk_real_1",
        "status": "completed",
    }

    cfg = RetrainingConfig(retrain_threshold_new_outcomes=10)
    sync_out = collect_and_sync_genuine_outcomes(db, config=cfg)

    assert sync_out["newly_collected_count"] == 1
    assert sync_out["new_eligible_since_last_train"] == 1
    assert sync_out["records_remaining_before_retrain"] == 9
    assert sync_out["duplicates_skipped"] >= 1

    status = get_pipeline_status_summary(db=db, config=cfg)
    assert status["new_eligible_records_collected"] == 1
    assert status["records_required_before_next_training"] == 9
    assert status["progress_percentage"] == 10.0
    assert status["last_sync_at_utc"] is not None


def test_admin_ml_status_endpoint_exposes_synthetic_and_preserves_real_na():
    client = TestClient(app)
    fake_db = FakePipelineFirestore()
    app.dependency_overrides[verify_admin_token] = lambda: {
        "uid": "admin_eval_test",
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
        body = resp.json()
        assert body["active_model_version"] == "v001"
        assert body["synthetic_evaluation"]["dataset_type"] == "synthetic"
        assert body["synthetic_evaluation"]["metrics"]["roc_auc"] > 0.9
        assert body["synthetic_evaluation"]["metrics"]["ndcg@1"] is None
        assert body["candidate_evaluation_metrics"] == {}
        assert body["production_baseline_metrics"] == {}
        assert "progress_percentage" in body
        assert "active_model_details" in body
    finally:
        app.dependency_overrides.clear()
        api_main.repository = orig_repo
