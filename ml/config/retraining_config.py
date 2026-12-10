"""
ml/config/retraining_config.py

Centralized, configurable settings and promotion acceptance criteria for the
TruckLink AI Automated ML Model Retraining & Continuous Learning Pipeline.

All thresholds and runtime options can be overridden via environment variables
or Firestore `MLPipelineState/config` without modifying code.
"""

from __future__ import annotations

import os
import time
import logging
from dataclasses import dataclass, field, asdict
from typing import Any, Callable, Dict, Optional, TypeVar

logger = logging.getLogger("trucklink.retrain.config")

T = TypeVar("T")


def _env_int(name: str, default: int, minimum: int = 0) -> int:
    raw = os.getenv(name)
    if raw is None or not raw.strip():
        return default
    try:
        return max(minimum, int(raw.strip()))
    except ValueError:
        logger.warning(f"Invalid integer env var {name}={raw!r}; using default {default}")
        return default


def _env_float(name: str, default: float, minimum: float = 0.0) -> float:
    raw = os.getenv(name)
    if raw is None or not raw.strip():
        return default
    try:
        return max(minimum, float(raw.strip()))
    except ValueError:
        logger.warning(f"Invalid float env var {name}={raw!r}; using default {default}")
        return default


def _env_bool(name: str, default: bool) -> bool:
    raw = os.getenv(name)
    if raw is None or not raw.strip():
        return default
    return raw.strip().lower() in ("1", "true", "yes", "on")


@dataclass
class PromotionCriteria:
    """
    Multi-metric acceptance gate preventing accuracy-only promotion and guaranteeing
    no regression against the active production model on real-world evaluation splits.
    """

    min_roc_auc: float = 0.65
    min_pr_auc: float = 0.50
    min_precision: float = 0.50
    min_recall: float = 0.50
    min_f1: float = 0.55
    min_precision_at_1: float = 0.50
    min_ndcg_at_1: float = 0.50
    max_metric_regression: float = 0.005
    # Floor; the pipeline also raises it to the test-split noise level (ML-09).
    min_primary_improvement: float = 0.02
    require_ranking_metrics_if_groups_present: bool = True

    @classmethod
    def from_env(cls, overrides: Optional[Dict[str, Any]] = None) -> "PromotionCriteria":
        cfg = cls(
            min_roc_auc=_env_float("ML_MIN_ROC_AUC", 0.65),
            min_pr_auc=_env_float("ML_MIN_PR_AUC", 0.50),
            min_precision=_env_float("ML_MIN_PRECISION", 0.50),
            min_recall=_env_float("ML_MIN_RECALL", 0.50),
            min_f1=_env_float("ML_MIN_F1", 0.55),
            min_precision_at_1=_env_float("ML_MIN_PRECISION_AT_1", 0.50),
            min_ndcg_at_1=_env_float("ML_MIN_NDCG_AT_1", 0.50),
            max_metric_regression=_env_float("ML_MAX_METRIC_REGRESSION", 0.005),
            min_primary_improvement=_env_float("ML_MIN_PRIMARY_IMPROVEMENT", 0.02),
        )
        if overrides:
            for key, val in overrides.items():
                if hasattr(cfg, key) and val is not None:
                    cur = getattr(cfg, key)
                    if isinstance(cur, bool):
                        setattr(cfg, key, bool(val))
                    elif isinstance(cur, float):
                        setattr(cfg, key, float(val))
                    elif isinstance(cur, int):
                        setattr(cfg, key, int(val))
        return cfg

    def to_dict(self) -> Dict[str, Any]:
        return asdict(self)


@dataclass
class RetrainingConfig:
    """Runtime configuration for outcome collection, triggering, training, and deployment."""

    retrain_threshold_new_outcomes: int = 500
    min_total_real_outcomes: int = 500
    min_evaluation_samples: int = 100
    min_evaluation_positive: int = 15
    min_evaluation_negative: int = 15
    min_evaluation_ranking_groups: int = 20
    max_feature_missing_ratio: float = 0.35
    candidate_estimator: str = "random_forest"
    top_k: int = 1
    test_split_size: float = 0.20
    val_split_size: float = 0.1875
    random_state: int = 42
    training_timeout_seconds: int = 600
    lock_ttl_seconds: int = 1200
    active_model_poll_seconds: int = 60
    auto_retrain_enabled: bool = True
    max_firestore_retries: int = 3
    retry_backoff_seconds: float = 0.5
    firebase_storage_bucket: str = ""
    acceptance_criteria: PromotionCriteria = field(default_factory=PromotionCriteria)

    @classmethod
    def load(
        cls,
        db: Any = None,
        overrides: Optional[Dict[str, Any]] = None,
    ) -> "RetrainingConfig":
        """Loads env defaults first, then optional Firestore `MLPipelineState/config`, then explicit overrides."""
        est = os.getenv("ML_CANDIDATE_ESTIMATOR", "random_forest").strip().lower()
        if est not in ("random_forest", "hist_gradient_boosting", "auto"):
            logger.warning(f"Unsupported ML_CANDIDATE_ESTIMATOR={est!r}; falling back to 'random_forest'")
            est = "random_forest"

        cfg = cls(
            retrain_threshold_new_outcomes=_env_int("ML_RETRAIN_THRESHOLD", 500, minimum=1),
            min_total_real_outcomes=_env_int("ML_MIN_TOTAL_OUTCOMES", 500, minimum=1),
            min_evaluation_samples=_env_int("ML_MIN_EVAL_SAMPLES", 100, minimum=10),
            min_evaluation_positive=_env_int("ML_MIN_EVAL_POSITIVE", 15, minimum=1),
            min_evaluation_negative=_env_int("ML_MIN_EVAL_NEGATIVE", 15, minimum=1),
            min_evaluation_ranking_groups=_env_int("ML_MIN_EVAL_RANKING_GROUPS", 20, minimum=1),
            max_feature_missing_ratio=min(1.0, _env_float("ML_MAX_FEATURE_MISSING_RATIO", 0.35)),
            candidate_estimator=est,
            top_k=max(1, _env_int("TOP_K_RECOMMENDATIONS", 1, minimum=1)),
            test_split_size=min(0.45, max(0.10, _env_float("ML_TEST_SPLIT_SIZE", 0.20, minimum=0.10))),
            val_split_size=min(0.45, max(0.10, _env_float("ML_VAL_SPLIT_SIZE", 0.1875, minimum=0.10))),
            random_state=_env_int("ML_RANDOM_STATE", 42, minimum=0),
            training_timeout_seconds=_env_int("ML_TRAINING_TIMEOUT_SECONDS", 600, minimum=5),
            lock_ttl_seconds=_env_int("ML_TRAINING_LOCK_TTL_SECONDS", 1200, minimum=30),
            active_model_poll_seconds=_env_int("ML_ACTIVE_MODEL_POLL_SECONDS", 60, minimum=5),
            auto_retrain_enabled=_env_bool("ML_AUTO_RETRAIN_ENABLED", True),
            max_firestore_retries=_env_int("ML_FIRESTORE_RETRIES", 3, minimum=1),
            retry_backoff_seconds=_env_float("ML_RETRY_BACKOFF_SECONDS", 0.5, minimum=0.0),
            firebase_storage_bucket=os.getenv("ML_ARTIFACT_STORAGE_BUCKET", "").strip(),
            acceptance_criteria=PromotionCriteria.from_env(),
        )

        # Optional Firestore runtime overrides (allows tuning threshold cleanly without redeploys)
        if db is not None:
            try:
                snap = db.collection("MLPipelineState").document("config").get()
                if snap and getattr(snap, "exists", False):
                    fs_data = snap.to_dict() or {}
                    cls._apply_dict(cfg, fs_data)
            except Exception as exc:
                logger.debug(f"Firestore MLPipelineState/config read notice: {exc}")

        if overrides:
            cls._apply_dict(cfg, overrides)

        return cfg

    @staticmethod
    def _apply_dict(cfg: "RetrainingConfig", data: Dict[str, Any]) -> None:
        if not isinstance(data, dict):
            return
        criteria_override = data.get("acceptance_criteria")
        if isinstance(criteria_override, dict):
            cfg.acceptance_criteria = PromotionCriteria.from_env(
                {**cfg.acceptance_criteria.to_dict(), **criteria_override}
            )
        for key, val in data.items():
            if key == "acceptance_criteria" or val is None or not hasattr(cfg, key):
                continue
            cur = getattr(cfg, key)
            if key == "candidate_estimator":
                est = str(val).strip().lower()
                if est in ("random_forest", "hist_gradient_boosting", "auto"):
                    setattr(cfg, key, est)
            elif isinstance(cur, bool):
                setattr(cfg, key, bool(val))
            elif isinstance(cur, int):
                setattr(cfg, key, max(1 if key != "random_state" else 0, int(val)))
            elif isinstance(cur, float):
                setattr(cfg, key, float(val))
            elif isinstance(cur, str):
                setattr(cfg, key, str(val).strip())

    def to_dict(self) -> Dict[str, Any]:
        d = asdict(self)
        return d


def with_firestore_retry(
    operation: Callable[[], T],
    *,
    retries: int = 3,
    backoff_seconds: float = 0.5,
    op_name: str = "firestore_op",
) -> T:
    """Executes a callable with bounded exponential backoff for transient Firestore/network failures."""
    last_err: Optional[Exception] = None
    attempts = max(1, int(retries))
    for attempt in range(1, attempts + 1):
        try:
            return operation()
        except Exception as exc:
            last_err = exc
            if attempt >= attempts:
                break
            sleep_for = backoff_seconds * (2 ** (attempt - 1))
            logger.warning(
                f"{op_name} transient failure (attempt {attempt}/{attempts}): {exc}. Retrying in {sleep_for:.2f}s"
            )
            if sleep_for > 0:
                time.sleep(sleep_for)
    assert last_err is not None
    raise last_err
