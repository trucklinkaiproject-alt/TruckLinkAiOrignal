"""
ml/training/evaluate_model.py

Validates that the saved TruckLink AI v2.0.0 model artifact loads cleanly,
matches feature_schema.json (44 features), computes held-out synthetic test
classification & ranking metrics + 5-fold GroupKFold per-fold CV results,
and optionally persists enriched evaluation metadata without altering `.pkl`.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
from datetime import datetime, timezone
from typing import Any, Dict

import joblib
import pandas as pd
from sklearn.ensemble import HistGradientBoostingClassifier
from sklearn.model_selection import GroupShuffleSplit

ML_ROOT = os.path.dirname(os.path.dirname(__file__))
if ML_ROOT not in sys.path:
    sys.path.insert(0, ML_ROOT)

from training.feature_engineering import MODEL_FEATURE_NAMES, build_feature_matrix
from training.train_model import compute_full_evaluation, run_cross_validation

MODEL_PATH = os.path.join(ML_ROOT, "models", "broker_recommender.pkl")
SCHEMA_PATH = os.path.join(ML_ROOT, "models", "feature_schema.json")
META_PATH = os.path.join(ML_ROOT, "models", "model_metadata.json")
V001_META_PATH = os.path.join(ML_ROOT, "models", "versions", "v001", "model_metadata_v001.json")
DATA_PATH = os.path.join(ML_ROOT, "data", "history.csv")
REPORT_OUT_PATH = os.path.join(ML_ROOT, "reports", "synthetic_evaluation_v001.json")


def _sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            chunk = f.read(65536)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def _build_v001_monotonic_constraints() -> list[int]:
    pos_mono = {
        "active_drivers_count", "availability_score", "distance_score",
        "broker_rating", "total_reviews", "verified_reviews_count", "completed_requests",
        "broker_acceptance_rate", "broker_completion_rate",
        "rating_score", "completion_score", "review_score",
        "cancellation_score", "acceptance_score", "response_time_score", "experience_score",
    }
    neg_mono = {
        "nearest_driver_distance_km", "avg_driver_distance_km",
        "broker_cancellation_rate", "cancelled_requests",
    }
    return [1 if f in pos_mono else (-1 if f in neg_mono else 0) for f in MODEL_FEATURE_NAMES]


def evaluate_saved_model(
    persist: bool = False,
    compute_cv_folds: bool = True,
) -> Dict[str, Any]:
    print("=" * 68)
    print(" TRUCKLINK AI v2 - SAVED MODEL ARTIFACT VERIFICATION")
    print("=" * 68)

    assert os.path.exists(MODEL_PATH), f"Model file not found: {MODEL_PATH}"
    assert os.path.exists(SCHEMA_PATH), f"Schema file not found: {SCHEMA_PATH}"
    assert os.path.exists(META_PATH), f"Metadata file not found: {META_PATH}"

    model_sha_before = _sha256_file(MODEL_PATH)
    model = joblib.load(MODEL_PATH)
    with open(SCHEMA_PATH, "r", encoding="utf-8") as f:
        schema = json.load(f)
    with open(META_PATH, "r", encoding="utf-8") as f:
        meta = json.load(f)

    df = pd.read_csv(DATA_PATH)
    gss_test = GroupShuffleSplit(n_splits=1, test_size=0.20, random_state=42)
    dev_idx, test_idx = next(gss_test.split(df, groups=df["request_id"]))
    df_dev = df.iloc[dev_idx].reset_index(drop=True)
    df_test = df.iloc[test_idx].sort_values("request_id").reset_index(drop=True)

    X_test = build_feature_matrix(df_test)
    assert X_test.shape[1] == schema["feature_count"], (
        f"Feature mismatch: expected {schema['feature_count']}, got {X_test.shape[1]}"
    )

    probs = model.predict_proba(X_test)[:, 1]
    res = compute_full_evaluation(df_test, probs, is_probability=True)

    evaluated_at_utc = datetime.now(timezone.utc).isoformat()
    er = res["ranking_eligible_only"]
    test_requests_count = int(df_test["request_id"].nunique())
    test_rows_count = int(len(df_test))

    cv_block = dict(meta.get("cross_validation_5fold_groupkfold") or {})
    if compute_cv_folds:
        monotonic_cst = _build_v001_monotonic_constraints()
        cv_full = run_cross_validation(
            df_dev,
            lambda: HistGradientBoostingClassifier(
                max_iter=250,
                max_depth=6,
                learning_rate=0.05,
                min_samples_leaf=25,
                l2_regularization=2.0,
                monotonic_cst=monotonic_cst,
                random_state=42,
            ),
        )
        cv_summary = cv_full["summary"]
        cv_folds = [
            {"fold": idx + 1, **{k: round(float(v), 4) for k, v in fold_m.items()}}
            for idx, fold_m in enumerate(cv_full["folds"])
        ]
        cv_block = {
            **cv_summary,
            "n_splits": int(cv_full["n_splits"]),
            "strategy": "GroupKFold (5-fold grouped by request_id across Dev split)",
            "cv_requests": int(df_dev["request_id"].nunique()),
            "cv_samples": int(len(df_dev)),
            "folds": cv_folds,
        }

    methodology = {
        "classification_threshold": 0.50,
        "probability_metrics": ["roc_auc", "pr_auc (average_precision)"],
        "threshold_metrics": ["accuracy", "precision", "recall", "f1", "confusion_matrix"],
        "split_strategy": "GroupShuffleSplit grouped by request_id (65% train / 15% validation / 20% held-out test, random_state=42)",
        "ranking_scope": "ranking_eligible_only (only online brokers with online/GPS-valid matching drivers within 150 km and >=2 eligible candidates)",
        "ranking_metrics_retained": ["precision@1", "ndcg@3", "mrr", "map"],
        "redundant_metrics_removed": {
            "ndcg@1": "Redundant with Precision@1 for top-1 binary outcome and omitted from v001 metadata; NDCG@3 captures graded multi-tier ranking.",
            "top3_hit_rate": "Saturates near 99.8% when groups contain 2-4 eligible brokers and adds minimal signal for Top-1 dispatch.",
            "precision@3_and_recall@3": "Secondary to Top-1 Precision@1, NDCG@3, MRR, and MAP for a single-broker Top-1 recommender.",
        },
        "cross_validation": "5-Fold GroupKFold grouped by request_id across Dev requests (Train+Val), strictly separate from the held-out Test split.",
    }

    report_payload = {
        "version_id": meta.get("artifact_version", "v001"),
        "model_version": meta.get("version", "2.0.0"),
        "model_type": type(model).__name__,
        "dataset_type": "synthetic",
        "is_synthetic_training_data": True,
        "dataset_version": meta.get("dataset_version", "2.0.0"),
        "dataset_source": meta.get("dataset_source", "synthetic_simulation"),
        "trained_at_utc": meta.get("trained_at_utc"),
        "evaluated_at_utc": evaluated_at_utc,
        "classification_threshold": 0.50,
        "evaluated_records_count": test_rows_count,
        "evaluated_requests_count": test_requests_count,
        "evaluated_request_groups": int(er["evaluated_request_groups"]),
        "artifact_sha256": model_sha_before,
        "classification_metrics": {
            "roc_auc": res["roc_auc"],
            "pr_auc": res["average_precision"],
            "accuracy": res["accuracy"],
            "precision": res["precision"],
            "recall": res["recall"],
            "f1": res["f1"],
            "confusion_matrix": res["confusion_matrix"],
        },
        "ranking_metrics": {
            "precision@1": er["precision@1"],
            "ndcg@3": er["ndcg@3"],
            "mrr": er["mrr"],
            "map": er["map"],
            "evaluated_request_groups": er["evaluated_request_groups"],
        },
        "cross_validation": cv_block,
        "evaluation_methodology": methodology,
    }

    if persist:
        os.makedirs(os.path.dirname(REPORT_OUT_PATH), exist_ok=True)
        with open(REPORT_OUT_PATH, "w", encoding="utf-8") as f:
            json.dump(report_payload, f, indent=2)

        for target_meta_path in (META_PATH, V001_META_PATH):
            if os.path.exists(target_meta_path):
                with open(target_meta_path, "r", encoding="utf-8") as f:
                    m_json = json.load(f)
                m_json["evaluated_at_utc"] = evaluated_at_utc
                m_json["classification_threshold"] = 0.50
                m_json["evaluated_records_count"] = test_rows_count
                m_json["evaluated_requests_count"] = test_requests_count
                m_json["evaluation_methodology"] = methodology
                m_json["cross_validation_5fold_groupkfold"] = cv_block
                eval_section = dict(m_json.get("evaluation_metrics") or {})
                eval_section["pr_auc"] = res["average_precision"]
                eval_section["classification_threshold"] = 0.50
                eval_section["evaluated_records_count"] = test_rows_count
                eval_section["evaluated_requests_count"] = test_requests_count
                eval_section["evaluated_request_groups"] = int(er["evaluated_request_groups"])
                m_json["evaluation_metrics"] = eval_section
                with open(target_meta_path, "w", encoding="utf-8") as f:
                    json.dump(m_json, f, indent=2)

        assert _sha256_file(MODEL_PATH) == model_sha_before, "Model binary must never change during evaluation!"

    print(f"[Model] {type(model).__name__} v{meta['version']} ({os.path.getsize(MODEL_PATH):,} bytes)")
    print(f"[Schema] v{schema['version']} ({schema['feature_count']} features)")
    print(f"[Synthetic Test Set: {test_requests_count:,} requests, {test_rows_count:,} rows, {er['evaluated_request_groups']:,} eligible groups]")
    print(f"  - Classification (t=0.50): Acc={res['accuracy']:.4f} | P={res['precision']:.4f} | R={res['recall']:.4f} | F1={res['f1']:.4f} | ROC-AUC={res['roc_auc']:.4f} | PR-AUC={res['average_precision']:.4f}")
    print(f"  - Ranking (Elig): P@1={er['precision@1']:.4f} | NDCG@3={er['ndcg@3']:.4f} | MRR={er['mrr']:.4f} | MAP={er['map']:.4f}")
    if compute_cv_folds:
        print(f"  - 5-Fold GroupKFold CV (Dev={cv_block['cv_requests']:,} reqs): ROC-AUC={cv_block['roc_auc']['mean']:.4f}+/-{cv_block['roc_auc']['std']:.4f}, PR-AUC={cv_block['average_precision']['mean']:.4f}+/-{cv_block['average_precision']['std']:.4f}")
    print("\n[Note] Synthetic evaluation only; real-world accuracy requires genuine outcome logs.")
    print(">>> Model Artifact Verification: PASSED")
    return report_payload


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Evaluate saved TruckLink AI v001 model")
    parser.add_argument("--persist", action="store_true", help="Persist evaluation report and metadata without modifying .pkl")
    parser.add_argument("--no-cv", action="store_true", help="Skip recomputing 5-fold GroupKFold CV")
    args = parser.parse_args()
    evaluate_saved_model(persist=args.persist, compute_cv_folds=not args.no_cv)
