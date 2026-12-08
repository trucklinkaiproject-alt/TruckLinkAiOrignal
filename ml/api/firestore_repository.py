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
from typing import List, Dict, Any, Optional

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

    def fetch_broker_drivers(self, broker_id: str) -> List[Dict[str, Any]]:
        """
        Fetches all registered drivers for a broker from:
        1. /Broker/{broker_id}/DriverNetwork subcollection (baseline metadata)
        2. /Driver root collection where broker_id == broker_id OR brokerId == broker_id
           (root /Driver takes precedence so live GPS, availability_status, and status are authoritative).
        """
        if not self.is_connected or not broker_id:
            return []

        drivers_by_id: Dict[str, Dict[str, Any]] = {}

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
                        if doc.id in drivers_by_id:
                            # Merge root /Driver over DriverNetwork mirror
                            merged = {**drivers_by_id[doc.id], **d}
                            drivers_by_id[doc.id] = merged
                        else:
                            drivers_by_id[doc.id] = d
                except Exception as q_err:
                    logger.debug(f"Query Driver on {query_field} notice: {q_err}")

            # 3. Verify any DriverNetwork-only entry wasn't unlinked in root /Driver
            verified_drivers: List[Dict[str, Any]] = []
            for d_id, d_data in drivers_by_id.items():
                # Check if root doc explicitly points to a different or cleared broker
                if d_id in drivers_by_id and (
                    d_data.get("broker_id") not in (None, "", broker_id)
                    and d_data.get("brokerId") not in (None, "", broker_id)
                ):
                    continue
                verified_drivers.append(d_data)

            return verified_drivers
        except Exception as e:
            logger.error(f"Error fetching drivers for broker {broker_id}: {e}")
            return []
