"""
ml/api/firestore_repository.py

Repository for fetching live production records from Cloud Firestore.
Strictly adheres to:
- No CSV or synthetic data is ever written to production Firestore.
- Read-only operations for broker recommendations.
- Root /Driver documents take precedence over Broker/DriverNetwork mirrors so
  live GPS coordinates, availability_status, and blocked flags are always fresh.
"""

import os
import json
import base64
import logging
from typing import List, Dict, Any, Optional, Set

logger = logging.getLogger("trucklink.firestore")

try:
    import firebase_admin
    from firebase_admin import credentials, firestore
    from google.cloud.firestore_v1.base_query import FieldFilter
    FIREBASE_AVAILABLE = True
except ImportError:
    FIREBASE_AVAILABLE = False
    FieldFilter = None


class FirestoreRepository:
    def __init__(self, service_account_path: Optional[str] = None):
        self.db = None
        self._initialized = False

        if not FIREBASE_AVAILABLE:
            logger.warning("firebase_admin package not installed. Operating in offline/mock mode.")
            return

        try:
            if not firebase_admin._apps:
                raw_json = os.getenv("FIREBASE_CREDENTIALS_JSON")
                b64_json = os.getenv("FIREBASE_CREDENTIALS_BASE64")
                sa_path = service_account_path or os.getenv("GOOGLE_APPLICATION_CREDENTIALS")

                if raw_json and raw_json.strip():
                    try:
                        cert_dict = json.loads(raw_json)
                        cred = credentials.Certificate(cert_dict)
                        firebase_admin.initialize_app(cred)
                        logger.info("Firebase Admin SDK initialized using FIREBASE_CREDENTIALS_JSON env var.")
                    except Exception as e:
                        logger.error(f"Failed to parse FIREBASE_CREDENTIALS_JSON: {e}")

                elif b64_json and b64_json.strip():
                    try:
                        decoded_str = base64.b64decode(b64_json).decode("utf-8")
                        cert_dict = json.loads(decoded_str)
                        cred = credentials.Certificate(cert_dict)
                        firebase_admin.initialize_app(cred)
                        logger.info("Firebase Admin SDK initialized using FIREBASE_CREDENTIALS_BASE64 env var.")
                    except Exception as e:
                        logger.error(f"Failed to parse FIREBASE_CREDENTIALS_BASE64: {e}")

                elif sa_path and os.path.exists(sa_path):
                    cred = credentials.Certificate(sa_path)
                    firebase_admin.initialize_app(cred)
                    logger.info(f"Firebase Admin SDK initialized with service account at: {sa_path}")

                else:
                    try:
                        firebase_admin.initialize_app()
                        logger.info("Firebase Admin SDK initialized with Application Default Credentials.")
                    except Exception as adc_err:
                        logger.warning(
                            f"Application Default Credentials not available ({adc_err}). "
                            "Running repository in local development mode."
                        )

            if firebase_admin._apps:
                self.db = firestore.client()
                self._initialized = True
        except Exception as e:
            logger.warning(
                f"Could not initialize live Firebase Admin SDK ({e}). "
                "The repository will operate in local development mode."
            )
            self._initialized = False

    @property
    def is_connected(self) -> bool:
        return self._initialized and self.db is not None

    def fetch_active_brokers(self) -> List[Dict[str, Any]]:
        """Fetches active, online, non-blocked broker documents from /Broker collection."""
        if not self.is_connected:
            logger.info("Live Firestore not connected. Returning empty broker list.")
            return []

        try:
            brokers_ref = self.db.collection("Broker")
            docs = brokers_ref.stream()

            brokers = []
            for doc in docs:
                data = doc.to_dict() or {}
                data["id"] = doc.id
                status = str(data.get("status", "active")).lower().strip()
                avail = str(data.get("availability_status", "online")).lower().strip()
                is_online = data.get("is_online")
                is_online_camel = data.get("isOnline")

                if status in (
                    "blocked",
                    "suspended",
                    "inactive",
                    "offline",
                    "deleted",
                    "pending",
                    "unverified",
                    "waiting_for_email_verification",
                ):
                    continue
                if data.get("email_verified") is False:
                    continue
                if avail == "offline" or is_online is False or is_online_camel is False:
                    continue

                brokers.append(data)
            return brokers
        except Exception as e:
            logger.error(f"Error fetching brokers from Firestore: {e}")
            return []

    _ACTIVE_RIDE_ORDER_STATUSES = (
        "accepted_by_driver",
        "in_transit",
        "in_progress",
        "picked_up",
        "arrived_at_pickup",
        "heading_to_drop",
        "driver_assigned",
        "started",
    )

    _ACTIVE_BROKER_ORDER_STATUSES = (
        "accepted",
        "driver_offer_sent",
        "accepted_by_driver",
        "in_transit",
        "in_progress",
        "picked_up",
        "arrived_at_pickup",
        "heading_to_drop",
        "driver_assigned",
        "started",
    )

    def fetch_active_order_counts_by_broker(self) -> Dict[str, int]:
        """Returns real-time count of active non-completed orders keyed by broker ID."""
        if not self.is_connected:
            return {}
        counts: Dict[str, int] = {}
        try:
            for st in self._ACTIVE_BROKER_ORDER_STATUSES:
                query = (
                    self.db.collection("Orders").where(filter=FieldFilter("status", "==", st))
                    if FieldFilter is not None
                    else self.db.collection("Orders").where("status", "==", st)
                )
                for doc in query.stream():
                    data = doc.to_dict() or {}
                    b_id = str(
                        data.get("broker_id")
                        or data.get("brokerId")
                        or data.get("broker_uid")
                        or data.get("selected_broker_id")
                        or ""
                    ).strip()
                    if b_id:
                        counts[b_id] = counts.get(b_id, 0) + 1
        except Exception as exc:
            logger.debug(f"Active broker order count scan notice: {exc}")
        return counts

    def fetch_active_ride_driver_ids(self) -> Set[str]:
        """Returns driver IDs currently engaged in active delivery orders."""
        if not self.is_connected:
            return set()
        active_ids: Set[str] = set()
        try:
            for st in self._ACTIVE_RIDE_ORDER_STATUSES:
                query = (
                    self.db.collection("Orders").where(filter=FieldFilter("status", "==", st))
                    if FieldFilter is not None
                    else self.db.collection("Orders").where("status", "==", st)
                )
                for doc in query.stream():
                    data = doc.to_dict() or {}
                    for key in ("assigned_driver_id", "driver_id", "driverId"):
                        val = str(data.get(key) or "").strip()
                        if val:
                            active_ids.add(val)
        except Exception as exc:
            logger.debug(f"Active order driver scan notice: {exc}")
        return active_ids

    def fetch_broker_drivers(
        self,
        broker_id: str,
        active_ride_driver_ids: Optional[Set[str]] = None,
    ) -> List[Dict[str, Any]]:
        """
        Fetches all registered drivers for a broker from:
        1. /Broker/{broker_id}/DriverNetwork subcollection (baseline metadata)
        2. /Driver root collection where broker_id == broker_id OR brokerId == broker_id
           (root /Driver takes precedence so live GPS, availability_status, and heartbeats are fresh).
        Also drops stale DriverNetwork mirrors whose root /Driver doc points elsewhere or left,
        and flags any driver with an active in-progress order as busy (`has_active_ride=True`).
        """
        if not self.is_connected or not broker_id:
            return []

        drivers_by_id: Dict[str, Dict[str, Any]] = {}
        root_found_ids: Set[str] = set()

        try:
            # 1. Baseline from DriverNetwork subcollection
            subcol = self.db.collection("Broker").document(broker_id).collection("DriverNetwork").stream()
            for doc in subcol:
                d = doc.to_dict() or {}
                d_id = doc.id
                d["id"] = d_id
                drivers_by_id[d_id] = d

            # 2. Authoritative records from root /Driver collection
            for query_field in ("broker_id", "brokerId"):
                try:
                    if FieldFilter is not None:
                        query = self.db.collection("Driver").where(
                            filter=FieldFilter(query_field, "==", broker_id)
                        )
                    else:
                        query = self.db.collection("Driver").where(query_field, "==", broker_id)

                    for doc in query.stream():
                        d = doc.to_dict() or {}
                        d["id"] = doc.id
                        root_found_ids.add(doc.id)
                        if doc.id in drivers_by_id:
                            drivers_by_id[doc.id] = {**drivers_by_id[doc.id], **d}
                        else:
                            drivers_by_id[doc.id] = d
                except Exception as q_err:
                    logger.debug(f"Query Driver on {query_field} notice: {q_err}")

            # 3. Verify any DriverNetwork-only entry against live root /Driver doc so stale
            # mirrors from drivers who left or changed brokers never linger.
            verified_drivers: List[Dict[str, Any]] = []
            for d_id, d_data in drivers_by_id.items():
                if d_id not in root_found_ids:
                    try:
                        root_snap = self.db.collection("Driver").document(d_id).get()
                        if root_snap.exists:
                            root_doc = root_snap.to_dict() or {}
                            linked = str(root_doc.get("broker_id") or root_doc.get("brokerId") or "").strip()
                            if linked != broker_id:
                                continue
                            d_data = {**d_data, **root_doc, "id": d_id}
                        else:
                            # Root /Driver doc missing -> cannot trust stale DriverNetwork mirror
                            continue
                    except Exception:
                        pass

                linked_b = str(d_data.get("broker_id") or d_data.get("brokerId") or "").strip()
                if linked_b and linked_b != broker_id:
                    continue

                if active_ride_driver_ids and d_id in active_ride_driver_ids:
                    d_data["has_active_ride"] = True

                verified_drivers.append(d_data)

            return verified_drivers
        except Exception as e:
            logger.error(f"Error fetching drivers for broker {broker_id}: {e}")
            return []

    def log_recommendation_event(
        self,
        *,
        request_id: Optional[str],
        user_uid: str,
        pickup_lat: float,
        pickup_lng: float,
        drop_lat: Optional[float],
        drop_lng: Optional[float],
        required_vehicle_type: str,
        cargo_type: Optional[str],
        weight: Optional[float],
        quantity: Optional[int],
        model_version: str,
        candidates: List[Dict[str, Any]],
        ranked_results: List[Dict[str, Any]],
    ) -> Optional[str]:
        """Logs anonymized point-in-time broker candidate snapshots to MLRecommendationEvents."""
        if not self.is_connected or self.db is None or not request_id:
            return None
        try:
            from training.real_data_collector import log_recommendation_event_to_firestore

            return log_recommendation_event_to_firestore(
                self.db,
                request_id=request_id,
                user_uid=user_uid,
                pickup_lat=pickup_lat,
                pickup_lng=pickup_lng,
                drop_lat=drop_lat,
                drop_lng=drop_lng,
                required_vehicle_type=required_vehicle_type,
                cargo_type=cargo_type,
                weight=weight,
                quantity=quantity,
                model_version=model_version,
                candidates=candidates,
                ranked_results=ranked_results,
            )
        except Exception as exc:
            logger.warning(f"Non-blocking MLRecommendationEvents log notice: {exc}")
            return None
