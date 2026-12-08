"""
ml/api/main.py

FastAPI Application for TruckLink AI Broker Recommendations &
Admin-Managed Account Services.
Runs 100% locally / Render Free Tier with FOSS Python packages.
"""

import os
import sys
import logging
from contextlib import asynccontextmanager
from typing import Dict, Any, List
from fastapi import FastAPI, Depends, HTTPException, status
from fastapi.middleware.cors import CORSMiddleware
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

logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(levelname)s] %(name)s: %(message)s")
logger = logging.getLogger("trucklink.api")

# Initialize singletons
recommender: BrokerRecommender = None
repository: FirestoreRepository = None


def init_services():
    global recommender, repository
    if recommender is None:
        logger.info("Initializing TruckLink AI Broker Recommendation Service...")
        model_path = os.getenv("MODEL_ARTIFACT_PATH", os.path.join(ML_ROOT, "models", "broker_recommender.pkl"))
        schema_path = os.getenv("FEATURE_SCHEMA_PATH", os.path.join(ML_ROOT, "models", "feature_schema.json"))
        meta_path = os.getenv("MODEL_METADATA_PATH", os.path.join(ML_ROOT, "models", "model_metadata.json"))

        max_dist = float(os.getenv("MAX_ACCEPTABLE_DRIVER_DISTANCE_KM", "150.0"))
        top_k = min(1, max(1, int(os.getenv("TOP_K_RECOMMENDATIONS", "1"))))

        recommender = BrokerRecommender(
            model_path=model_path,
            schema_path=schema_path,
            meta_path=meta_path,
            max_driver_distance_km=max_dist,
            top_k=top_k,
        )
        logger.info(f"Loaded ML model '{recommender.metadata.get('model_type')}' (v{recommender.metadata.get('version', '2.0.0')})")

    if repository is None:
        repository = FirestoreRepository()
        logger.info(f"Firestore Repository initialized. Connected: {repository.is_connected}")


@asynccontextmanager
async def lifespan(app: FastAPI):
    init_services()
    yield


app = FastAPI(
    title="TruckLink AI - Broker Recommendation & Admin Engine",
    description="FOSS AI Broker Recommendation & Secure Admin Management Microservice for TruckLink AI",
    version="2.0.0",
    lifespan=lifespan,
)

# Enable CORS for Flutter mobile, web, and React Admin Panel clients
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Mount Admin Broker & Driver Management routes
app.include_router(admin_router)

# Auto-initialize on import so TestClient works seamlessly
init_services()


@app.get("/health", response_model=HealthResponse)
def health_check():
    """Returns service health, model version, active weights, and Firestore connectivity."""
    return HealthResponse(
        status="healthy",
        model_loaded=recommender is not None and recommender.model is not None,
        model_version=recommender.metadata.get("version", "2.0.0") if recommender else "unknown",
        model_type=recommender.metadata.get("model_type", "RandomForestClassifier") if recommender else None,
        firestore_connected=repository.is_connected if repository else False,
        canonical_vehicle_types=CANONICAL_VEHICLE_TYPES,
        ranking_weights_percent=get_ranking_weights_percent(
            recommender.ranking_weights if recommender else None
        ),
    )


@app.get("/ready")
def readiness_check():
    """
    Readiness probe for cloud orchestrators (Render, Kubernetes).
    Returns 200 OK only if the ML model is fully loaded and ready for inference.
    """
    if recommender is None or recommender.model is None:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Model is not ready or failed to load.",
        )
    return {
        "status": "ready",
        "model_loaded": True,
        "model_version": recommender.metadata.get("version", "2.0.0"),
        "model_type": recommender.metadata.get("model_type", "RandomForestClassifier"),
        "firestore_connected": repository.is_connected if repository else False,
    }


@app.post("/recommend", response_model=RecommendationResponse)
def recommend_brokers(
    req: RecommendationRequest,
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

    if recommender is None:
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
            model_version=recommender.metadata.get("version", "2.0.0"),
            ranking_weights_percent=get_ranking_weights_percent(recommender.ranking_weights),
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
    for b in brokers:
        b_id = b.get("id") or b.get("broker_id") or ""
        if b_id:
            if b_id in active_orders_by_broker:
                b["active_orders_count"] = active_orders_by_broker[b_id]
            drivers = repository.fetch_broker_drivers(b_id) or []
            if active_ride_driver_ids:
                for drv in drivers:
                    d_id = str(drv.get("id") or drv.get("driver_id") or drv.get("uid") or "").strip()
                    if d_id and d_id in active_ride_driver_ids:
                        drv["has_active_ride"] = True
            broker_drivers_map[b_id] = drivers

    # 3. Pre-filter candidates and execute ML inference only if >= 1 eligible broker exists
    try:
        outcome = recommender.recommend_brokers_with_meta(
            pickup_lat=req.pickup_lat,
            pickup_lng=req.pickup_lng,
            required_vehicle_type=req.required_vehicle_type,
            brokers_data=brokers,
            broker_drivers_map=broker_drivers_map,
            cargo_type=req.cargo_type,
            weight=req.weight,
            drop_lat=req.drop_lat,
            drop_lng=req.drop_lng,
        )
    except ValueError as ve:
        raise HTTPException(status_code=status.HTTP_422_UNPROCESSABLE_ENTITY, detail=str(ve))
    except Exception as e:
        logger.error(f"Inference error: {e}", exc_info=True)
        raise HTTPException(status_code=status.HTTP_500_INTERNAL_SERVER_ERROR, detail=str(e))

    items = [BrokerRecommendationItem(**r) for r in outcome["recommendations"]]
    total_eligible = outcome["total_eligible_brokers"]
    ai_executed = outcome["ai_executed"]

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
        model_version=recommender.metadata.get("version", "2.0.0"),
        ranking_weights_percent=get_ranking_weights_percent(recommender.ranking_weights),
        message=message,
    )


if __name__ == "__main__":
    import uvicorn
    port = int(os.getenv("PORT", "8000"))
    logger.info(f"Starting TruckLink AI API server on 0.0.0.0:{port}...")
    app_target = "ml.api.main:app" if os.path.exists("ml") else "api.main:app"
    uvicorn.run(app_target, host="0.0.0.0", port=port, reload=False)
