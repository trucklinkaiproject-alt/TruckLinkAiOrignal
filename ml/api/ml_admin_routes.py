"""
ml/api/ml_admin_routes.py

Authenticated Admin-Only Control Plane & Protected Cron Endpoints for the
TruckLink AI Continuous Learning & Model Retraining Pipeline.

Security guarantees:
- All `/admin/ml/*` routes require `verify_admin_token` (revocation-checked Firebase ID
  token + `admin: true` claim + active `Admins/{uid}` Firestore document).
- `/internal/ml/scheduled-check` requires constant-time `X-ML-Cron-Secret` matching
  `ML_CRON_SECRET` environment variable (fails closed if unconfigured).
- Ordinary users/shippers/drivers/brokers receive 401/403 on all retraining/rollback controls.
"""

from __future__ import annotations

import logging
import os
import secrets
from typing import Any, Callable, Dict, List, Optional

from fastapi import APIRouter, Depends, Header, HTTPException, Query, status
from pydantic import BaseModel, Field

from api.auth import verify_admin_token
from config.retraining_config import RetrainingConfig
from models.artifact_store import ModelArtifactStore
from training.real_data_collector import collect_and_sync_genuine_outcomes
from training.retrain_pipeline import get_pipeline_status_summary, run_retraining_pipeline

logger = logging.getLogger("trucklink.ml.admin_routes")

ml_admin_router = APIRouter(prefix="/admin/ml", tags=["Admin ML Retraining Pipeline"])
ml_internal_router = APIRouter(prefix="/internal/ml", tags=["Internal ML Scheduler"])

# Injected by api.main so hot-reload callbacks & DB getter stay decoupled cleanly
_db_provider: Optional[Callable[[], Any]] = None
_reload_callback: Optional[Callable[[Optional[Dict[str, Any]]], Dict[str, Any]]] = None


def configure_ml_routes(
    *,
    db_provider: Callable[[], Any],
    reload_callback: Callable[[Optional[Dict[str, Any]]], Dict[str, Any]],
) -> None:
    global _db_provider, _reload_callback
    _db_provider = db_provider
    _reload_callback = reload_callback


def _resolve_db() -> Any:
    if _db_provider is not None:
        return _db_provider()
    try:
        import firebase_admin
        from firebase_admin import firestore as fb_firestore

        if firebase_admin._apps:
            return fb_firestore.client()
    except Exception:
        pass
    return None


def _require_db() -> Any:
    db = _resolve_db()
    if db is None:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Firestore database is not connected on this server.",
        )
    return db


def _write_ml_audit_log(
    db: Any,
    admin_ctx: Dict[str, Any],
    action: str,
    target_id: str,
    details: Optional[Dict[str, Any]] = None,
) -> None:
    if db is None:
        return
    try:
        from firebase_admin import firestore as fb_firestore

        ts = fb_firestore.SERVER_TIMESTAMP
    except Exception:
        ts = None

    try:
        db.collection("AuditLogs").add(
            {
                "adminId": admin_ctx.get("uid", ""),
                "adminEmail": admin_ctx.get("email", ""),
                "action": action,
                "targetCollection": "MLPipelineState",
                "targetId": target_id,
                "timestamp": ts,
                "details": details or {},
            }
        )
    except Exception as exc:
        logger.warning(f"Failed writing ML AuditLog ({action}): {exc}")


class TriggerRetrainRequest(BaseModel):
    force: bool = Field(
        default=False,
        description="Bypass count threshold for admin-initiated training; real data quality & comparison gates still apply.",
    )


class RollbackRequest(BaseModel):
    target_version: Optional[str] = Field(
        default=None,
        description="Target version ID (e.g. 'v001'). Defaults to recorded previous working version.",
    )
    reason: str = Field(
        default="manual_admin_rollback",
        min_length=3,
        max_length=250,
    )


class UpdatePipelineConfigRequest(BaseModel):
    retrain_threshold_new_outcomes: Optional[int] = Field(default=None, ge=1, le=100000)
    min_total_real_outcomes: Optional[int] = Field(default=None, ge=10, le=100000)
    min_evaluation_samples: Optional[int] = Field(default=None, ge=10, le=50000)
    candidate_estimator: Optional[str] = Field(default=None)
    auto_retrain_enabled: Optional[bool] = Field(default=None)
    training_timeout_seconds: Optional[int] = Field(default=None, ge=10, le=7200)
    acceptance_criteria: Optional[Dict[str, Any]] = Field(default=None)


@ml_admin_router.get("/status")
def get_ml_pipeline_status(
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    """Returns active model, collected record counters, threshold, lock status, metrics, and rollback history."""
    db = _resolve_db()
    return get_pipeline_status_summary(db=db)


@ml_admin_router.get("/runs")
def get_ml_training_runs(
    limit: int = Query(20, ge=1, le=100),
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    """Returns recent ML retraining run logs ordered newest first."""
    db = _resolve_db()
    if db is None:
        return {"runs": []}
    runs: List[Dict[str, Any]] = []
    try:
        for snap in db.collection("MLTrainingRuns").stream():
            d = snap.to_dict() or {}
            d["run_id"] = d.get("run_id") or snap.id
            runs.append(d)
    except Exception as exc:
        logger.warning(f"Failed listing MLTrainingRuns: {exc}")

    runs.sort(key=lambda r: str(r.get("started_at_utc") or ""), reverse=True)
    return {"runs": runs[:limit]}


@ml_admin_router.get("/versions")
def get_ml_model_versions(
    limit: int = Query(20, ge=1, le=100),
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    """Lists registered model versions and active/rollback state."""
    db = _resolve_db()
    store = ModelArtifactStore(db=db)
    store.ensure_baseline_registered()
    return {
        "active": store.get_active_model_record(),
        "versions": store.list_versions(limit=limit),
    }


@ml_admin_router.post("/sync-outcomes")
def sync_genuine_ml_outcomes(
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    """Idempotently scans finalized Firestore Orders + MLRecommendationEvents and updates eligibility counters."""
    db = _require_db()
    cfg = RetrainingConfig.load(db=db)
    summary = collect_and_sync_genuine_outcomes(db=db, config=cfg)
    _write_ml_audit_log(
        db,
        admin_ctx,
        "ADMIN_SYNC_ML_OUTCOMES",
        "trigger_state",
        summary,
    )
    return summary


@ml_admin_router.post("/trigger-retraining")
def trigger_ml_retraining(
    req: TriggerRetrainRequest,
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    """
    Executes threshold-guarded (or admin-forced) candidate training, real-data evaluation,
    and atomic promotion if and only if acceptance gates pass.
    """
    db = _require_db()
    cfg = RetrainingConfig.load(db=db)
    store = ModelArtifactStore(db=db, storage_bucket_name=cfg.firebase_storage_bucket)

    def _on_activated(active_rec: Dict[str, Any]) -> None:
        if _reload_callback is not None:
            _reload_callback(active_rec)

    res = run_retraining_pipeline(
        db=db,
        config=cfg,
        artifact_store=store,
        force=req.force,
        trigger_source=f"admin:{admin_ctx.get('uid', 'unknown')}",
        on_model_activated=_on_activated,
    )
    _write_ml_audit_log(
        db,
        admin_ctx,
        "ADMIN_TRIGGER_ML_RETRAINING",
        res.get("run_id", "unknown"),
        {
            "force": req.force,
            "status": res.get("status"),
            "active_version": res.get("active_version"),
        },
    )
    return res


@ml_admin_router.post("/rollback")
def rollback_ml_model(
    req: RollbackRequest,
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    """Rolls back the active recommendation model cleanly to a previously validated version."""
    db = _resolve_db()
    cfg = RetrainingConfig.load(db=db)
    store = ModelArtifactStore(db=db, storage_bucket_name=cfg.firebase_storage_bucket)
    store.ensure_baseline_registered()

    try:
        rb = store.rollback_model_version(
            target_version=req.target_version,
            rolled_back_by=str(admin_ctx.get("email") or admin_ctx.get("uid") or "admin"),
            reason=req.reason,
        )
    except ValueError as ve:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail=str(ve))
    except FileNotFoundError as fnf:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=str(fnf))

    reload_info = {}
    if _reload_callback is not None:
        reload_info = _reload_callback(rb["active_record"])

    if db is not None:
        _write_ml_audit_log(
            db,
            admin_ctx,
            "ADMIN_ROLLBACK_ML_MODEL",
            rb["active_record"].get("active_version", "unknown"),
            rb["rollback_event"],
        )

    return {
        "success": True,
        "rollback": rb["rollback_event"],
        "active_model": rb["active_record"],
        "reload": reload_info,
    }


@ml_admin_router.post("/reload")
def reload_active_model(
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    """Synchronizes local artifact cache with Firestore active_model and hot-reloads inference engine."""
    if _reload_callback is None:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Reload handler is not registered.",
        )
    return _reload_callback(None)


@ml_admin_router.patch("/config")
def update_ml_pipeline_config(
    req: UpdatePipelineConfigRequest,
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    """Updates configurable retraining threshold or acceptance criteria in `MLPipelineState/config`."""
    db = _require_db()
    patch = {k: v for k, v in req.model_dump().items() if v is not None}
    if "candidate_estimator" in patch:
        est = str(patch["candidate_estimator"]).strip().lower()
        if est not in ("random_forest", "hist_gradient_boosting", "auto"):
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="candidate_estimator must be 'random_forest', 'hist_gradient_boosting', or 'auto'.",
            )
        patch["candidate_estimator"] = est

    db.collection("MLPipelineState").document("config").set(patch, merge=True)
    updated_cfg = RetrainingConfig.load(db=db).to_dict()
    _write_ml_audit_log(db, admin_ctx, "ADMIN_UPDATE_ML_CONFIG", "config", patch)
    return {"success": True, "config": updated_cfg}


@ml_internal_router.post("/scheduled-check")
def scheduled_retrain_check(
    x_ml_cron_secret: Optional[str] = Header(None, alias="X-ML-Cron-Secret"),
):
    """
    Cron/GitHub-Actions webhook endpoint verifying genuine outcomes and triggering retraining
    strictly when threshold >= retrain_threshold_new_outcomes and no lock is held.
    Protected by constant-time `ML_CRON_SECRET`.
    """
    expected = (os.getenv("ML_CRON_SECRET") or "").strip()
    if not expected:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Scheduled cron trigger secret is not configured on this server.",
        )
    if not x_ml_cron_secret or not secrets.compare_digest(x_ml_cron_secret.strip(), expected):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Unauthorized cron trigger secret.",
        )

    db = _require_db()
    cfg = RetrainingConfig.load(db=db)
    if not cfg.auto_retrain_enabled:
        return {"success": True, "status": "auto_retrain_disabled"}

    store = ModelArtifactStore(db=db, storage_bucket_name=cfg.firebase_storage_bucket)

    def _on_activated(active_rec: Dict[str, Any]) -> None:
        if _reload_callback is not None:
            _reload_callback(active_rec)

    return run_retraining_pipeline(
        db=db,
        config=cfg,
        artifact_store=store,
        force=False,
        trigger_source="scheduled_cron",
        on_model_activated=_on_activated,
    )
