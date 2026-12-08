"""
ml/training/dataset_builder.py

Dedicated Real-Data Training Dataset Builder for TruckLink AI.
1. Reads genuine anonymized outcome records (`MLTrainingOutcomes` or passed list).
2. Validates missingness, duplicates, invalid entries, synthetic contamination, and label quality.
3. Converts records using the exact same `feature_engineering.py` transform as live inference.
4. Splits strictly by `request_id` (`GroupShuffleSplit`) into Train / Val / Test (zero leakage).
5. Saves versioned reproducible production dataset snapshots cleanly separated from `ml/data/history.csv`.
"""

from __future__ import annotations

import hashlib
import json
import logging
import os
import sys
from dataclasses import dataclass, asdict
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional, Tuple

import numpy as np
import pandas as pd
from sklearn.model_selection import GroupShuffleSplit

ML_ROOT = os.path.dirname(os.path.dirname(__file__))
if ML_ROOT not in sys.path:
    sys.path.insert(0, ML_ROOT)

from config.retraining_config import RetrainingConfig, with_firestore_retry
from models.artifact_store import atomic_write_bytes, atomic_write_json
from training.feature_engineering import (
    CANONICAL_VEHICLE_TYPES,
    FEATURE_SCHEMA_VERSION,
    MODEL_FEATURE_NAMES,
    build_feature_matrix,
)
from training.real_data_collector import OUTCOME_COLLECTION, is_synthetic_record

logger = logging.getLogger("trucklink.retrain.dataset")

PRODUCTION_SNAPSHOTS_DIR = os.path.join(ML_ROOT, "data", "production_snapshots")


@dataclass
class DatasetBuildResult:
    valid: bool
    snapshot_version: str
    snapshot_dir: Optional[str]
    manifest: Dict[str, Any]
    rejection_reasons: List[str]
    df_all: Optional[pd.DataFrame] = None
    df_train: Optional[pd.DataFrame] = None
    df_val: Optional[pd.DataFrame] = None
    df_test: Optional[pd.DataFrame] = None


def _utc_now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


def load_genuine_outcomes_from_firestore(
    db: Any, config: Optional[RetrainingConfig] = None
) -> List[Dict[str, Any]]:
    if db is None:
        return []
    cfg = config or RetrainingConfig.load(db=db)
    snaps = with_firestore_retry(
        lambda: list(db.collection(OUTCOME_COLLECTION).stream()),
        retries=cfg.max_firestore_retries,
        backoff_seconds=cfg.retry_backoff_seconds,
        op_name="load_ml_training_outcomes",
    )
    rows: List[Dict[str, Any]] = []
    for snap in snaps:
        d = snap.to_dict() or {}
        if is_synthetic_record(d):
            continue
        if d.get("eligible_for_training") is not True:
            continue
        rows.append(d)
    return rows


def build_validated_production_dataset(
    outcomes: List[Dict[str, Any]],
    *,
    config: Optional[RetrainingConfig] = None,
    snapshots_root: str = PRODUCTION_SNAPSHOTS_DIR,
    db: Any = None,
    save_snapshot: bool = True,
) -> DatasetBuildResult:
    """
    Validates genuine production outcomes, deduplicates strictly by `(request_id, broker_id)`,
    builds leakage-free request-grouped splits (Train / Validation / Test), and optionally
    saves a versioned snapshot separate from synthetic data.
    """
    cfg = config or RetrainingConfig.load(db=db)
    now_tag = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    snapshot_version = f"prod_{now_tag}"
    reasons: List[str] = []

    raw_count = len(outcomes)
    if raw_count == 0:
        reasons.append("No genuine finalized shipment outcomes found in Firestore.")
        manifest = {
            "snapshot_version": snapshot_version,
            "created_at_utc": _utc_now_iso(),
            "is_synthetic": False,
            "data_source": "production_firestore",
            "feature_schema_version": FEATURE_SCHEMA_VERSION,
            "raw_count": 0,
            "valid_rows": 0,
            "rejection_reasons": reasons,
        }
        return DatasetBuildResult(False, snapshot_version, None, manifest, reasons)

    cleaned_rows: List[Dict[str, Any]] = []
    seen_pairs: set[Tuple[str, str]] = set()
    synthetic_filtered = 0
    duplicates_filtered = 0
    invalid_filtered = 0

    for row in outcomes:
        if not isinstance(row, dict) or is_synthetic_record(row):
            synthetic_filtered += 1
            continue

        req_id = str(row.get("request_id") or "").strip()
        brk_id = str(row.get("broker_id") or "").strip()
        vtype = str(row.get("required_vehicle_type") or "").strip()
        label = row.get("is_successful")

        if not req_id or not brk_id or vtype not in CANONICAL_VEHICLE_TYPES or label not in (0, 1):
            invalid_filtered += 1
            continue

        pair = (req_id, brk_id)
        if pair in seen_pairs:
            duplicates_filtered += 1
            continue
        seen_pairs.add(pair)

        sanitized = {
            "outcome_id": str(row.get("outcome_id") or f"{req_id}__{brk_id}"),
            "request_id": req_id,
            "broker_id": brk_id,
            "required_vehicle_type": vtype,
            "cargo_type": str(row.get("cargo_type") or "Other"),
            "active_drivers_count": float(max(0, int(row.get("active_drivers_count") or 0))),
            "nearest_driver_distance_km": float(
                row["nearest_driver_distance_km"]
                if row.get("nearest_driver_distance_km") is not None
                else 999.0
            ),
            "avg_driver_distance_km": float(
                row["avg_driver_distance_km"]
                if row.get("avg_driver_distance_km") is not None
                else 999.0
            ),
            "broker_rating": float(row.get("broker_rating") or 0.0),
            "total_reviews": float(max(0, int(row.get("total_reviews") or 0))),
            "verified_reviews_count": float(max(0, int(row.get("verified_reviews_count") or 0))),
            "total_requests": (
                float(row["total_requests"]) if row.get("total_requests") is not None else np.nan
            ),
            "accepted_requests": float(max(0, int(row.get("accepted_requests") or 0))),
            "completed_requests": float(max(0, int(row.get("completed_requests") or 0))),
            "cancelled_requests": float(max(0, int(row.get("cancelled_requests") or 0))),
            "broker_acceptance_rate": float(row.get("broker_acceptance_rate") or 0.0),
            "broker_completion_rate": float(row.get("broker_completion_rate") or 0.0),
            "broker_cancellation_rate": float(row.get("broker_cancellation_rate") or 0.0),
            "avg_response_time_minutes": float(
                row["avg_response_time_minutes"]
                if row.get("avg_response_time_minutes") is not None
                else -1.0
            ),
            "broker_tenure_days": float(row.get("broker_tenure_days") or 0.0),
            "is_verified": float(row.get("is_verified") or 0.0),
            "shipment_weight_kg": float(max(0.0, float(row.get("shipment_weight_kg") or 0.0))),
            "estimated_trip_distance_km": float(
                max(0.0, float(row.get("estimated_trip_distance_km") or 0.0))
            ),
            "broker_is_online": 1,
            "has_point_in_time_snapshot": bool(row.get("has_point_in_time_snapshot", False)),
            "outcome_category": str(row.get("outcome_category") or ""),
            "request_created_at_utc": row.get("request_created_at_utc") or "",
            "is_successful": int(label),
            "relevance_grade": int(row.get("relevance_grade") if row.get("relevance_grade") is not None else (2 if label == 1 else 0)),
            "eligibility_reason": "eligible"
            if (float(row.get("active_drivers_count") or 0) > 0 and float(row.get("nearest_driver_distance_km") or 999.0) <= 150.0)
            else "partial_snapshot",
            "is_synthetic": False,
            "data_source": "production_firestore",
        }
        cleaned_rows.append(sanitized)

    df_all = pd.DataFrame(cleaned_rows)
    if df_all.empty:
        reasons.append("Zero valid non-synthetic genuine outcome rows remain after cleaning.")
        manifest = {
            "snapshot_version": snapshot_version,
            "created_at_utc": _utc_now_iso(),
            "is_synthetic": False,
            "data_source": "production_firestore",
            "feature_schema_version": FEATURE_SCHEMA_VERSION,
            "raw_count": raw_count,
            "synthetic_filtered": synthetic_filtered,
            "duplicates_filtered": duplicates_filtered,
            "invalid_filtered": invalid_filtered,
            "valid_rows": 0,
            "rejection_reasons": reasons,
        }
        return DatasetBuildResult(False, snapshot_version, None, manifest, reasons)

    # Sort deterministically for reproducibility
    df_all = df_all.sort_values(["request_id", "broker_id"]).reset_index(drop=True)

    # Validate exact feature engineering compatibility with live inference
    X_all = build_feature_matrix(df_all)
    if list(X_all.columns) != MODEL_FEATURE_NAMES:
        reasons.append("Feature matrix column mismatch against live inference schema.")
    if not np.isfinite(X_all.values).all():
        reasons.append("Non-finite values (NaN/Inf) detected in engineered feature matrix.")

    # Missing snapshot audit
    missing_dist_ratio = float((df_all["nearest_driver_distance_km"] >= 900.0).mean())
    if missing_dist_ratio > cfg.max_feature_missing_ratio:
        reasons.append(
            f"Missing point-in-time driver distance ratio ({missing_dist_ratio:.2%}) exceeds "
            f"configured limit ({cfg.max_feature_missing_ratio:.2%})."
        )

    pos_total = int((df_all["is_successful"] == 1).sum())
    neg_total = int((df_all["is_successful"] == 0).sum())
    unique_requests = int(df_all["request_id"].nunique())

    if len(df_all) < cfg.min_total_real_outcomes:
        reasons.append(
            f"Insufficient real outcomes: {len(df_all)} < minimum required {cfg.min_total_real_outcomes}."
        )
    if unique_requests < 10:
        reasons.append(f"Insufficient unique shipment requests ({unique_requests} < 10).")
    if pos_total < cfg.min_evaluation_positive or neg_total < cfg.min_evaluation_negative:
        reasons.append(
            f"Insufficient class diversity for evaluation (pos={pos_total}, neg={neg_total})."
        )

    df_train = df_val = df_test = None
    if unique_requests >= 5 and len(df_all) >= 5:
        gss_test = GroupShuffleSplit(
            n_splits=1, test_size=cfg.test_split_size, random_state=cfg.random_state
        )
        dev_idx, test_idx = next(gss_test.split(df_all, groups=df_all["request_id"]))
        df_dev = df_all.iloc[dev_idx].reset_index(drop=True)
        df_test = df_all.iloc[test_idx].sort_values("request_id").reset_index(drop=True)

        if df_dev["request_id"].nunique() >= 3:
            gss_val = GroupShuffleSplit(
                n_splits=1, test_size=cfg.val_split_size, random_state=cfg.random_state
            )
            tr_idx, val_idx = next(gss_val.split(df_dev, groups=df_dev["request_id"]))
            df_train = df_dev.iloc[tr_idx].sort_values("request_id").reset_index(drop=True)
            df_val = df_dev.iloc[val_idx].sort_values("request_id").reset_index(drop=True)
        else:
            df_train = df_dev
            df_val = df_dev.iloc[0:0].copy()

        # Verify zero leakage across splits
        tr_reqs = set(df_train["request_id"]) if df_train is not None else set()
        val_reqs = set(df_val["request_id"]) if df_val is not None else set()
        te_reqs = set(df_test["request_id"]) if df_test is not None else set()
        if (tr_reqs & te_reqs) or (tr_reqs & val_reqs) or (val_reqs & te_reqs):
            reasons.append("Group split leakage check failed: overlapping request_id across splits.")

        if df_test is None or len(df_test) < cfg.min_evaluation_samples:
            reasons.append(
                f"Insufficient held-out real test samples ({0 if df_test is None else len(df_test)} < {cfg.min_evaluation_samples})."
            )
        elif df_test["is_successful"].nunique() < 2:
            reasons.append("Held-out test split contains only one class; evaluation postponed.")
        elif (
            int((df_test["is_successful"] == 1).sum()) < max(1, cfg.min_evaluation_positive // 5)
            or int((df_test["is_successful"] == 0).sum()) < max(1, cfg.min_evaluation_negative // 5)
        ):
            reasons.append("Held-out test split has too few positive or negative samples.")

        if df_train is None or df_train["is_successful"].nunique() < 2:
            reasons.append("Training split lacks both positive and negative genuine outcomes.")

    manifest: Dict[str, Any] = {
        "snapshot_version": snapshot_version,
        "created_at_utc": _utc_now_iso(),
        "is_synthetic": False,
        "data_source": "production_firestore",
        "feature_schema_version": FEATURE_SCHEMA_VERSION,
        "feature_count": len(MODEL_FEATURE_NAMES),
        "raw_count": raw_count,
        "synthetic_filtered": synthetic_filtered,
        "duplicates_filtered": duplicates_filtered,
        "invalid_filtered": invalid_filtered,
        "valid_rows": int(len(df_all)),
        "unique_requests": unique_requests,
        "positive_outcomes": pos_total,
        "negative_outcomes": neg_total,
        "missing_distance_ratio": round(missing_dist_ratio, 4),
        "splits": {
            "strategy": "GroupShuffleSplit_by_request_id",
            "train_rows": int(len(df_train)) if df_train is not None else 0,
            "val_rows": int(len(df_val)) if df_val is not None else 0,
            "test_rows": int(len(df_test)) if df_test is not None else 0,
            "train_requests": int(df_train["request_id"].nunique()) if df_train is not None else 0,
            "val_requests": int(df_val["request_id"].nunique()) if df_val is not None else 0,
            "test_requests": int(df_test["request_id"].nunique()) if df_test is not None else 0,
        },
        "rejection_reasons": reasons,
    }

    snapshot_dir: Optional[str] = None
    if save_snapshot:
        snapshot_dir = os.path.join(snapshots_root, snapshot_version)
        os.makedirs(snapshot_dir, exist_ok=True)
        csv_bytes = df_all.to_csv(index=False).encode("utf-8")
        manifest["dataset_sha256"] = hashlib.sha256(csv_bytes).hexdigest()
        atomic_write_bytes(os.path.join(snapshot_dir, "outcomes.csv"), csv_bytes)
        atomic_write_json(os.path.join(snapshot_dir, "manifest.json"), manifest)

        if db is not None:
            try:
                cloud_manifest = {**manifest, "outcome_count": len(df_all)}
                with_firestore_retry(
                    lambda: db.collection("MLDatasetSnapshots").document(snapshot_version).set(
                        cloud_manifest, merge=True
                    ),
                    retries=cfg.max_firestore_retries,
                    backoff_seconds=cfg.retry_backoff_seconds,
                    op_name=f"save_dataset_snapshot_{snapshot_version}",
                )
            except Exception as exc:
                logger.warning(f"Failed saving MLDatasetSnapshots metadata: {exc}")

    return DatasetBuildResult(
        valid=len(reasons) == 0,
        snapshot_version=snapshot_version,
        snapshot_dir=snapshot_dir,
        manifest=manifest,
        rejection_reasons=reasons,
        df_all=df_all,
        df_train=df_train,
        df_val=df_val,
        df_test=df_test,
    )
