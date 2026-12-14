"""
ml/training/retrain_pipeline.py

End-to-End Automated Model Retraining & Continuous Learning Pipeline for TruckLink AI.

Lifecycle:
1. Acquire persistent distributed lock (`MLPipelineState/training_lock` + local mutex)
   so concurrent webhooks/cron triggers never start duplicate training jobs.
2. Idempotently collect & deduplicate genuine finalized Firestore outcomes
   (`real_data_collector.collect_and_sync_genuine_outcomes`).
3. Verify configurable retraining threshold (default >= 500 NEW eligible outcomes)
   unless explicitly bypassed by Admin (`force=True`, which still enforces minimum
   evaluation quality & comparison gates before promotion).
4. Build leakage-free request-grouped dataset snapshot (`dataset_builder`).
5. Train candidate model (`RandomForestClassifier` by default matching existing
   architecture, or configurable estimator) strictly in isolation from active model
   within configured timeout budget.
6. Compare candidate vs currently active production model on the exact SAME held-out
   real-world test split (ROC-AUC, PR-AUC/AP, Precision, Recall, F1, Precision@1,
   NDCG@1 / NDCG@3) plus business eligibility & ranking sanity checks.
7. Promote ONLY if candidate clears all quality, non-regression, improvement, and
   integrity gates; otherwise reject/postpone and keep existing model active.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import json
import logging
import math
import os
import socket
import sys
import threading
import uuid
from dataclasses import dataclass, asdict
from datetime import datetime, timedelta, timezone
from typing import Any, Callable, Dict, List, Optional, Tuple

import joblib
import numpy as np
import pandas as pd
from sklearn.ensemble import HistGradientBoostingClassifier, RandomForestClassifier

ML_ROOT = os.path.dirname(os.path.dirname(__file__))
if ML_ROOT not in sys.path:
    sys.path.insert(0, ML_ROOT)

from config.ranking_weights import (
    DEFAULT_ML_BLEND_WEIGHT,
    DEFAULT_PRIORITY_BLEND_WEIGHT,
    DEFAULT_RANKING_WEIGHTS,
    get_ranking_weights_percent,
)
from config.retraining_config import (
    PromotionCriteria,
    RetrainingConfig,
    with_firestore_retry,
)
from models.artifact_store import (
    ModelArtifactStore,
    validate_loaded_recommender,
    validate_schema_compatibility,
)
from training.dataset_builder import (
    PRODUCTION_SNAPSHOTS_DIR,
    DatasetBuildResult,
    build_validated_production_dataset,
    load_genuine_outcomes_from_firestore,
)
from training.feature_engineering import (
    FEATURE_SCHEMA_VERSION,
    MODEL_FEATURE_NAMES,
    build_feature_matrix,
    get_feature_schema,
)
from training.real_data_collector import (
    OUTCOME_COLLECTION,
    collect_and_sync_genuine_outcomes,
)
from training.train_model import (
    _compute_grade_sample_weights,
    compute_full_evaluation,
)

logger = logging.getLogger("trucklink.retrain.pipeline")

_LOCAL_JOB_MUTEX = threading.Lock()


def _utc_now() -> datetime:
    return datetime.now(timezone.utc)


def _utc_now_iso() -> str:
    return _utc_now().isoformat()


def _parse_iso(raw: Any) -> Optional[datetime]:
    if isinstance(raw, datetime):
        return raw if raw.tzinfo else raw.replace(tzinfo=timezone.utc)
    if isinstance(raw, str) and raw.strip():
        try:
            dt = datetime.fromisoformat(raw.strip().replace("Z", "+00:00"))
            return dt if dt.tzinfo else dt.replace(tzinfo=timezone.utc)
        except Exception:
            return None
    return None


def _monotonic_constraints() -> List[int]:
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


def _make_random_forest_candidate(random_state: int = 42) -> RandomForestClassifier:
    return RandomForestClassifier(
        n_estimators=220,
        max_depth=12,
        min_samples_leaf=5,
        min_samples_split=8,
        class_weight="balanced_subsample",
        random_state=random_state,
        n_jobs=-1,
    )


def _make_hgb_monotonic_candidate(random_state: int = 42) -> HistGradientBoostingClassifier:
    return HistGradientBoostingClassifier(
        max_iter=250,
        max_depth=6,
        learning_rate=0.05,
        min_samples_leaf=20,
        l2_regularization=2.0,
        monotonic_cst=_monotonic_constraints(),
        random_state=random_state,
    )


def acquire_training_lock(
    db: Any,
    run_id: str,
    ttl_seconds: int = 1200,
) -> Tuple[bool, str]:
    """
    Acquires both process-local mutex and persistent Firestore `MLPipelineState/training_lock`.
    Automatically reclaims expired crashed locks whose TTL passed.
    """
    if not _LOCAL_JOB_MUTEX.acquire(blocking=False):
        return False, "A retraining job is already executing in this worker instance."

    if db is None:
        return True, "Local lock acquired (Firestore offline mode)."

    lock_ref = db.collection("MLPipelineState").document("training_lock")
    now = _utc_now()
    expires = now + timedelta(seconds=max(30, int(ttl_seconds)))
    payload = {
        "locked": True,
        "owner_run_id": run_id,
        "acquired_at_utc": now.isoformat(),
        "expires_at_utc": expires.isoformat(),
        "host": socket.gethostname(),
    }

    try:
        # Use Firestore transactional lease when real client supports .transaction()
        has_txn = hasattr(db, "transaction") and callable(getattr(db, "transaction"))
        if has_txn:
            try:
                from firebase_admin import firestore as fb_fs

                txn = db.transaction()

                @fb_fs.transactional
                def _claim_in_txn(transaction):
                    snap = lock_ref.get(transaction=transaction)
                    data = (snap.to_dict() or {}) if snap and getattr(snap, "exists", False) else {}
                    if data.get("locked") is True:
                        exp_dt = _parse_iso(data.get("expires_at_utc"))
                        if exp_dt is None or exp_dt > now:
                            return False, f"Training lock held by run {data.get('owner_run_id')}"
                    transaction.set(lock_ref, payload, merge=True)
                    return True, "Firestore transactional training lock acquired."

                ok, msg = _claim_in_txn(txn)
                if not ok:
                    _LOCAL_JOB_MUTEX.release()
                return ok, msg
            except Exception as txn_exc:
                # Non-real fake Firestore test double fallback
                logger.debug(f"Transaction fallback for training lock: {txn_exc}")

        snap = lock_ref.get()
        data = (snap.to_dict() or {}) if snap and getattr(snap, "exists", False) else {}
        if data.get("locked") is True:
            exp_dt = _parse_iso(data.get("expires_at_utc"))
            if exp_dt is None or exp_dt > now:
                _LOCAL_JOB_MUTEX.release()
                return False, f"Training lock held by run {data.get('owner_run_id')}"

        lock_ref.set(payload, merge=True)
        return True, "Training lock acquired."
    except Exception as exc:
        _LOCAL_JOB_MUTEX.release()
        raise RuntimeError(f"Failed acquiring persistent training lock: {exc}") from exc


def release_training_lock(db: Any, run_id: str) -> None:
    try:
        if db is not None:
            lock_ref = db.collection("MLPipelineState").document("training_lock")
            snap = lock_ref.get()
            data = (snap.to_dict() or {}) if snap and getattr(snap, "exists", False) else {}
            if not data or data.get("owner_run_id") == run_id:
                lock_ref.set(
                    {
                        "locked": False,
                        "owner_run_id": None,
                        "released_at_utc": _utc_now_iso(),
                        "last_owner_run_id": run_id,
                    },
                    merge=True,
                )
    except Exception as exc:
        logger.warning(f"Failed releasing Firestore training lock for {run_id}: {exc}")
    finally:
        if _LOCAL_JOB_MUTEX.locked():
            try:
                _LOCAL_JOB_MUTEX.release()
            except RuntimeError:
                pass


def train_candidate_estimator(
    df_train: pd.DataFrame,
    df_val: Optional[pd.DataFrame],
    config: RetrainingConfig,
) -> Tuple[Any, str, Dict[str, Any]]:
    """
    Trains candidate estimator strictly on `df_train` (and uses `df_val` only when
    selecting across candidate variants in `auto` mode).
    """
    X_tr = build_feature_matrix(df_train)
    y_tr = df_train["is_successful"].values.astype(int)
    sw_tr = _compute_grade_sample_weights(df_train["relevance_grade"].values.astype(int))

    est_mode = config.candidate_estimator
    if est_mode == "random_forest":
        clf = _make_random_forest_candidate(config.random_state)
        clf.fit(X_tr, y_tr, sample_weight=sw_tr)
        return clf, "RandomForestClassifier (grade-weighted, 220 trees, depth=12)", {
            "estimator_mode": "random_forest",
            "n_estimators": 220,
            "max_depth": 12,
            "min_samples_leaf": 5,
            "class_weight": "balanced_subsample",
            "random_state": config.random_state,
        }

    if est_mode == "hist_gradient_boosting":
        clf = _make_hgb_monotonic_candidate(config.random_state)
        clf.fit(X_tr, y_tr, sample_weight=sw_tr)
        return clf, "HistGradientBoosting Monotonic (depth=6, grade-weighted)", {
            "estimator_mode": "hist_gradient_boosting",
            "max_iter": 250,
            "max_depth": 6,
            "learning_rate": 0.05,
            "min_samples_leaf": 20,
            "random_state": config.random_state,
        }

    # `auto` mode: compare RandomForest vs Monotonic HGB cleanly on validation split
    candidates: List[Tuple[str, Any, Dict[str, Any]]] = [
        (
            "RandomForestClassifier (grade-weighted, 220 trees, depth=12)",
            _make_random_forest_candidate(config.random_state),
            {"estimator_mode": "random_forest"},
        ),
        (
            "HistGradientBoosting Monotonic (depth=6, grade-weighted)",
            _make_hgb_monotonic_candidate(config.random_state),
            {"estimator_mode": "hist_gradient_boosting"},
        ),
    ]
    best_score = -1.0
    best_tuple: Optional[Tuple[Any, str, Dict[str, Any]]] = None
    has_val = df_val is not None and len(df_val) >= 10 and df_val["is_successful"].nunique() >= 2
    X_va = build_feature_matrix(df_val) if has_val else None

    for name, clf, hparams in candidates:
        clf.fit(X_tr, y_tr, sample_weight=sw_tr)
        if has_val and X_va is not None:
            p_va = clf.predict_proba(X_va)[:, 1]
            val_eval = compute_full_evaluation(df_val, p_va, is_probability=True)
            score = 0.5 * val_eval["roc_auc"] + 0.5 * val_eval["average_precision"]
        else:
            score = 1.0 if "RandomForest" in name else 0.0
        if score > best_score:
            best_score = score
            best_tuple = (clf, name, hparams)

    assert best_tuple is not None
    return best_tuple


def _extract_flat_metrics(eval_dict: Dict[str, Any], top_k: int = 1) -> Dict[str, Any]:
    """Extracts crisp comparable metrics including Top-1 NDCG@1 / P@1 & PR-AUC without fabricating missing keys."""
    rank_elig = eval_dict.get("ranking_eligible_only") or {}
    rank_all = eval_dict.get("ranking_all_candidates") or {}
    groups_elig = int(rank_elig.get("evaluated_request_groups", 0))
    rank_src = rank_elig if groups_elig > 0 else rank_all
    groups_count = int(rank_src.get("evaluated_request_groups", 0))

    raw_ndcg = rank_src.get("ndcg@1") if top_k == 1 else rank_src.get("ndcg@3")
    ndcg_primary = float(raw_ndcg) if raw_ndcg is not None else None

    return {
        "roc_auc": float(eval_dict["roc_auc"]) if eval_dict.get("roc_auc") is not None else None,
        "average_precision": float(eval_dict["average_precision"]) if eval_dict.get("average_precision") is not None else None,
        "pr_auc": float(eval_dict["average_precision"]) if eval_dict.get("average_precision") is not None else None,
        "precision": float(eval_dict["precision"]) if eval_dict.get("precision") is not None else None,
        "recall": float(eval_dict["recall"]) if eval_dict.get("recall") is not None else None,
        "f1": float(eval_dict["f1"]) if eval_dict.get("f1") is not None else None,
        "accuracy": float(eval_dict["accuracy"]) if eval_dict.get("accuracy") is not None else None,
        "evaluated_request_groups": groups_count,
        "precision@1": float(rank_src["precision@1"]) if groups_count > 0 and rank_src.get("precision@1") is not None else None,
        "ndcg@1": ndcg_primary if groups_count > 0 else None,
        "precision@3": float(rank_src["precision@3"]) if groups_count > 0 and rank_src.get("precision@3") is not None else None,
        "recall@3": float(rank_src["recall@3"]) if groups_count > 0 and rank_src.get("recall@3") is not None else None,
        "ndcg@3": float(rank_src["ndcg@3"]) if groups_count > 0 and rank_src.get("ndcg@3") is not None else None,
        "mrr": float(rank_src["mrr"]) if groups_count > 0 and rank_src.get("mrr") is not None else None,
        "map": float(rank_src["map"]) if groups_count > 0 and rank_src.get("map") is not None else None,
        "top3_hit_rate": float(rank_src["top3_hit_rate"]) if groups_count > 0 and rank_src.get("top3_hit_rate") is not None else None,
        "confusion_matrix": eval_dict.get("confusion_matrix"),
    }


def _finite_float(val: Any) -> Optional[float]:
    if val is None or isinstance(val, bool):
        return None
    try:
        num = float(val)
        return num if math.isfinite(num) else None
    except (TypeError, ValueError):
        return None


def _pick_metric(*candidates: Any) -> Optional[float]:
    for c in candidates:
        parsed = _finite_float(c)
        if parsed is not None:
            return parsed
    return None


def extract_model_evaluation_summary(
    meta: Optional[Dict[str, Any]],
    *,
    version_id: Optional[str] = None,
    active_record: Optional[Dict[str, Any]] = None,
) -> Dict[str, Any]:
    """
    Dynamically reads stored evaluation metrics and dataset provenance from model metadata.
    Never invents or substitutes missing metrics (missing keys remain None -> displayed as N/A).
    """
    m = meta if isinstance(meta, dict) else {}
    act = active_record if isinstance(active_record, dict) else {}

    dataset_source = str(
        m.get("dataset_source") or act.get("dataset_source") or ""
    ).strip()
    raw_syn = m.get("is_synthetic_training_data")
    if raw_syn is None:
        raw_syn = act.get("is_synthetic_training_data")
    if raw_syn is None:
        is_synthetic = "synthetic" in dataset_source.lower()
    else:
        is_synthetic = bool(raw_syn)

    if not dataset_source:
        dataset_source = "synthetic_simulation" if is_synthetic else "production_firestore"

    eval_dict = m.get("evaluation_metrics") if isinstance(m.get("evaluation_metrics"), dict) else {}
    test_block = eval_dict.get("test") if isinstance(eval_dict.get("test"), dict) else {}
    rank_elig = test_block.get("ranking_eligible_only") if isinstance(test_block.get("ranking_eligible_only"), dict) else {}
    rank_all = test_block.get("ranking_all_candidates") if isinstance(test_block.get("ranking_all_candidates"), dict) else {}
    top_rank_elig = eval_dict.get("ranking_eligible_only") if isinstance(eval_dict.get("ranking_eligible_only"), dict) else {}
    top_rank_all = eval_dict.get("ranking_all_candidates") if isinstance(eval_dict.get("ranking_all_candidates"), dict) else {}

    if int(rank_elig.get("evaluated_request_groups") or 0) > 0:
        rank_block = rank_elig
    elif int(rank_all.get("evaluated_request_groups") or 0) > 0:
        rank_block = rank_all
    elif int(top_rank_elig.get("evaluated_request_groups") or 0) > 0:
        rank_block = top_rank_elig
    else:
        rank_block = top_rank_all

    pr_auc_val = _pick_metric(
        eval_dict.get("pr_auc"),
        eval_dict.get("average_precision"),
        test_block.get("pr_auc"),
        test_block.get("average_precision"),
    )
    eval_groups = _pick_metric(
        eval_dict.get("evaluated_request_groups"),
        rank_block.get("evaluated_request_groups"),
    )
    cm = eval_dict.get("confusion_matrix")
    if not isinstance(cm, list):
        cm = test_block.get("confusion_matrix") if isinstance(test_block.get("confusion_matrix"), list) else None

    metrics: Dict[str, Any] = {
        "roc_auc": _pick_metric(eval_dict.get("roc_auc"), test_block.get("roc_auc")),
        "pr_auc": pr_auc_val,
        "average_precision": pr_auc_val,
        "accuracy": _pick_metric(eval_dict.get("accuracy"), test_block.get("accuracy")),
        "precision": _pick_metric(eval_dict.get("precision"), test_block.get("precision")),
        "recall": _pick_metric(eval_dict.get("recall"), test_block.get("recall")),
        "f1": _pick_metric(eval_dict.get("f1"), test_block.get("f1")),
        "precision@1": _pick_metric(eval_dict.get("precision@1"), rank_block.get("precision@1")),
        "ndcg@1": _pick_metric(eval_dict.get("ndcg@1"), rank_block.get("ndcg@1")),
        "precision@3": _pick_metric(eval_dict.get("precision@3"), rank_block.get("precision@3")),
        "recall@3": _pick_metric(eval_dict.get("recall@3"), rank_block.get("recall@3")),
        "ndcg@3": _pick_metric(eval_dict.get("ndcg@3"), rank_block.get("ndcg@3")),
        "mrr": _pick_metric(eval_dict.get("mrr"), rank_block.get("mrr")),
        "map": _pick_metric(eval_dict.get("map"), rank_block.get("map")),
        "top3_hit_rate": _pick_metric(eval_dict.get("top3_hit_rate"), rank_block.get("top3_hit_rate")),
        "evaluated_request_groups": int(eval_groups) if eval_groups is not None else None,
        "confusion_matrix": cm,
    }

    cv_raw = m.get("cross_validation_5fold_groupkfold")
    cv_summary = None
    if isinstance(cv_raw, dict) and cv_raw:
        raw_folds = cv_raw.get("folds") if isinstance(cv_raw.get("folds"), list) else None
        summary_fields = {
            k: v
            for k, v in {
                "roc_auc_mean": _pick_metric((cv_raw.get("roc_auc") or {}).get("mean")),
                "roc_auc_std": _pick_metric((cv_raw.get("roc_auc") or {}).get("std")),
                "pr_auc_mean": _pick_metric((cv_raw.get("average_precision") or {}).get("mean")),
                "pr_auc_std": _pick_metric((cv_raw.get("average_precision") or {}).get("std")),
                "accuracy_mean": _pick_metric((cv_raw.get("accuracy") or {}).get("mean")),
                "accuracy_std": _pick_metric((cv_raw.get("accuracy") or {}).get("std")),
                "f1_mean": _pick_metric((cv_raw.get("f1") or {}).get("mean")),
                "f1_std": _pick_metric((cv_raw.get("f1") or {}).get("std")),
                "precision@1_mean": _pick_metric((cv_raw.get("elig_precision@1") or {}).get("mean")),
                "precision@1_std": _pick_metric((cv_raw.get("elig_precision@1") or {}).get("std")),
                "ndcg@3_mean": _pick_metric((cv_raw.get("elig_ndcg@3") or {}).get("mean")),
                "ndcg@3_std": _pick_metric((cv_raw.get("elig_ndcg@3") or {}).get("std")),
                "mrr_mean": _pick_metric((cv_raw.get("elig_mrr") or {}).get("mean")),
                "mrr_std": _pick_metric((cv_raw.get("elig_mrr") or {}).get("std")),
                "map_mean": _pick_metric((cv_raw.get("elig_map") or {}).get("mean")),
                "map_std": _pick_metric((cv_raw.get("elig_map") or {}).get("std")),
            }.items()
            if v is not None
        }
        if summary_fields or raw_folds:
            cv_summary = {
                **summary_fields,
                "n_splits": int(cv_raw.get("n_splits") or (len(raw_folds) if raw_folds else 5)),
                "strategy": str(cv_raw.get("strategy") or "5-Fold GroupKFold (grouped by request_id across Dev split)"),
                "cv_requests": cv_raw.get("cv_requests"),
                "cv_samples": cv_raw.get("cv_samples"),
                "folds": raw_folds,
            }

    splits_dict = m.get("splits") if isinstance(m.get("splits"), dict) else None
    eval_records_count = m.get("evaluated_records_count") or eval_dict.get("evaluated_records_count")
    if eval_records_count is None and splits_dict:
        eval_records_count = splits_dict.get("test_samples")
    eval_requests_count = m.get("evaluated_requests_count") or eval_dict.get("evaluated_requests_count")
    if eval_requests_count is None and splits_dict:
        eval_requests_count = splits_dict.get("test_requests")
    threshold_val = _pick_metric(
        m.get("classification_threshold"),
        eval_dict.get("classification_threshold"),
    )

    has_metrics = any(
        val is not None
        for key, val in metrics.items()
        if key not in ("confusion_matrix", "evaluated_request_groups")
    )

    resolved_ver = str(version_id or m.get("artifact_version") or act.get("active_version") or "v001")
    trained_ts = m.get("trained_at_utc") or m.get("created_at_utc") or act.get("updated_at_utc")
    # Never substitute training timestamp for evaluation timestamp if genuinely absent
    evaluated_ts = m.get("evaluated_at_utc") or eval_dict.get("evaluated_at_utc")
    return {
        "version_id": resolved_ver,
        "model_version": str(m.get("version") or m.get("model_version") or act.get("model_version") or resolved_ver),
        "model_type": str(m.get("model_type") or act.get("model_type") or ""),
        "selected_candidate": m.get("selected_candidate"),
        "dataset_type": "synthetic" if is_synthetic else "genuine",
        "is_synthetic_training_data": is_synthetic,
        "dataset_source": dataset_source,
        "dataset_version": m.get("dataset_version") or act.get("dataset_version"),
        "trained_at_utc": trained_ts,
        "evaluated_at_utc": evaluated_ts,
        "classification_threshold": threshold_val if threshold_val is not None else (0.50 if has_metrics else None),
        "evaluated_records_count": int(eval_records_count) if eval_records_count is not None else None,
        "evaluated_requests_count": int(eval_requests_count) if eval_requests_count is not None else None,
        "unique_requests_total": m.get("unique_requests_total"),
        "candidate_rows_total": m.get("candidate_rows_total"),
        "splits": splits_dict,
        "metrics": metrics,
        "cross_validation": cv_summary,
        "evaluation_methodology": m.get("evaluation_methodology") if isinstance(m.get("evaluation_methodology"), dict) else None,
        "has_metrics": has_metrics,
        "evaluation_split": "held_out_synthetic_test_split" if is_synthetic else "held_out_genuine_test_split",
    }


def compute_composite_quality_score(metrics: Dict[str, Any]) -> float:
    """Weighted multi-metric comparison objective (never accuracy-only)."""
    roc = float(metrics.get("roc_auc") or 0.0)
    ap = float(metrics.get("average_precision") or 0.0)
    f1 = float(metrics.get("f1") or 0.0)
    ndcg1 = metrics.get("ndcg@1")
    p1 = metrics.get("precision@1")
    if ndcg1 is not None and p1 is not None:
        return round(0.30 * roc + 0.25 * ap + 0.20 * f1 + 0.15 * float(ndcg1) + 0.10 * float(p1), 6)
    return round(0.45 * roc + 0.35 * ap + 0.20 * f1, 6)


def compare_and_decide_promotion(
    candidate_metrics: Dict[str, Any],
    production_metrics: Dict[str, Any],
    *,
    criteria: PromotionCriteria,
    artifact_valid: bool,
    artifact_validation_msg: str,
    min_ranking_groups: int = 20,
    n_eval_rows: Optional[int] = None,
) -> Dict[str, Any]:
    """
    Applies multi-metric, non-regression, business-eligibility, and schema validation
    rules to decide cleanly whether to promote the candidate or preserve production.

    The required composite improvement is never below the sampling noise of
    the held-out split (audit ML-09): ~0.5/sqrt(n) is the standard error of a
    proportion-like metric at p=0.5, so on 100 test rows a "win" must exceed
    0.05, not 0.001.
    """
    reasons: List[str] = []

    if not artifact_valid:
        reasons.append(f"Artifact validation/eligibility check failed: {artifact_validation_msg}")

    # 1. Minimum threshold checks on held-out real evaluation split
    threshold_checks = [
        ("roc_auc", criteria.min_roc_auc, "ROC-AUC"),
        ("average_precision", criteria.min_pr_auc, "PR-AUC (Average Precision)"),
        ("precision", criteria.min_precision, "Precision"),
        ("recall", criteria.min_recall, "Recall"),
        ("f1", criteria.min_f1, "F1 Score"),
    ]
    for m_key, min_val, label in threshold_checks:
        val = float(candidate_metrics.get(m_key) or 0.0)
        if val < min_val:
            reasons.append(f"Candidate {label}={val:.4f} is below required minimum {min_val:.4f}.")

    # Ranking metric thresholds when multi-candidate request groups exist
    eval_groups = int(candidate_metrics.get("evaluated_request_groups") or 0)
    use_ranking_gate = (
        criteria.require_ranking_metrics_if_groups_present and eval_groups >= min_ranking_groups
    )
    if use_ranking_gate:
        p1 = float(candidate_metrics.get("precision@1") or 0.0)
        ndcg1 = float(candidate_metrics.get("ndcg@1") or 0.0)
        if p1 < criteria.min_precision_at_1:
            reasons.append(
                f"Candidate Precision@1={p1:.4f} is below required minimum {criteria.min_precision_at_1:.4f}."
            )
        if ndcg1 < criteria.min_ndcg_at_1:
            reasons.append(
                f"Candidate NDCG@1={ndcg1:.4f} is below required minimum {criteria.min_ndcg_at_1:.4f}."
            )

    # 2. Non-regression checks against current active production model on SAME test split
    tol = float(criteria.max_metric_regression)
    protected = [
        ("roc_auc", "ROC-AUC"),
        ("average_precision", "PR-AUC"),
        ("f1", "F1 Score"),
    ]
    if use_ranking_gate and production_metrics.get("ndcg@1") is not None:
        protected.extend([("precision@1", "Precision@1"), ("ndcg@1", "NDCG@1")])

    metric_deltas: Dict[str, float] = {}
    for m_key, label in protected:
        cand_v = float(candidate_metrics.get(m_key) or 0.0)
        prod_v = float(production_metrics.get(m_key) or 0.0)
        delta = round(cand_v - prod_v, 4)
        metric_deltas[m_key] = delta
        if cand_v < (prod_v - tol):
            reasons.append(
                f"Candidate regressed on {label}: candidate={cand_v:.4f} < production={prod_v:.4f} "
                f"(tolerance={tol:.4f})."
            )

    # 3. Require meaningful overall improvement over active production model
    cand_comp = compute_composite_quality_score(candidate_metrics)
    prod_comp = compute_composite_quality_score(production_metrics)
    comp_delta = round(cand_comp - prod_comp, 6)
    metric_deltas["composite_score"] = comp_delta
    required_improvement = float(criteria.min_primary_improvement)
    if n_eval_rows is not None and n_eval_rows > 0:
        required_improvement = max(required_improvement, round(0.5 / math.sqrt(n_eval_rows), 4))
    if comp_delta < required_improvement:
        reasons.append(
            f"Candidate composite quality ({cand_comp:.4f}) did not sufficiently improve over active "
            f"production model ({prod_comp:.4f}; delta={comp_delta:+.4f}, required >= +{required_improvement:.4f}"
            f"{'' if n_eval_rows is None else f' for {n_eval_rows} held-out rows'})."
        )

    approved = len(reasons) == 0
    return {
        "approved": approved,
        "decision": "approved" if approved else "rejected",
        "candidate_composite_score": cand_comp,
        "production_composite_score": prod_comp,
        "metric_deltas": metric_deltas,
        "required_composite_improvement": required_improvement,
        "ranking_gate_applied": use_ranking_gate,
        "rejection_reasons": reasons,
    }


def _mark_outcomes_processed(
    db: Any,
    outcome_ids: List[str],
    run_id: str,
    config: RetrainingConfig,
) -> None:
    if db is None or not outcome_ids:
        return
    now_iso = _utc_now_iso()
    for oid in outcome_ids:
        with_firestore_retry(
            lambda k=oid: db.collection(OUTCOME_COLLECTION).document(k).set(
                {"counted_in_training_run_id": run_id, "processed_at_utc": now_iso},
                merge=True,
            ),
            retries=config.max_firestore_retries,
            backoff_seconds=config.retry_backoff_seconds,
            op_name=f"mark_processed_{oid}",
        )


def _persist_training_run(db: Any, run_record: Dict[str, Any], config: RetrainingConfig) -> None:
    if db is None:
        return
    run_id = run_record["run_id"]
    with_firestore_retry(
        lambda: db.collection("MLTrainingRuns").document(run_id).set(run_record, merge=True),
        retries=config.max_firestore_retries,
        backoff_seconds=config.retry_backoff_seconds,
        op_name=f"save_run_{run_id}",
    )


def _update_trigger_state(db: Any, patch: Dict[str, Any], config: RetrainingConfig) -> None:
    if db is None:
        return
    with_firestore_retry(
        lambda: db.collection("MLPipelineState").document("trigger_state").set(patch, merge=True),
        retries=config.max_firestore_retries,
        backoff_seconds=config.retry_backoff_seconds,
        op_name="update_trigger_state",
    )


def run_retraining_pipeline(
    *,
    db: Any = None,
    config: Optional[RetrainingConfig] = None,
    artifact_store: Optional[ModelArtifactStore] = None,
    force: bool = False,
    trigger_source: str = "manual",
    snapshots_root: str = PRODUCTION_SNAPSHOTS_DIR,
    on_model_activated: Optional[Callable[[Dict[str, Any]], None]] = None,
) -> Dict[str, Any]:
    """
    Runs the complete automated continuous-learning workflow safely:
    sync -> threshold check -> dataset build -> candidate training (timeout-protected)
    -> same-split comparison -> promote or reject -> release lock.
    """
    cfg = config or RetrainingConfig.load(db=db)
    store = artifact_store or ModelArtifactStore(
        db=db, storage_bucket_name=cfg.firebase_storage_bucket
    )
    store.ensure_baseline_registered(seed_cloud_if_missing=True)

    run_id = f"run_{datetime.now(timezone.utc).strftime('%Y%m%d_%H%M%S')}_{uuid.uuid4().hex[:8]}"
    started_at = _utc_now_iso()

    # 1. Acquire distributed training lock
    locked, lock_msg = acquire_training_lock(db, run_id, ttl_seconds=cfg.lock_ttl_seconds)
    if not locked:
        return {
            "success": False,
            "run_id": run_id,
            "status": "already_running",
            "message": lock_msg,
            "active_version": (store.get_active_model_record() or {}).get("active_version", "v001"),
        }

    if db is not None:
        _update_trigger_state(
            db,
            {
                "current_training_status": "running",
                "current_run_id": run_id,
                "last_run_started_at_utc": started_at,
                "last_trigger_source": trigger_source,
            },
            cfg,
        )

    try:
        # 2. Collect and deduplicate genuine Firestore outcomes
        sync_summary = collect_and_sync_genuine_outcomes(db=db, config=cfg) if db is not None else {
            "connected": False,
            "new_eligible_since_last_train": 0,
            "eligible_records_total": 0,
            "threshold": cfg.retrain_threshold_new_outcomes,
            "threshold_reached": False,
        }

        new_count = int(sync_summary.get("new_eligible_since_last_train", 0))
        threshold = int(cfg.retrain_threshold_new_outcomes)

        if not force and new_count < threshold:
            finished_at = _utc_now_iso()
            result = {
                "success": True,
                "run_id": run_id,
                "status": "skipped_below_threshold",
                "trigger_source": trigger_source,
                "started_at_utc": started_at,
                "finished_at_utc": finished_at,
                "new_eligible_outcomes": new_count,
                "threshold": threshold,
                "records_remaining": max(0, threshold - new_count),
                "sync_summary": sync_summary,
                "active_version": (store.get_active_model_record() or {}).get("active_version", "v001"),
                "message": f"Retraining skipped: {new_count}/{threshold} new genuine outcomes collected.",
            }
            if db is not None:
                _update_trigger_state(
                    db,
                    {
                        "current_training_status": "idle",
                        "last_training_status": "skipped_below_threshold",
                        "last_training_run_id": run_id,
                        "last_run_finished_at_utc": finished_at,
                    },
                    cfg,
                )
                _persist_training_run(db, result, cfg)
            return result

        # 3. Load genuine outcomes and validate dataset quality + splits
        outcomes = load_genuine_outcomes_from_firestore(db=db, config=cfg) if db is not None else []
        dataset_res: DatasetBuildResult = build_validated_production_dataset(
            outcomes,
            config=cfg,
            snapshots_root=snapshots_root,
            db=db,
            save_snapshot=len(outcomes) > 0,
        )

        if not dataset_res.valid or dataset_res.df_train is None or dataset_res.df_test is None:
            finished_at = _utc_now_iso()
            result = {
                "success": True,
                "run_id": run_id,
                "status": "postponed_insufficient_data",
                "trigger_source": trigger_source,
                "started_at_utc": started_at,
                "finished_at_utc": finished_at,
                "new_eligible_outcomes": new_count,
                "threshold": threshold,
                "dataset_manifest": dataset_res.manifest,
                "rejection_reasons": dataset_res.rejection_reasons,
                "active_version": (store.get_active_model_record() or {}).get("active_version", "v001"),
                "message": "Insufficient real-world evaluation data or quality check failed; existing production model preserved.",
            }
            if db is not None:
                _update_trigger_state(
                    db,
                    {
                        "current_training_status": "idle",
                        "last_training_status": "postponed_insufficient_data",
                        "last_training_result": "postponed_insufficient_data",
                        "last_training_run_id": run_id,
                        "last_run_finished_at_utc": finished_at,
                        "last_rejection_reasons": dataset_res.rejection_reasons,
                    },
                    cfg,
                )
                _persist_training_run(db, result, cfg)
            return result

        # 4. Train candidate model inside bounded timeout (never overwriting active model)
        df_train = dataset_res.df_train
        df_val = dataset_res.df_val
        df_test = dataset_res.df_test

        def _train_task():
            return train_candidate_estimator(df_train, df_val, cfg)

        with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
            fut = pool.submit(_train_task)
            try:
                cand_model, cand_desc, hyperparams = fut.result(
                    timeout=max(5, int(cfg.training_timeout_seconds))
                )
            except concurrent.futures.TimeoutError as te:
                raise TimeoutError(
                    f"Training job timed out after {cfg.training_timeout_seconds}s"
                ) from te

        # 5. Evaluate BOTH candidate and currently active production model on SAME held-out real split
        X_test = build_feature_matrix(df_test)
        cand_probs = cand_model.predict_proba(X_test)[:, 1]
        cand_full_eval = compute_full_evaluation(df_test, cand_probs, is_probability=True)
        cand_flat = _extract_flat_metrics(cand_full_eval, top_k=cfg.top_k)

        active_record = store.get_active_model_record()
        active_ver = str(active_record.get("active_version") or "v001")
        active_paths, _ = store.materialize_version_locally(active_ver)
        with open(active_paths["schema"], "r", encoding="utf-8") as f:
            active_schema = json.load(f)
        ok_prod_schema, schema_err = validate_schema_compatibility(active_schema)
        if not ok_prod_schema:
            raise RuntimeError(f"Active model schema check failed: {schema_err}")
        prod_model = joblib.load(active_paths["model"])
        prod_probs = prod_model.predict_proba(X_test)[:, 1]
        prod_full_eval = compute_full_evaluation(df_test, prod_probs, is_probability=True)
        prod_flat = _extract_flat_metrics(prod_full_eval, top_k=cfg.top_k)

        # 6. Save candidate artifact under isolated versioned ID + validate integrity & business gates
        cand_version = store.next_version_id()
        schema = get_feature_schema()
        evaluated_at = _utc_now_iso()

        # Run leakage-free grouped CV across Dev requests (df_train + df_val) when feasible
        cand_cv_block: Optional[Dict[str, Any]] = None
        try:
            df_dev_cv = pd.concat([df_train, df_val], ignore_index=True) if df_val is not None else df_train
            if (
                len(df_dev_cv) >= 25
                and df_dev_cv["request_id"].nunique() >= 5
                and df_dev_cv["is_successful"].nunique() >= 2
            ):
                from sklearn.model_selection import StratifiedGroupKFold
                from sklearn.metrics import (
                    accuracy_score as _acc,
                    average_precision_score as _ap,
                    f1_score as _f1,
                    roc_auc_score as _roc,
                )

                n_cv = min(5, int(df_dev_cv["request_id"].nunique()))
                sgkf = StratifiedGroupKFold(n_splits=n_cv)
                cv_folds = []
                for f_idx, (tr_i, va_i) in enumerate(
                    sgkf.split(df_dev_cv, df_dev_cv["is_successful"], df_dev_cv["request_id"]),
                    1,
                ):
                    f_tr = df_dev_cv.iloc[tr_i]
                    f_va = df_dev_cv.iloc[va_i]
                    if f_tr["is_successful"].nunique() < 2 or f_va["is_successful"].nunique() < 2:
                        continue
                    est_mode = str(hyperparams.get("estimator_mode") or cfg.candidate_estimator)
                    f_clf = (
                        _make_hgb_monotonic_candidate(cfg.random_state)
                        if "hist" in est_mode
                        else _make_random_forest_candidate(cfg.random_state)
                    )
                    f_clf.fit(
                        build_feature_matrix(f_tr),
                        f_tr["is_successful"].values.astype(int),
                        sample_weight=_compute_grade_sample_weights(f_tr["relevance_grade"].values.astype(int)),
                    )
                    p_f = f_clf.predict_proba(build_feature_matrix(f_va))[:, 1]
                    pred_f = (p_f >= 0.50).astype(int)
                    cv_folds.append(
                        {
                            "fold": f_idx,
                            "roc_auc": round(float(_roc(f_va["is_successful"].values, p_f)), 4),
                            "average_precision": round(float(_ap(f_va["is_successful"].values, p_f)), 4),
                            "accuracy": round(float(_acc(f_va["is_successful"].values, pred_f)), 4),
                            "f1": round(float(_f1(f_va["is_successful"].values, pred_f, zero_division=0)), 4),
                        }
                    )
                if cv_folds:
                    cand_cv_block = {
                        "n_splits": len(cv_folds),
                        "strategy": "StratifiedGroupKFold (grouped by request_id across Dev split)",
                        "cv_requests": int(df_dev_cv["request_id"].nunique()),
                        "cv_samples": int(len(df_dev_cv)),
                        "folds": cv_folds,
                    }
                    for m_key in ("roc_auc", "average_precision", "accuracy", "f1"):
                        vals = [f[m_key] for f in cv_folds]
                        cand_cv_block[m_key] = {
                            "mean": round(float(np.mean(vals)), 4),
                            "std": round(float(np.std(vals)), 4),
                        }
        except Exception as cv_exc:
            logger.debug(f"Candidate CV skipped cleanly: {cv_exc}")

        cand_meta = {
            "model_name": f"TruckLink AI Broker Recommender ({cand_version})",
            "model_type": type(cand_model).__name__,
            "selected_candidate": cand_desc,
            "version": cand_version,
            "artifact_version": cand_version,
            "parent_active_version": active_ver,
            "library": "scikit-learn",
            "trained_at_utc": evaluated_at,
            "evaluated_at_utc": evaluated_at,
            "classification_threshold": 0.50,
            "evaluated_records_count": int(len(df_test)),
            "evaluated_requests_count": int(df_test["request_id"].nunique()),
            "dataset_version": dataset_res.snapshot_version,
            "dataset_source": "production_firestore",
            "is_synthetic_training_data": False,
            "feature_schema_version": FEATURE_SCHEMA_VERSION,
            "feature_count": len(MODEL_FEATURE_NAMES),
            "features": MODEL_FEATURE_NAMES,
            "hyperparameters": hyperparams,
            "ranking_weights": get_ranking_weights_percent(DEFAULT_RANKING_WEIGHTS),
            "blend_weights": {
                "ml_score_weight": DEFAULT_ML_BLEND_WEIGHT,
                "priority_score_weight": DEFAULT_PRIORITY_BLEND_WEIGHT,
            },
            "splits": dataset_res.manifest["splits"],
            "evaluation_metrics": {
                "test": cand_full_eval,
                "classification_threshold": 0.50,
                "evaluated_records_count": int(len(df_test)),
                "evaluated_requests_count": int(df_test["request_id"].nunique()),
                **cand_flat,
                "production_comparison_baseline": {
                    "version": active_ver,
                    **prod_flat,
                },
            },
            "cross_validation_5fold_groupkfold": cand_cv_block,
            "evaluation_methodology": {
                "classification_threshold": 0.50,
                "split_strategy": "Request-grouped Train / Validation / Held-Out Test split",
                "cross_validation": "StratifiedGroupKFold grouped by request_id on Dev split",
            },
            "run_id": run_id,
        }
        saved_cand = store.save_candidate_artifact(
            cand_version, cand_model, schema, cand_meta, status="candidate"
        )
        cand_paths = saved_cand["paths"]
        artifact_ok, artifact_msg = validate_loaded_recommender(
            cand_paths["model"],
            cand_paths["schema"],
            cand_paths["metadata"],
            expected_sha256=saved_cand["artifact_sha256"],
        )

        # 7. Compare & decide promotion strictly from held-out real metrics + business checks
        decision = compare_and_decide_promotion(
            cand_flat,
            prod_flat,
            criteria=cfg.acceptance_criteria,
            artifact_valid=artifact_ok,
            artifact_validation_msg=artifact_msg,
            min_ranking_groups=cfg.min_evaluation_ranking_groups,
            n_eval_rows=int(len(dataset_res.df_test)) if dataset_res.df_test is not None else None,
        )

        outcome_ids_used = [str(x) for x in dataset_res.df_all["outcome_id"].tolist()]
        finished_at = _utc_now_iso()

        if decision["approved"]:
            activated = store.activate_model_version(
                cand_version,
                activated_by=f"auto_pipeline:{trigger_source}",
                reason="candidate_exceeded_production_thresholds",
                run_id=run_id,
                evaluation_summary={
                    "candidate": cand_flat,
                    "production": prod_flat,
                    "deltas": decision["metric_deltas"],
                },
            )
            if db is not None:
                _mark_outcomes_processed(db, outcome_ids_used, run_id, cfg)

            if on_model_activated is not None:
                try:
                    on_model_activated(activated)
                except Exception as cb_err:
                    logger.error(f"Hot-reload callback failed after activating {cand_version}: {cb_err}")

            result = {
                "success": True,
                "run_id": run_id,
                "status": "promoted",
                "approved": True,
                "candidate_version": cand_version,
                "active_version": cand_version,
                "previous_version": active_ver,
                "started_at_utc": started_at,
                "finished_at_utc": finished_at,
                "dataset_snapshot": dataset_res.snapshot_version,
                "candidate_metrics": cand_flat,
                "production_metrics": prod_flat,
                "comparison": decision,
                "message": f"Candidate {cand_version} passed all real-world checks and replaced {active_ver}.",
            }
            if db is not None:
                _update_trigger_state(
                    db,
                    {
                        "current_training_status": "idle",
                        "last_training_status": "promoted",
                        "last_training_result": "promoted",
                        "last_training_run_id": run_id,
                        "last_successful_training_at_utc": finished_at,
                        "last_processed_checkpoint_utc": finished_at,
                        "last_candidate_version": cand_version,
                        "last_candidate_decision": "approved",
                        "last_candidate_metrics": cand_flat,
                        "last_production_baseline_metrics": prod_flat,
                        "last_rejection_reasons": [],
                        "last_deployment_status": f"promoted_{cand_version}",
                        "new_eligible_outcomes_since_last_train": 0,
                        "records_remaining_before_retrain": cfg.retrain_threshold_new_outcomes,
                    },
                    cfg,
                )
        else:
            store.mark_candidate_rejected(
                cand_version,
                reasons=decision["rejection_reasons"],
                evaluation_summary={
                    "candidate": cand_flat,
                    "production": prod_flat,
                    "deltas": decision["metric_deltas"],
                },
            )
            if db is not None:
                _mark_outcomes_processed(db, outcome_ids_used, run_id, cfg)

            result = {
                "success": True,
                "run_id": run_id,
                "status": "rejected",
                "approved": False,
                "candidate_version": cand_version,
                "active_version": active_ver,
                "started_at_utc": started_at,
                "finished_at_utc": finished_at,
                "dataset_snapshot": dataset_res.snapshot_version,
                "candidate_metrics": cand_flat,
                "production_metrics": prod_flat,
                "comparison": decision,
                "rejection_reasons": decision["rejection_reasons"],
                "message": f"Candidate {cand_version} rejected; active model {active_ver} preserved.",
            }
            if db is not None:
                _update_trigger_state(
                    db,
                    {
                        "current_training_status": "idle",
                        "last_training_status": "rejected",
                        "last_training_result": "rejected",
                        "last_training_run_id": run_id,
                        "last_successful_training_at_utc": finished_at,
                        "last_processed_checkpoint_utc": finished_at,
                        "last_candidate_version": cand_version,
                        "last_candidate_decision": "rejected",
                        "last_candidate_metrics": cand_flat,
                        "last_production_baseline_metrics": prod_flat,
                        "last_rejection_reasons": decision["rejection_reasons"],
                        "last_deployment_status": f"kept_{active_ver}_candidate_rejected",
                        "new_eligible_outcomes_since_last_train": 0,
                        "records_remaining_before_retrain": cfg.retrain_threshold_new_outcomes,
                    },
                    cfg,
                )

        if db is not None:
            _persist_training_run(db, result, cfg)
        return result

    except Exception as exc:
        finished_at = _utc_now_iso()
        logger.error(f"Retraining run {run_id} failed: {exc}", exc_info=True)
        active_ver = (store.get_active_model_record() or {}).get("active_version", "v001")
        err_result = {
            "success": False,
            "run_id": run_id,
            "status": "failed",
            "trigger_source": trigger_source,
            "started_at_utc": started_at,
            "finished_at_utc": finished_at,
            "error": str(exc),
            "active_version": active_ver,
            "message": f"Retraining failed ({exc}); active model {active_ver} remains operational.",
        }
        if db is not None:
            try:
                _update_trigger_state(
                    db,
                    {
                        "current_training_status": "idle",
                        "last_training_status": "failed",
                        "last_training_result": f"failed: {exc}",
                        "last_training_run_id": run_id,
                        "last_run_finished_at_utc": finished_at,
                        "last_error": str(exc),
                    },
                    cfg,
                )
                _persist_training_run(db, err_result, cfg)
            except Exception:
                pass
        return err_result
    finally:
        release_training_lock(db, run_id)


def get_pipeline_status_summary(
    db: Any = None,
    config: Optional[RetrainingConfig] = None,
    artifact_store: Optional[ModelArtifactStore] = None,
) -> Dict[str, Any]:
    """Builds complete admin monitoring payload covering active model, counters, metrics, and history."""
    cfg = config or RetrainingConfig.load(db=db)
    store = artifact_store or ModelArtifactStore(
        db=db, storage_bucket_name=cfg.firebase_storage_bucket
    )
    store.ensure_baseline_registered(seed_cloud_if_missing=False)
    active = store.get_active_model_record() or {}

    trigger_state: Dict[str, Any] = {}
    lock_state: Dict[str, Any] = {"locked": False}
    rollback_state: Dict[str, Any] = {}

    if db is not None:
        try:
            ts = db.collection("MLPipelineState").document("trigger_state").get()
            if ts and getattr(ts, "exists", False):
                trigger_state = ts.to_dict() or {}
        except Exception as exc:
            logger.debug(f"trigger_state read notice: {exc}")
        try:
            ls = db.collection("MLPipelineState").document("training_lock").get()
            if ls and getattr(ls, "exists", False):
                lock_state = ls.to_dict() or {"locked": False}
        except Exception:
            pass
        try:
            rs = db.collection("MLPipelineState").document("rollback_history").get()
            if rs and getattr(rs, "exists", False):
                rollback_state = rs.to_dict() or {}
        except Exception:
            pass

    new_outcomes = int(trigger_state.get("new_eligible_outcomes_since_last_train", 0))
    threshold = int(cfg.retrain_threshold_new_outcomes)
    remaining = max(0, threshold - new_outcomes)
    progress_pct = round(min(100.0, (new_outcomes / max(1, threshold)) * 100.0), 1)

    active_ver = str(active.get("active_version") or "v001")
    active_meta = store.get_version_metadata(active_ver)
    active_model_details = extract_model_evaluation_summary(
        active_meta,
        version_id=active_ver,
        active_record=active,
    )

    raw_versions = store.list_versions(limit=15)
    enriched_versions: List[Dict[str, Any]] = []
    synthetic_fallback_candidate: Optional[Dict[str, Any]] = None

    for ver in raw_versions:
        vid = str(ver.get("version_id") or "")
        ver_summary = extract_model_evaluation_summary(ver, version_id=vid)
        enriched_ver = {
            **ver,
            "dataset_type": ver_summary["dataset_type"],
            "summary_metrics": ver_summary["metrics"],
            "has_metrics": ver_summary["has_metrics"],
        }
        enriched_versions.append(enriched_ver)
        if synthetic_fallback_candidate is None and ver_summary["is_synthetic_training_data"] and ver_summary["has_metrics"]:
            full_syn_meta = store.get_version_metadata(vid) or ver
            synthetic_fallback_candidate = {
                **extract_model_evaluation_summary(full_syn_meta, version_id=vid),
                "is_active_model": vid == active_ver,
            }

    if active_model_details["is_synthetic_training_data"]:
        synthetic_evaluation: Optional[Dict[str, Any]] = {
            **active_model_details,
            "is_active_model": True,
        }
    else:
        synthetic_evaluation = synthetic_fallback_candidate

    # Preserve strict separation: never expose synthetic results as real-world held-out comparison
    cand_decision = trigger_state.get("last_candidate_decision")
    raw_cand_metrics = trigger_state.get("last_candidate_metrics")
    raw_prod_metrics = trigger_state.get("last_production_baseline_metrics")
    has_valid_real_comparison = (
        bool(trigger_state.get("last_candidate_version"))
        and cand_decision in ("approved", "rejected")
        and isinstance(raw_cand_metrics, dict)
        and len(raw_cand_metrics) > 0
        and isinstance(raw_prod_metrics, dict)
        and len(raw_prod_metrics) > 0
        and not bool(trigger_state.get("last_evaluation_is_synthetic", False))
    )

    return {
        "active_model_version": active_ver,
        "active_model_semantic_version": active.get("model_version", active_model_details.get("model_version", "2.0.0")),
        "active_model_type": active.get("model_type", active_model_details.get("model_type", "HistGradientBoostingClassifier")),
        "previous_model_version": active.get("previous_version"),
        "feature_schema_version": active.get("feature_schema_version", FEATURE_SCHEMA_VERSION),
        "active_model_details": active_model_details,
        "synthetic_evaluation": synthetic_evaluation,
        "last_successful_training_date": trigger_state.get("last_successful_training_at_utc"),
        "last_processed_checkpoint_utc": trigger_state.get("last_processed_checkpoint_utc"),
        "last_sync_at_utc": trigger_state.get("last_sync_at_utc"),
        "new_eligible_records_collected": new_outcomes,
        "total_eligible_records_collected": int(
            trigger_state.get("total_collected_eligible_outcomes", 0)
        ),
        "retrain_threshold": threshold,
        "records_required_before_next_training": remaining,
        "progress_percentage": progress_pct,
        "threshold_reached": new_outcomes >= threshold,
        "current_training_status": (
            "running" if lock_state.get("locked") is True else trigger_state.get("current_training_status", "idle")
        ),
        "training_lock": {
            "locked": bool(lock_state.get("locked", False)),
            "owner_run_id": lock_state.get("owner_run_id"),
            "expires_at_utc": lock_state.get("expires_at_utc"),
        },
        "last_training_run_id": trigger_state.get("last_training_run_id"),
        "last_training_result": trigger_state.get("last_training_result")
        or trigger_state.get("last_training_status")
        or "never_run",
        "candidate_version": trigger_state.get("last_candidate_version") if has_valid_real_comparison else None,
        "candidate_decision": cand_decision if has_valid_real_comparison else None,
        "candidate_evaluation_metrics": raw_cand_metrics if has_valid_real_comparison else {},
        "production_baseline_metrics": raw_prod_metrics if has_valid_real_comparison else {},
        "rejection_reasons": trigger_state.get("last_rejection_reasons") or [],
        "last_deployment_status": trigger_state.get(
            "last_deployment_status",
            active.get("deployment_status", "active_baseline"),
        ),
        "rollback_status": rollback_state.get("last_rollback"),
        "rollback_history": rollback_state.get("events", []),
        "config": {
            "retrain_threshold_new_outcomes": threshold,
            "min_total_real_outcomes": cfg.min_total_real_outcomes,
            "min_evaluation_samples": cfg.min_evaluation_samples,
            "candidate_estimator": cfg.candidate_estimator,
            "training_timeout_seconds": cfg.training_timeout_seconds,
            "auto_retrain_enabled": cfg.auto_retrain_enabled,
            "acceptance_criteria": cfg.acceptance_criteria.to_dict(),
        },
        "versions": enriched_versions,
    }


def main():
    parser = argparse.ArgumentParser(description="TruckLink AI Continuous Retraining CLI")
    parser.add_argument(
        "--mode",
        choices=["status", "sync", "auto", "force", "rollback"],
        default="auto",
        help="Pipeline mode",
    )
    parser.add_argument("--target-version", default=None, help="Target version for rollback")
    parser.add_argument("--reason", default="cli_invocation", help="Reason for action")
    args = parser.parse_args()

    logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(levelname)s] %(name)s: %(message)s")
    from api.firestore_repository import FirestoreRepository

    repo = FirestoreRepository()
    db = repo.db if repo.is_connected else None

    if args.mode == "status":
        out = get_pipeline_status_summary(db=db)
    elif args.mode == "sync":
        out = collect_and_sync_genuine_outcomes(db=db)
    elif args.mode == "rollback":
        store = ModelArtifactStore(db=db)
        out = store.rollback_model_version(
            target_version=args.target_version,
            rolled_back_by="cli_operator",
            reason=args.reason,
        )
    else:
        out = run_retraining_pipeline(
            db=db,
            force=(args.mode == "force"),
            trigger_source=f"cli_{args.mode}",
        )

    print(json.dumps(out, indent=2, default=str))


if __name__ == "__main__":
    main()
