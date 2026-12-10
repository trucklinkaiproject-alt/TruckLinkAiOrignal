"""
ml/api/main.py

FastAPI Application for TruckLink AI Broker Recommendations &
Admin-Managed Account Services.
Runs 100% locally / Render Free Tier with FOSS Python packages.
"""

import os
import sys
import time
import logging
import threading
from collections import deque
from contextlib import asynccontextmanager
from datetime import datetime, timezone
from typing import Dict, Any, List, Optional
from fastapi import FastAPI, Depends, HTTPException, Request, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from google.api_core.exceptions import TooManyRequests
from dotenv import load_dotenv

# Ensure ml root directory is on PYTHONPATH
ML_ROOT = os.path.dirname(os.path.dirname(__file__))
if ML_ROOT not in sys.path:
    sys.path.insert(0, ML_ROOT)

load_dotenv()

from training.feature_engineering import CANONICAL_VEHICLE_TYPES
from config.ranking_weights import get_ranking_weights_percent
from inference.recommender import BrokerRecommender
from api.schemas import (
    RecommendationRequest,
    RecommendationResponse,
    HealthResponse,
    BrokerRecommendationItem,
)
from api.auth import verify_firebase_token
from api.firestore_repository import FirestoreRepository
from api.admin_routes import router as admin_router
from api.ml_admin_routes import (
    ml_admin_router,
    ml_internal_router,
    configure_ml_routes,
)
from api.ai_data_routes import ai_data_router, configure_ai_data_routes
from api.firestore_errors import QUOTA_MESSAGE
from config.retraining_config import RetrainingConfig
from models.artifact_store import ModelArtifactStore

logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(levelname)s] %(name)s: %(message)s")
logger = logging.getLogger("trucklink.api")

# Thread-safe hot-reload guard and singletons
_model_lock = threading.RLock()
_auto_check_lock = threading.Lock()
_last_registry_poll_monotonic: float = 0.0
_last_auto_check_monotonic: float = 0.0
recommender: BrokerRecommender = None
repository: FirestoreRepository = None


def _get_recommender_snapshot() -> Optional[BrokerRecommender]:
    with _model_lock:
        return recommender


def _build_recommender_instance() -> BrokerRecommender:
    model_path = os.getenv("MODEL_ARTIFACT_PATH", os.path.join(ML_ROOT, "models", "broker_recommender.pkl"))
    schema_path = os.getenv("FEATURE_SCHEMA_PATH", os.path.join(ML_ROOT, "models", "feature_schema.json"))
    meta_path = os.getenv("MODEL_METADATA_PATH", os.path.join(ML_ROOT, "models", "model_metadata.json"))

    max_dist = float(os.getenv("MAX_ACCEPTABLE_DRIVER_DISTANCE_KM", "150.0"))
    # Product decision: return exactly ONE broker (the top-ranked eligible
    # one). Not configurable on purpose so it cannot silently change.
    top_k = 1

    return BrokerRecommender(
        model_path=model_path,
        schema_path=schema_path,
        meta_path=meta_path,
        max_driver_distance_km=max_dist,
        top_k=top_k,
    )


def reload_active_recommender(active_record: Optional[Dict[str, Any]] = None) -> Dict[str, Any]:
    """Safely downloads (if remote changed) and atomically hot-swaps the active model instance."""
    global recommender
    db = repository.db if (repository is not None and repository.is_connected) else None
    try:
        store = ModelArtifactStore(db=db)
        if db is not None:
            store.sync_active_version_to_local()
        new_rec = _build_recommender_instance()
        if new_rec.model is None:
            raise RuntimeError("Reloaded model object is None.")
        with _model_lock:
            recommender = new_rec
        return {
            "reloaded": True,
            "model_version": new_rec.metadata.get("version", "2.0.0"),
            "artifact_version": new_rec.metadata.get("artifact_version", "v001"),
            "model_type": new_rec.metadata.get("model_type", "RandomForestClassifier"),
        }
    except Exception as exc:
        logger.error(f"Safe model hot-reload failed; keeping current model active: {exc}")
        cur = _get_recommender_snapshot()
        return {
            "reloaded": False,
            "error": str(exc),
            "model_version": cur.metadata.get("version", "2.0.0") if cur else "unknown",
        }


def _maybe_refresh_recommender_from_registry() -> None:
    """Throttled non-disruptive check so external worker promotions propagate to Render workers."""
    global _last_registry_poll_monotonic
    if repository is None or not repository.is_connected or getattr(repository, "db", None) is None:
        return
    poll_interval = float(os.getenv("ML_ACTIVE_MODEL_POLL_SECONDS", "60"))
    now_mono = time.monotonic()
    if (now_mono - _last_registry_poll_monotonic) < poll_interval:
        return
    _last_registry_poll_monotonic = now_mono
    try:
        store = ModelArtifactStore(db=repository.db)
        updated = store.sync_active_version_to_local()
        if updated:
            logger.info(f"Detected newly active model '{updated.get('active_version')}'; hot-reloading...")
            reload_active_recommender()
    except Exception as exc:
        logger.debug(f"Registry poll notice: {exc}")


def _schedule_auto_outcome_check_in_background(*, require_production: bool = True) -> bool:
    """
    Triggers a non-blocking periodic background sync & threshold-guarded retraining check
    using persistent Firestore timestamps/locks so automatic retraining operates without
    manual cron configuration when the Render service handles traffic.
    """
    global _last_auto_check_monotonic
    if require_production and os.getenv("ENVIRONMENT", "production").strip().lower() != "production":
        return False
    if repository is None or not repository.is_connected or getattr(repository, "db", None) is None:
        return False
    # Off by default (audit APP-18): retraining inside the 512 MB Render web
    # process competes with live requests. Use the scheduled GitHub Action
    # (/internal/ml/scheduled-check) or an explicit opt-in instead.
    if os.getenv("ML_AUTO_RETRAIN_ENABLED", "false").strip().lower() not in ("1", "true", "yes", "on"):
        return False

    cooldown_secs = float(os.getenv("ML_AUTO_CHECK_INTERVAL_SECONDS", "3600"))
    now_mono = time.monotonic()
    if _last_auto_check_monotonic > 0.0 and (now_mono - _last_auto_check_monotonic) < cooldown_secs:
        return False
    if not _auto_check_lock.acquire(blocking=False):
        return False

    _last_auto_check_monotonic = now_mono
    db = repository.db

    def _worker():
        try:
            # Check persistent Firestore last_sync_at_utc across container restarts
            try:
                ts_snap = db.collection("MLPipelineState").document("trigger_state").get()
                if ts_snap and getattr(ts_snap, "exists", False):
                    raw_last = (ts_snap.to_dict() or {}).get("last_sync_at_utc")
                    if isinstance(raw_last, str) and raw_last.strip():
                        last_dt = datetime.fromisoformat(raw_last.strip().replace("Z", "+00:00"))
                        if last_dt.tzinfo is None:
                            last_dt = last_dt.replace(tzinfo=timezone.utc)
                        age = (datetime.now(timezone.utc) - last_dt).total_seconds()
                        if age < cooldown_secs:
                            return
            except Exception:
                pass

            from training.retrain_pipeline import run_retraining_pipeline

            run_retraining_pipeline(
                db=db,
                force=False,
                trigger_source="production_auto_monitor",
                on_model_activated=lambda rec: reload_active_recommender(rec),
            )
        except Exception as exc:
            logger.debug(f"Background auto-check notice: {exc}")
        finally:
            if _auto_check_lock.locked():
                try:
                    _auto_check_lock.release()
                except RuntimeError:
                    pass

    t = threading.Thread(target=_worker, name="ml-auto-check", daemon=True)
    t.start()
    return True


def init_services():
    global recommender, repository
    if repository is None:
        repository = FirestoreRepository()
        logger.info(f"Firestore Repository initialized. Connected: {repository.is_connected}")

    with _model_lock:
        if recommender is None:
            logger.info("Initializing TruckLink AI Broker Recommendation Service...")
            try:
                db = repository.db if (repository is not None and repository.is_connected) else None
                store = ModelArtifactStore(db=db)
                store.ensure_baseline_registered()
                if db is not None:
                    store.sync_active_version_to_local()
            except Exception as exc:
                logger.warning(f"Registry sync during startup notice: {exc}")

            recommender = _build_recommender_instance()
            logger.info(
                f"Loaded ML model '{recommender.metadata.get('model_type')}' "
                f"(v{recommender.metadata.get('version', '2.0.0')})"
            )

    configure_ml_routes(
        db_provider=lambda: repository.db if (repository is not None and repository.is_connected) else None,
        reload_callback=reload_active_recommender,
    )
    configure_ai_data_routes(
        db_provider=lambda: repository.db if (repository is not None and repository.is_connected) else None,
    )


@asynccontextmanager
async def lifespan(app: FastAPI):
    init_services()
    _schedule_auto_outcome_check_in_background()
    yield


app = FastAPI(
    title="TruckLink AI - Broker Recommendation & Admin Engine",
    description="FOSS AI Broker Recommendation & Secure Admin Management Microservice for TruckLink AI",
    version="2.0.0",
    lifespan=lifespan,
)

# CORS (audit APP-12). Clients authenticate with a Bearer ID token, never
# cookies, so credentials are disabled. Browser origins: the Vercel-hosted
# Flutter web app / Admin Panel and local development; override with a
# comma-separated CORS_ALLOWED_ORIGINS. Native mobile apps are unaffected.
_cors_origins = [o.strip() for o in os.getenv("CORS_ALLOWED_ORIGINS", "").split(",") if o.strip()]
app.add_middleware(
    CORSMiddleware,
    allow_origins=_cors_origins,
    allow_origin_regex=None if _cors_origins else r"https://[a-z0-9-]+\.vercel\.app|http://(localhost|127\.0\.0\.1)(:\d+)?",
    allow_credentials=False,
    allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type", "Accept", "x-ml-cron-secret"],
    expose_headers=["Content-Disposition", "X-Export-Row-Count", "X-Export-Generated-At"],
)


# ── Lightweight in-memory rate limiting (audit APP-12) ──────────────────────
# Per-process sliding window; enough to stop a single client hammering the
# free-tier instance without adding a dependency.
_rate_lock = threading.Lock()
_rate_windows: Dict[str, deque] = {}


def _rate_limited(key: str, limit: int, window_seconds: float = 60.0) -> bool:
    now = time.monotonic()
    with _rate_lock:
        q = _rate_windows.setdefault(key, deque())
        while q and now - q[0] > window_seconds:
            q.popleft()
        if len(q) >= limit:
            return True
        q.append(now)
        if len(_rate_windows) > 10000:  # bound memory
            for k in [k for k, v in _rate_windows.items() if not v][:5000]:
                _rate_windows.pop(k, None)
        return False


def enforce_recommend_rate_limit(request: Request, uid: str) -> None:
    limit = int(os.getenv("RECOMMEND_RATE_LIMIT_PER_MINUTE", "20"))
    client_ip = request.client.host if request.client else "unknown"
    if _rate_limited(f"uid:{uid}", limit) or _rate_limited(f"ip:{client_ip}", limit * 3):
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail="Too many recommendation requests. Please wait a minute and try again.",
        )

# Mount Admin Broker, Driver & ML Retraining routes
app.include_router(admin_router)
app.include_router(ml_admin_router)
app.include_router(ml_internal_router)
app.include_router(ai_data_router)


@app.exception_handler(TooManyRequests)
async def _firestore_quota_handler(request: Request, exc: TooManyRequests):
    """Admin routes: report an exhausted Firestore quota as 429 instead of a bare 500."""
    logger.warning(f"Firestore quota exhausted on {request.url.path}")
    if request.url.path.startswith("/admin"):
        return JSONResponse(status_code=429, content={"detail": QUOTA_MESSAGE})
    return JSONResponse(status_code=500, content={"detail": "Internal Server Error"})

# Auto-initialize on import so TestClient works seamlessly
init_services()


@app.get("/health", response_model=HealthResponse)
def health_check():
    """Returns service health, model version, active weights, and Firestore connectivity."""
    _maybe_refresh_recommender_from_registry()
    active_rec = _get_recommender_snapshot()
    return HealthResponse(
        status="healthy",
        model_loaded=active_rec is not None and active_rec.model is not None,
        model_version=str(active_rec.metadata.get("version", "2.0.0")) if active_rec else "unknown",
        artifact_version=str(active_rec.metadata.get("artifact_version", "v001")) if active_rec else None,
        model_type=active_rec.metadata.get("model_type", "RandomForestClassifier") if active_rec else None,
        firestore_connected=repository.is_connected if repository else False,
        canonical_vehicle_types=CANONICAL_VEHICLE_TYPES,
        ranking_weights_percent=get_ranking_weights_percent(
            active_rec.ranking_weights if active_rec else None
        ),
        ranking_strategy=getattr(active_rec, "ranking_strategy", None) if active_rec else None,
        hybrid_weights_percent=(
            {k: round(float(v) * 100, 2) for k, v in active_rec.hybrid_weights.items()}
            if active_rec is not None and getattr(active_rec, "hybrid_weights", None)
            else None
        ),
    )


@app.get("/ready")
def readiness_check():
    """
    Readiness probe for cloud orchestrators (Render, Kubernetes).
    Returns 200 OK only if the ML model is fully loaded and ready for inference.
    """
    active_rec = _get_recommender_snapshot()
    if active_rec is None or active_rec.model is None:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Model is not ready or failed to load.",
        )
    return {
        "status": "ready",
        "model_loaded": True,
        "model_version": str(active_rec.metadata.get("version", "2.0.0")),
        "artifact_version": str(active_rec.metadata.get("artifact_version", "v001")),
        "model_type": active_rec.metadata.get("model_type", "RandomForestClassifier"),
        "firestore_connected": repository.is_connected if repository else False,
    }


@app.post("/recommend", response_model=RecommendationResponse)
def recommend_brokers(
    req: RecommendationRequest,
    request: Request,
    authenticated_uid: str = Depends(verify_firebase_token),
):
    """
    Ranks eligible genuine brokers for an incoming shipment request.
    1. Fetches active/online brokers from Firestore.
    2. Verifies each broker has >= 1 active, available driver matching required_vehicle_type with live GPS.
    3. If ZERO eligible brokers exist: skips ML inference completely (`ai_executed=False`).
    4. Otherwise runs the trained ranking model and returns up to TOP K (default 1) ranked genuine broker(s).
    """
    logger.info(
        f"Recommendation request from user={authenticated_uid}: "
        f"pickup=({req.pickup_lat}, {req.pickup_lng}), vehicle={req.required_vehicle_type}"
    )

    enforce_recommend_rate_limit(request, authenticated_uid or "anonymous")

    _maybe_refresh_recommender_from_registry()
    active_rec = _get_recommender_snapshot()

    if active_rec is None:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Recommendation model is not initialized.",
        )

    # 1. Fetch active, online brokers from Firestore
    brokers = repository.fetch_active_brokers()

    if not brokers:
        logger.warning("No active online brokers found in Firestore repository. Skipping AI inference.")
        return RecommendationResponse(
            success=True,
            count=0,
            total_eligible_brokers=0,
            ai_executed=False,
            recommendations=[],
            model_version=str(active_rec.metadata.get("version", "2.0.0")),
            ranking_weights_percent=get_ranking_weights_percent(active_rec.ranking_weights),
            message=(
                "No suitable broker available for the selected vehicle type. "
                "Currently, no online broker has an available driver for this vehicle type. "
                "Please try another vehicle type or check again later."
            ),
        )

    # 2. Fetch driver fleet & active ride IDs so busy drivers are never treated as available
    active_ride_driver_ids = set()
    if hasattr(repository, "fetch_active_ride_driver_ids") and callable(repository.fetch_active_ride_driver_ids):
        try:
            raw_ids = repository.fetch_active_ride_driver_ids()
            if isinstance(raw_ids, (set, list, tuple)):
                active_ride_driver_ids = set(raw_ids)
        except Exception:
            active_ride_driver_ids = set()

    active_orders_by_broker: Dict[str, int] = {}
    if hasattr(repository, "fetch_active_order_counts_by_broker") and callable(repository.fetch_active_order_counts_by_broker):
        try:
            raw_counts = repository.fetch_active_order_counts_by_broker()
            if isinstance(raw_counts, dict):
                active_orders_by_broker = {str(k): int(v) for k, v in raw_counts.items()}
        except Exception:
            active_orders_by_broker = {}

    broker_drivers_map: Dict[str, List[Dict[str, Any]]] = {}
    # Bulk-load every broker's drivers in a handful of queries instead of
    # ~3 Firestore queries per broker (audit APP-13).
    bulk_drivers: Optional[Dict[str, List[Dict[str, Any]]]] = None
    if isinstance(repository, FirestoreRepository):
        try:
            bulk_drivers = repository.fetch_drivers_for_brokers(
                [str(b.get("id") or b.get("broker_id") or "") for b in brokers]
            )
        except Exception as bulk_err:
            logger.warning(f"Bulk driver fetch failed; using per-broker reads: {bulk_err}")
            bulk_drivers = None
    for b in brokers:
        b_id = b.get("id") or b.get("broker_id") or ""
        if b_id:
            if b_id in active_orders_by_broker:
                b["active_orders_count"] = active_orders_by_broker[b_id]
            if bulk_drivers is not None:
                drivers = bulk_drivers.get(b_id) or []
            else:
                drivers = repository.fetch_broker_drivers(b_id) or []
            if active_ride_driver_ids:
                for drv in drivers:
                    d_id = str(drv.get("id") or drv.get("driver_id") or drv.get("uid") or "").strip()
                    if d_id and d_id in active_ride_driver_ids:
                        drv["has_active_ride"] = True
            broker_drivers_map[b_id] = drivers

    # 3. Pre-filter candidates and execute ML inference only if >= 1 eligible broker exists
    try:
        outcome = active_rec.recommend_brokers_with_meta(
            pickup_lat=req.pickup_lat,
            pickup_lng=req.pickup_lng,
            required_vehicle_type=req.required_vehicle_type,
            brokers_data=brokers,
            broker_drivers_map=broker_drivers_map,
            cargo_type=req.cargo_type,
            weight=req.weight,
            drop_lat=req.drop_lat,
            drop_lng=req.drop_lng,
            include_candidate_snapshots=True,
        )
    except ValueError as ve:
        raise HTTPException(status_code=status.HTTP_422_UNPROCESSABLE_ENTITY, detail=str(ve))
    except Exception as e:
        # Never leak internals to clients (audit APP-12); details stay in logs.
        logger.error(f"Inference error: {e}", exc_info=True)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Recommendation engine error. Please try again shortly.",
        )

    items = [BrokerRecommendationItem(**r) for r in outcome["recommendations"]]
    total_eligible = outcome["total_eligible_brokers"]
    ai_executed = outcome["ai_executed"]
    active_model_ver = str(active_rec.metadata.get("version", "2.0.0"))

    # Log non-PII recommendation candidate snapshot for genuine outcome tracking
    if (
        ai_executed
        and req.request_id
        and repository is not None
        and getattr(repository, "db", None) is not None
        and hasattr(repository, "log_recommendation_event")
    ):
        try:
            repository.log_recommendation_event(
                request_id=req.request_id,
                user_uid=authenticated_uid or req.user_uid,
                pickup_lat=req.pickup_lat,
                pickup_lng=req.pickup_lng,
                drop_lat=req.drop_lat,
                drop_lng=req.drop_lng,
                required_vehicle_type=req.required_vehicle_type,
                cargo_type=req.cargo_type,
                weight=req.weight,
                quantity=req.quantity,
                model_version=active_model_ver,
                candidates=outcome.get("candidate_rows") or [],
                ranked_results=outcome.get("all_ranked_results") or outcome["recommendations"],
            )
        except Exception as log_err:
            logger.debug(f"Non-blocking recommendation event log skipped: {log_err}")

    _schedule_auto_outcome_check_in_background()

    message = None
    if not items:
        message = (
            "No suitable broker available for the selected vehicle type. "
            "Currently, no broker has an available driver for this vehicle type. "
            "Please try another vehicle type or check again later."
        )

    return RecommendationResponse(
        success=True,
        count=len(items),
        total_eligible_brokers=total_eligible,
        ai_executed=ai_executed,
        recommendations=items,
        model_version=active_model_ver,
        ranking_weights_percent=get_ranking_weights_percent(active_rec.ranking_weights),
        message=message,
    )


if __name__ == "__main__":
    import uvicorn
    port = int(os.getenv("PORT", "8000"))
    logger.info(f"Starting TruckLink AI API server on 0.0.0.0:{port}...")
    app_target = "ml.api.main:app" if os.path.exists("ml") else "api.main:app"
    uvicorn.run(app_target, host="0.0.0.0", port=port, reload=False)
