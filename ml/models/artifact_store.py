"""
ml/models/artifact_store.py

Versioned ML Artifact Registry, Atomic Local File Manager, and Persistent Cloud
Storage Manager (Firestore Chunked Registry + Optional Firebase Storage Bucket).

Guarantees:
1. Never overwrites the active production model during training or candidate validation.
2. Uses temp file + fsync + atomic os.replace() so partially written model files never exist.
3. Persists versioned artifacts (`broker_recommender_v001.pkl`, schemas, metadata) across
   ephemeral Render restarts via Cloud Firestore (`MLModelRegistry` & `MLModelArtifacts`)
   with SHA-256 checksum verification before deserialization.
4. Supports safe promotion and one-step rollback to any previously working version.
"""

from __future__ import annotations

import base64
import hashlib
import json
import logging
import os
import re
import sys
import tempfile
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional, Tuple

import joblib

ML_ROOT = os.path.dirname(os.path.dirname(__file__))
if ML_ROOT not in sys.path:
    sys.path.insert(0, ML_ROOT)

from config.retraining_config import with_firestore_retry
from inference.recommender import BrokerRecommender
from training.feature_engineering import (
    CANONICAL_CARGO_TYPES,
    CANONICAL_VEHICLE_TYPES,
    FEATURE_SCHEMA_VERSION,
    MODEL_FEATURE_NAMES,
    get_feature_schema,
)

logger = logging.getLogger("trucklink.models.store")

MODELS_DIR = os.path.join(ML_ROOT, "models")
VERSIONS_DIR = os.path.join(MODELS_DIR, "versions")
ACTIVE_LOCAL_STATE_PATH = os.path.join(MODELS_DIR, "active_model.json")

ACTIVE_MODEL_PATH = os.path.join(MODELS_DIR, "broker_recommender.pkl")
ACTIVE_SCHEMA_PATH = os.path.join(MODELS_DIR, "feature_schema.json")
ACTIVE_META_PATH = os.path.join(MODELS_DIR, "model_metadata.json")

# Safe under Firestore 1 MiB document size ceiling after JSON overhead (~600 KB encoded)
CHUNK_RAW_BYTES = 420_000
VERSION_PATTERN = re.compile(r"^v(\d{3,})$")


def _utc_now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


def compute_sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def compute_sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            blk = f.read(65536)
            if not blk:
                break
            h.update(blk)
    return h.hexdigest()


def atomic_write_bytes(target_path: str, payload: bytes) -> None:
    """Atomically writes raw bytes using a sibling temp file, fsync, and os.replace."""
    parent = os.path.dirname(os.path.abspath(target_path))
    os.makedirs(parent, exist_ok=True)
    fd, tmp_path = tempfile.mkstemp(prefix=".tmp_", suffix=".bin", dir=parent)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(payload)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp_path, target_path)
    except Exception:
        if os.path.exists(tmp_path):
            try:
                os.remove(tmp_path)
            except OSError:
                pass
        raise


def atomic_write_json(target_path: str, data: Dict[str, Any]) -> None:
    """Atomically writes UTF-8 JSON without leaving truncated files."""
    encoded = json.dumps(data, indent=2, default=str).encode("utf-8")
    atomic_write_bytes(target_path, encoded)


def version_paths(version_id: str, base_versions_dir: str = VERSIONS_DIR) -> Dict[str, str]:
    """Returns version-specific artifact paths following `broker_recommender_vXXX.pkl`."""
    v_dir = os.path.join(base_versions_dir, version_id)
    return {
        "dir": v_dir,
        "model": os.path.join(v_dir, f"broker_recommender_{version_id}.pkl"),
        "schema": os.path.join(v_dir, f"feature_schema_{version_id}.json"),
        "metadata": os.path.join(v_dir, f"model_metadata_{version_id}.json"),
    }


def _parse_version_number(version_id: str) -> int:
    m = VERSION_PATTERN.match((version_id or "").strip())
    return int(m.group(1)) if m else 0


def format_version_id(num: int) -> str:
    return f"v{max(1, int(num)):03d}"


def validate_schema_compatibility(schema: Dict[str, Any]) -> Tuple[bool, str]:
    """Ensures a versioned schema matches live inference feature names & canonical categories."""
    if not isinstance(schema, dict):
        return False, "Schema payload must be a JSON object."

    model_features = schema.get("model_features")
    if model_features != MODEL_FEATURE_NAMES:
        return False, (
            f"Feature list mismatch: expected {len(MODEL_FEATURE_NAMES)} features "
            f"matching live inference, got {len(model_features or [])}."
        )

    if int(schema.get("feature_count", -1)) != len(MODEL_FEATURE_NAMES):
        return False, f"Feature count mismatch in schema: {schema.get('feature_count')}"

    if schema.get("canonical_vehicle_types") != CANONICAL_VEHICLE_TYPES:
        return False, "Canonical vehicle types in schema do not match inference engine."

    if schema.get("canonical_cargo_types") != CANONICAL_CARGO_TYPES:
        return False, "Canonical cargo types in schema do not match inference engine."

    return True, "Schema compatible with live inference engine."


def validate_loaded_recommender(
    model_path: str,
    schema_path: str,
    meta_path: str,
    expected_sha256: Optional[str] = None,
) -> Tuple[bool, str]:
    """
    Validates SHA-256 integrity, schema compatibility, deserialization, and mandatory
    business eligibility & ranking sanity on an isolated candidate or rollback artifact.
    """
    if not (os.path.exists(model_path) and os.path.exists(schema_path) and os.path.exists(meta_path)):
        return False, f"Missing required artifact file(s) at {os.path.dirname(model_path)}"

    try:
        actual_sha = compute_sha256_file(model_path)
        if expected_sha256 and actual_sha != expected_sha256:
            return False, f"SHA-256 integrity check failed: expected {expected_sha256}, got {actual_sha}"

        with open(schema_path, "r", encoding="utf-8") as f:
            schema = json.load(f)
        ok_schema, schema_msg = validate_schema_compatibility(schema)
        if not ok_schema:
            return False, schema_msg

        rec = BrokerRecommender(
            model_path=model_path,
            schema_path=schema_path,
            meta_path=meta_path,
            max_driver_distance_km=150.0,
            top_k=1,
        )

        n_in = getattr(rec.model, "n_features_in_", None)
        if n_in is not None and int(n_in) != len(MODEL_FEATURE_NAMES):
            return False, f"Model n_features_in_={n_in} != expected {len(MODEL_FEATURE_NAMES)}"

        # 1. Verify hard eligibility gate: offline broker / offline driver -> ai_executed=False
        now_iso = _utc_now_iso()
        ineligible_outcome = rec.recommend_brokers_with_meta(
            pickup_lat=31.5204,
            pickup_lng=74.3587,
            required_vehicle_type="Truck",
            brokers_data=[{"id": "chk_offline", "name": "Offline Co", "status": "offline", "rating": 5.0}],
            broker_drivers_map={
                "chk_offline": [
                    {
                        "id": "d_off",
                        "vehicle_type": "Truck",
                        "status": "active",
                        "availability_status": "online",
                        "vehicle_available": True,
                        "last_heartbeat": now_iso,
                        "driver_latitude": 31.525,
                        "driver_longitude": 74.360,
                    }
                ]
            },
        )
        if ineligible_outcome["ai_executed"] is not False or ineligible_outcome["recommendations"]:
            return False, "Eligibility violation: offline broker admitted into AI recommendations."

        # 2. Verify valid eligible inference returns probability-bounded Top-1 item cleanly
        eligible_outcome = rec.recommend_brokers_with_meta(
            pickup_lat=31.5204,
            pickup_lng=74.3587,
            required_vehicle_type="Truck",
            brokers_data=[
                {
                    "id": "chk_strong",
                    "name": "Strong Verified Broker",
                    "status": "online",
                    "availability_status": "online",
                    "is_online": True,
                    "isVerified": True,
                    "rating": 4.8,
                    "total_reviews": 15,
                    "total_requests": 40,
                    "accepted_requests": 38,
                    "completed_requests": 36,
                    "cancelled_requests": 1,
                    "acceptance_rate": 95.0,
                    "completion_rate": 94.7,
                    "cancellation_rate": 2.5,
                    "avg_response_time_minutes": 8.0,
                },
                {
                    "id": "chk_weak",
                    "name": "Weak High-Cancel Broker",
                    "status": "online",
                    "availability_status": "online",
                    "is_online": True,
                    "isVerified": False,
                    "rating": 2.6,
                    "total_reviews": 10,
                    "total_requests": 40,
                    "accepted_requests": 24,
                    "completed_requests": 12,
                    "cancelled_requests": 14,
                    "acceptance_rate": 60.0,
                    "completion_rate": 50.0,
                    "cancellation_rate": 35.0,
                    "avg_response_time_minutes": 55.0,
                },
            ],
            broker_drivers_map={
                "chk_strong": [
                    {
                        "id": "d_s1",
                        "vehicle_type": "Truck",
                        "status": "active",
                        "availability_status": "online",
                        "vehicle_available": True,
                        "last_heartbeat": now_iso,
                        "driver_latitude": 31.535,
                        "driver_longitude": 74.370,
                    }
                ],
                "chk_weak": [
                    {
                        "id": "d_w1",
                        "vehicle_type": "Truck",
                        "status": "active",
                        "availability_status": "online",
                        "vehicle_available": True,
                        "last_heartbeat": now_iso,
                        "driver_latitude": 31.535,
                        "driver_longitude": 74.370,
                    }
                ],
            },
        )
        recs = eligible_outcome.get("recommendations", [])
        if eligible_outcome.get("ai_executed") is not True or len(recs) != 1:
            return False, "Inference smoke check failed to return Top-1 eligible broker."

        top_rec = recs[0]
        if not (0.0 <= float(top_rec.get("recommendation_score", -1.0)) <= 1.0):
            return False, "Invalid recommendation score bounds from candidate model."
        if top_rec.get("broker_id") != "chk_strong":
            return False, (
                f"Sanity preference violation: weak high-cancellation broker outranked strong broker "
                f"(got {top_rec.get('broker_id')})."
            )

        return True, "Candidate artifact integrity, schema, and inference checks passed."
    except Exception as exc:
        return False, f"Artifact validation error: {exc}"


class ModelArtifactStore:
    """Coordinates local atomic model versioning and persistent Firestore storage."""

    def __init__(
        self,
        db: Any = None,
        models_dir: str = MODELS_DIR,
        storage_bucket_name: str = "",
    ):
        self.db = db
        self.models_dir = models_dir
        self.versions_dir = os.path.join(models_dir, "versions")
        self.active_state_path = os.path.join(models_dir, "active_model.json")
        self.active_model_path = os.path.join(models_dir, "broker_recommender.pkl")
        self.active_schema_path = os.path.join(models_dir, "feature_schema.json")
        self.active_meta_path = os.path.join(models_dir, "model_metadata.json")
        self.storage_bucket_name = storage_bucket_name.strip()

    def _upload_to_firestore_chunks(
        self,
        version_id: str,
        model_bytes: bytes,
        sha256_hex: str,
        registry_entry: Dict[str, Any],
    ) -> None:
        if self.db is None:
            return

        total_chunks = max(1, (len(model_bytes) + CHUNK_RAW_BYTES - 1) // CHUNK_RAW_BYTES)

        def _write():
            chunks_coll = (
                self.db.collection("MLModelArtifacts").document(version_id).collection("chunks")
            )
            for idx in range(total_chunks):
                part = model_bytes[idx * CHUNK_RAW_BYTES : (idx + 1) * CHUNK_RAW_BYTES]
                chunks_coll.document(f"chunk_{idx:04d}").set(
                    {
                        "chunk_index": idx,
                        "total_chunks": total_chunks,
                        "data_b64": base64.b64encode(part).decode("ascii"),
                        "byte_length": len(part),
                    }
                )
            self.db.collection("MLModelRegistry").document(version_id).set(
                {
                    **registry_entry,
                    "artifact_storage": "firestore_chunked",
                    "artifact_chunk_count": total_chunks,
                    "artifact_size_bytes": len(model_bytes),
                    "artifact_sha256": sha256_hex,
                },
                merge=True,
            )

        with_firestore_retry(_write, op_name=f"upload_model_chunks_{version_id}")

    def _download_from_firestore_chunks(self, version_id: str) -> Optional[Tuple[bytes, Dict[str, Any]]]:
        if self.db is None:
            return None

        def _read():
            reg_snap = self.db.collection("MLModelRegistry").document(version_id).get()
            if not reg_snap or not getattr(reg_snap, "exists", False):
                return None
            reg = reg_snap.to_dict() or {}
            chunk_snaps = list(
                self.db.collection("MLModelArtifacts")
                .document(version_id)
                .collection("chunks")
                .stream()
            )
            if not chunk_snaps:
                return None
            ordered = sorted(chunk_snaps, key=lambda s: int((s.to_dict() or {}).get("chunk_index", 0)))
            expected_count = int(reg.get("artifact_chunk_count") or len(ordered))
            if len(ordered) != expected_count:
                raise RuntimeError(
                    f"Incomplete artifact chunks in Firestore for {version_id}: {len(ordered)}/{expected_count}"
                )
            buf = bytearray()
            for snap in ordered:
                d = snap.to_dict() or {}
                buf.extend(base64.b64decode(d["data_b64"].encode("ascii")))
            raw = bytes(buf)
            expected_sha = reg.get("artifact_sha256")
            actual_sha = compute_sha256_bytes(raw)
            if expected_sha and actual_sha != expected_sha:
                raise RuntimeError(
                    f"Firestore artifact checksum mismatch for {version_id}: {actual_sha} != {expected_sha}"
                )
            return raw, reg

        return with_firestore_retry(_read, op_name=f"download_model_chunks_{version_id}")

    def read_local_active_state(self) -> Dict[str, Any]:
        if os.path.exists(self.active_state_path):
            try:
                with open(self.active_state_path, "r", encoding="utf-8") as f:
                    return json.load(f)
            except Exception as exc:
                logger.warning(f"Failed reading local active_model.json: {exc}")
        return {}

    def get_active_model_record(self) -> Dict[str, Any]:
        """Reads authoritative active model record from Firestore first, then local fallback."""
        if self.db is not None:
            try:
                snap = with_firestore_retry(
                    lambda: self.db.collection("MLPipelineState").document("active_model").get(),
                    op_name="get_active_model",
                )
                if snap and getattr(snap, "exists", False):
                    return snap.to_dict() or {}
            except Exception as exc:
                logger.warning(f"Could not read Firestore MLPipelineState/active_model: {exc}")
        return self.read_local_active_state()

    def ensure_baseline_registered(
        self,
        force_cloud_seed: bool = False,
        seed_cloud_if_missing: bool = False,
    ) -> Dict[str, Any]:
        """
        Ensures the existing production `broker_recommender.pkl` (`v2.0.0`) is registered as
        baseline version `v001` locally (and in Firestore if not yet registered) without
        replacing the active model in place.
        """
        os.makedirs(self.versions_dir, exist_ok=True)
        local_active = self.read_local_active_state()

        if os.path.exists(self.active_model_path) and os.path.exists(self.active_meta_path):
            with open(self.active_model_path, "rb") as f:
                base_bytes = f.read()
            base_sha = compute_sha256_bytes(base_bytes)

            with open(self.active_meta_path, "r", encoding="utf-8") as f:
                base_meta = json.load(f)

            if os.path.exists(self.active_schema_path):
                with open(self.active_schema_path, "r", encoding="utf-8") as f:
                    base_schema = json.load(f)
            else:
                base_schema = get_feature_schema()

            v1_paths = version_paths("v001", self.versions_dir)
            if not os.path.exists(v1_paths["model"]):
                os.makedirs(v1_paths["dir"], exist_ok=True)
                atomic_write_bytes(v1_paths["model"], base_bytes)
                atomic_write_json(v1_paths["schema"], base_schema)
                v1_meta = {
                    **base_meta,
                    "artifact_version": "v001",
                    "artifact_sha256": base_sha,
                    "is_baseline": True,
                }
                atomic_write_json(v1_paths["metadata"], v1_meta)

            if not local_active:
                local_active = {
                    "active_version": "v001",
                    "previous_version": None,
                    "model_version": str(base_meta.get("version", "2.0.0")),
                    "model_type": str(base_meta.get("model_type", "HistGradientBoostingClassifier")),
                    "feature_schema_version": str(base_schema.get("version", FEATURE_SCHEMA_VERSION)),
                    "artifact_sha256": base_sha,
                    "updated_at_utc": _utc_now_iso(),
                    "deployment_status": "active_baseline",
                }
                atomic_write_json(self.active_state_path, local_active)

            # Seed Firestore registry only when requested by pipeline/rollback/admin actions
            if self.db is not None and (force_cloud_seed or seed_cloud_if_missing):
                try:
                    reg_snap = self.db.collection("MLModelRegistry").document("v001").get()
                    active_snap = self.db.collection("MLPipelineState").document("active_model").get()
                    if force_cloud_seed or not (reg_snap and getattr(reg_snap, "exists", False)):
                        self._upload_to_firestore_chunks(
                            version_id="v001",
                            model_bytes=base_bytes,
                            sha256_hex=base_sha,
                            registry_entry={
                                "version_id": "v001",
                                "model_version": str(base_meta.get("version", "2.0.0")),
                                "model_type": str(base_meta.get("model_type", "HistGradientBoostingClassifier")),
                                "dataset_version": str(base_meta.get("dataset_version", "2.0.0")),
                                "dataset_source": str(base_meta.get("dataset_source", "synthetic_simulation")),
                                "is_synthetic_training_data": bool(base_meta.get("is_synthetic_training_data", True)),
                                "feature_schema_version": str(base_schema.get("version", FEATURE_SCHEMA_VERSION)),
                                "feature_schema": base_schema,
                                "metadata": {**base_meta, "artifact_version": "v001"},
                                "status": "active",
                                "created_at_utc": str(base_meta.get("trained_at_utc") or _utc_now_iso()),
                            },
                        )
                    if force_cloud_seed or not (active_snap and getattr(active_snap, "exists", False)):
                        self.db.collection("MLPipelineState").document("active_model").set(
                            local_active, merge=True
                        )
                except Exception as exc:
                    logger.warning(f"Could not seed baseline v001 into Firestore: {exc}")

        return self.read_local_active_state()

    def next_version_id(self) -> str:
        """Determines the next sequential version tag (`v002`, `v003`, ...)."""
        max_num = 1
        if os.path.exists(self.versions_dir):
            for entry in os.listdir(self.versions_dir):
                max_num = max(max_num, _parse_version_number(entry))

        if self.db is not None:
            try:
                for snap in self.db.collection("MLModelRegistry").stream():
                    max_num = max(max_num, _parse_version_number(snap.id))
            except Exception as exc:
                logger.warning(f"Failed listing remote MLModelRegistry versions: {exc}")

        return format_version_id(max_num + 1)

    def save_candidate_artifact(
        self,
        version_id: str,
        model: Any,
        schema: Dict[str, Any],
        metadata: Dict[str, Any],
        status: str = "candidate",
    ) -> Dict[str, Any]:
        """
        Writes candidate `.pkl`, schema, and metadata ONLY to versioned directory + Firestore
        registry. Never mutates active production `broker_recommender.pkl`.
        """
        paths = version_paths(version_id, self.versions_dir)
        os.makedirs(paths["dir"], exist_ok=True)

        # Serialize safely to temp file then atomic replace
        fd, tmp_pkl = tempfile.mkstemp(prefix=".cand_", suffix=".pkl", dir=paths["dir"])
        os.close(fd)
        try:
            joblib.dump(model, tmp_pkl, compress=3)
            with open(tmp_pkl, "rb") as f:
                model_bytes = f.read()
            sha256_hex = compute_sha256_bytes(model_bytes)
            os.replace(tmp_pkl, paths["model"])
        except Exception:
            if os.path.exists(tmp_pkl):
                os.remove(tmp_pkl)
            raise

        enriched_meta = {
            **metadata,
            "artifact_version": version_id,
            "artifact_sha256": sha256_hex,
            "artifact_size_bytes": len(model_bytes),
            "registry_status": status,
        }
        atomic_write_json(paths["schema"], schema)
        atomic_write_json(paths["metadata"], enriched_meta)

        if self.db is not None:
            self._upload_to_firestore_chunks(
                version_id=version_id,
                model_bytes=model_bytes,
                sha256_hex=sha256_hex,
                registry_entry={
                    "version_id": version_id,
                    "model_version": str(enriched_meta.get("version", version_id)),
                    "model_type": str(enriched_meta.get("model_type", type(model).__name__)),
                    "dataset_version": str(enriched_meta.get("dataset_version", "")),
                    "dataset_source": str(enriched_meta.get("dataset_source", "production_firestore")),
                    "is_synthetic_training_data": bool(enriched_meta.get("is_synthetic_training_data", False)),
                    "feature_schema_version": str(schema.get("version", FEATURE_SCHEMA_VERSION)),
                    "feature_schema": schema,
                    "metadata": enriched_meta,
                    "status": status,
                    "created_at_utc": str(enriched_meta.get("trained_at_utc") or _utc_now_iso()),
                },
            )

        return {
            "version_id": version_id,
            "paths": paths,
            "artifact_sha256": sha256_hex,
            "artifact_size_bytes": len(model_bytes),
            "metadata": enriched_meta,
        }

    def materialize_version_locally(self, version_id: str) -> Tuple[Dict[str, str], Dict[str, Any]]:
        """Ensures `version_id` exists locally with valid schema/metadata, downloading from Firestore if needed."""
        paths = version_paths(version_id, self.versions_dir)
        if (
            os.path.exists(paths["model"])
            and os.path.exists(paths["schema"])
            and os.path.exists(paths["metadata"])
        ):
            with open(paths["metadata"], "r", encoding="utf-8") as f:
                meta = json.load(f)
            return paths, meta

        downloaded = self._download_from_firestore_chunks(version_id)
        if downloaded is None:
            raise FileNotFoundError(
                f"Model version '{version_id}' not found locally or in Firestore MLModelRegistry."
            )
        raw_bytes, reg = downloaded
        os.makedirs(paths["dir"], exist_ok=True)
        atomic_write_bytes(paths["model"], raw_bytes)
        atomic_write_json(paths["schema"], reg.get("feature_schema") or get_feature_schema())
        meta = reg.get("metadata") or {
            "version": reg.get("model_version", version_id),
            "artifact_version": version_id,
            "model_type": reg.get("model_type", "RandomForestClassifier"),
            "artifact_sha256": reg.get("artifact_sha256", compute_sha256_bytes(raw_bytes)),
        }
        atomic_write_json(paths["metadata"], meta)
        return paths, meta

    def activate_model_version(
        self,
        version_id: str,
        *,
        activated_by: str = "system_pipeline",
        reason: str = "evaluation_approved",
        run_id: Optional[str] = None,
        evaluation_summary: Optional[Dict[str, Any]] = None,
    ) -> Dict[str, Any]:
        """
        Validates candidate/target version thoroughly, then atomically activates it
        and records deployment history without deleting previous versions.
        """
        paths, meta = self.materialize_version_locally(version_id)
        expected_sha = meta.get("artifact_sha256")
        valid, msg = validate_loaded_recommender(
            paths["model"], paths["schema"], paths["metadata"], expected_sha256=expected_sha
        )
        if not valid:
            raise ValueError(f"Cannot activate model '{version_id}': {msg}")

        with open(paths["model"], "rb") as f:
            model_bytes = f.read()
        with open(paths["schema"], "r", encoding="utf-8") as f:
            schema = json.load(f)

        prev_record = self.get_active_model_record()
        prev_version = prev_record.get("active_version")
        if prev_version == version_id:
            prev_version = prev_record.get("previous_version")

        # Atomic production swap
        atomic_write_bytes(self.active_model_path, model_bytes)
        atomic_write_json(self.active_schema_path, schema)
        atomic_write_json(self.active_meta_path, meta)

        now_iso = _utc_now_iso()
        active_record = {
            "active_version": version_id,
            "previous_version": prev_version,
            "model_version": str(meta.get("version", version_id)),
            "model_type": str(meta.get("model_type", "RandomForestClassifier")),
            "feature_schema_version": str(schema.get("version", FEATURE_SCHEMA_VERSION)),
            "dataset_version": str(meta.get("dataset_version", "")),
            "artifact_sha256": compute_sha256_bytes(model_bytes),
            "updated_at_utc": now_iso,
            "promoted_by": activated_by,
            "promotion_reason": reason,
            "run_id": run_id,
            "deployment_status": "deployed_active",
            "evaluation_summary": evaluation_summary or {},
        }
        atomic_write_json(self.active_state_path, active_record)

        if self.db is not None:
            def _commit_cloud():
                if prev_version and prev_version != version_id:
                    self.db.collection("MLModelRegistry").document(prev_version).set(
                        {"status": "archived", "deactivated_at_utc": now_iso},
                        merge=True,
                    )
                self.db.collection("MLModelRegistry").document(version_id).set(
                    {
                        "status": "active",
                        "activated_at_utc": now_iso,
                        "activated_by": activated_by,
                    },
                    merge=True,
                )
                self.db.collection("MLPipelineState").document("active_model").set(
                    active_record, merge=True
                )
                self.db.collection("MLPipelineState").document("trigger_state").set(
                    {
                        "last_deployment_status": f"activated_{version_id}",
                        "last_deployment_at_utc": now_iso,
                    },
                    merge=True,
                )
                self.db.collection("MLDeploymentHistory").add(
                    {
                        "action": "activate",
                        "from_version": prev_version,
                        "to_version": version_id,
                        "actor": activated_by,
                        "reason": reason,
                        "run_id": run_id,
                        "timestamp_utc": now_iso,
                    }
                )

            with_firestore_retry(_commit_cloud, op_name=f"activate_{version_id}")

        return active_record

    def mark_candidate_rejected(
        self,
        version_id: str,
        *,
        reasons: List[str],
        evaluation_summary: Optional[Dict[str, Any]] = None,
    ) -> None:
        paths = version_paths(version_id, self.versions_dir)
        if os.path.exists(paths["metadata"]):
            with open(paths["metadata"], "r", encoding="utf-8") as f:
                meta = json.load(f)
            meta["registry_status"] = "rejected"
            meta["rejection_reasons"] = list(reasons)
            meta["rejected_at_utc"] = _utc_now_iso()
            atomic_write_json(paths["metadata"], meta)

        if self.db is not None:
            with_firestore_retry(
                lambda: self.db.collection("MLModelRegistry").document(version_id).set(
                    {
                        "status": "rejected",
                        "rejection_reasons": list(reasons),
                        "evaluation_summary": evaluation_summary or {},
                        "rejected_at_utc": _utc_now_iso(),
                    },
                    merge=True,
                ),
                op_name=f"reject_{version_id}",
            )

    def rollback_model_version(
        self,
        target_version: Optional[str] = None,
        *,
        rolled_back_by: str = "admin",
        reason: str = "manual_rollback",
    ) -> Dict[str, Any]:
        """Safely restores a previously working model version after integrity validation."""
        current = self.get_active_model_record()
        current_version = current.get("active_version") or "v001"
        resolved_target = (target_version or current.get("previous_version") or "").strip()

        if not resolved_target or resolved_target == current_version:
            raise ValueError(
                f"No valid previous model version available to roll back from '{current_version}'."
            )

        activated = self.activate_model_version(
            resolved_target,
            activated_by=rolled_back_by,
            reason=f"rollback: {reason}",
            run_id=None,
            evaluation_summary={"rolled_back_from": current_version},
        )
        now_iso = _utc_now_iso()
        rollback_event = {
            "from_version": current_version,
            "to_version": resolved_target,
            "rolled_back_by": rolled_back_by,
            "reason": reason,
            "timestamp_utc": now_iso,
            "status": "completed",
        }
        activated["deployment_status"] = f"rolled_back_to_{resolved_target}"
        activated["last_rollback"] = rollback_event
        atomic_write_json(self.active_state_path, activated)

        if self.db is not None:
            def _log_rb():
                rb_doc = self.db.collection("MLPipelineState").document("rollback_history")
                snap = rb_doc.get()
                existing_hist = (snap.to_dict() or {}).get("events", []) if snap and getattr(snap, "exists", False) else []
                events = ([rollback_event] + list(existing_hist))[:25]
                rb_doc.set({"last_rollback": rollback_event, "events": events}, merge=True)
                self.db.collection("MLPipelineState").document("active_model").set(
                    activated, merge=True
                )
                self.db.collection("MLPipelineState").document("trigger_state").set(
                    {
                        "last_deployment_status": f"rolled_back_to_{resolved_target}",
                        "last_rollback_at_utc": now_iso,
                    },
                    merge=True,
                )

            with_firestore_retry(_log_rb, op_name=f"rollback_{resolved_target}")

        return {"active_record": activated, "rollback_event": rollback_event}

    def get_version_metadata(self, version_id: str) -> Dict[str, Any]:
        """
        Loads version metadata cleanly from Firestore `MLModelRegistry/{version_id}`,
        falling back to local version metadata or active `model_metadata.json`.
        Read-only; never mutates active model artifacts.
        """
        vid = str(version_id or "").strip()
        if not vid:
            return {}

        cloud_meta: Dict[str, Any] = {}
        if self.db is not None:
            try:
                snap = with_firestore_retry(
                    lambda: self.db.collection("MLModelRegistry").document(vid).get(),
                    op_name=f"get_registry_meta_{vid}",
                )
                if snap and getattr(snap, "exists", False):
                    doc = snap.to_dict() or {}
                    raw_meta = doc.get("metadata")
                    cloud_meta = dict(raw_meta) if isinstance(raw_meta, dict) else {}
                    for k in (
                        "version_id",
                        "model_version",
                        "model_type",
                        "dataset_version",
                        "dataset_source",
                        "is_synthetic_training_data",
                        "feature_schema_version",
                        "status",
                        "created_at_utc",
                    ):
                        if k in doc and doc[k] is not None and k not in cloud_meta:
                            cloud_meta[k] = doc[k]
                    if not cloud_meta.get("evaluation_metrics") and isinstance(
                        doc.get("evaluation_summary"), dict
                    ):
                        cloud_meta["evaluation_metrics"] = doc.get("evaluation_summary")
                    if not cloud_meta.get("trained_at_utc") and doc.get("created_at_utc"):
                        cloud_meta["trained_at_utc"] = doc.get("created_at_utc")
            except Exception as exc:
                logger.debug(f"Registry metadata lookup notice for {vid}: {exc}")

        local_meta: Dict[str, Any] = {}
        v_paths = version_paths(vid, self.versions_dir)
        if os.path.exists(v_paths["metadata"]):
            try:
                with open(v_paths["metadata"], "r", encoding="utf-8") as f:
                    local_meta = json.load(f) or {}
            except Exception as exc:
                logger.debug(f"Local version metadata read notice for {vid}: {exc}")

        active_local = self.read_local_active_state()
        if not local_meta and (vid == active_local.get("active_version") or vid == "v001"):
            if os.path.exists(self.active_meta_path):
                try:
                    with open(self.active_meta_path, "r", encoding="utf-8") as f:
                        candidate = json.load(f) or {}
                    # Guard: only use active_meta_path if it matches this version or v001 baseline
                    cand_ver = str(candidate.get("artifact_version") or "v001").strip()
                    if cand_ver == vid or vid == "v001":
                        local_meta = candidate
                except Exception as exc:
                    logger.debug(f"Active metadata read notice for {vid}: {exc}")

        if cloud_meta and local_meta:
            merged = {**local_meta, **cloud_meta}
            for key in (
                "evaluation_metrics",
                "cross_validation_5fold_groupkfold",
                "evaluation_methodology",
                "evaluated_at_utc",
                "evaluated_records_count",
                "evaluated_requests_count",
                "classification_threshold",
            ):
                cloud_val = cloud_meta.get(key)
                local_val = local_meta.get(key)
                if not cloud_val and local_val:
                    merged[key] = local_val
                elif isinstance(cloud_val, dict) and isinstance(local_val, dict):
                    merged[key] = {**local_val, **cloud_val}
            return merged
        return cloud_meta or local_meta

    def list_versions(self, limit: int = 20) -> List[Dict[str, Any]]:
        versions: Dict[str, Dict[str, Any]] = {}
        if os.path.exists(self.versions_dir):
            for entry in sorted(os.listdir(self.versions_dir), reverse=True):
                paths = version_paths(entry, self.versions_dir)
                if os.path.exists(paths["metadata"]):
                    try:
                        with open(paths["metadata"], "r", encoding="utf-8") as f:
                            meta = json.load(f)
                        versions[entry] = {
                            "version_id": entry,
                            "model_version": meta.get("version", entry),
                            "model_type": meta.get("model_type"),
                            "status": meta.get("registry_status", "cached_local"),
                            "trained_at_utc": meta.get("trained_at_utc"),
                            "evaluated_at_utc": meta.get("evaluated_at_utc"),
                            "classification_threshold": meta.get("classification_threshold"),
                            "evaluated_records_count": meta.get("evaluated_records_count"),
                            "evaluated_requests_count": meta.get("evaluated_requests_count"),
                            "unique_requests_total": meta.get("unique_requests_total"),
                            "candidate_rows_total": meta.get("candidate_rows_total"),
                            "splits": meta.get("splits"),
                            "dataset_version": meta.get("dataset_version"),
                            "dataset_source": meta.get("dataset_source"),
                            "is_synthetic_training_data": meta.get("is_synthetic_training_data", False),
                            "evaluation_metrics": meta.get("evaluation_metrics", {}),
                            "cross_validation_5fold_groupkfold": meta.get("cross_validation_5fold_groupkfold"),
                            "evaluation_methodology": meta.get("evaluation_methodology"),
                        }
                    except Exception:
                        pass

        if self.db is not None:
            try:
                for snap in self.db.collection("MLModelRegistry").stream():
                    d = snap.to_dict() or {}
                    meta = d.get("metadata") or {}
                    local_entry = versions.get(snap.id, {})
                    eval_metrics = (
                        meta.get("evaluation_metrics")
                        or d.get("evaluation_summary")
                        or local_entry.get("evaluation_metrics")
                        or {}
                    )
                    cloud_cv = meta.get("cross_validation_5fold_groupkfold")
                    local_cv = local_entry.get("cross_validation_5fold_groupkfold")
                    if isinstance(cloud_cv, dict) and isinstance(local_cv, dict):
                        merged_cv: Any = {**local_cv, **cloud_cv}
                    else:
                        merged_cv = cloud_cv or local_cv

                    versions[snap.id] = {
                        "version_id": snap.id,
                        "model_version": d.get("model_version", meta.get("version", snap.id)),
                        "model_type": d.get("model_type") or meta.get("model_type") or local_entry.get("model_type"),
                        "status": d.get("status", "registered"),
                        "trained_at_utc": d.get("created_at_utc") or meta.get("trained_at_utc") or local_entry.get("trained_at_utc"),
                        "evaluated_at_utc": meta.get("evaluated_at_utc") or local_entry.get("evaluated_at_utc"),
                        "classification_threshold": meta.get("classification_threshold") or local_entry.get("classification_threshold"),
                        "evaluated_records_count": meta.get("evaluated_records_count") or local_entry.get("evaluated_records_count"),
                        "evaluated_requests_count": meta.get("evaluated_requests_count") or local_entry.get("evaluated_requests_count"),
                        "unique_requests_total": meta.get("unique_requests_total") or local_entry.get("unique_requests_total"),
                        "candidate_rows_total": meta.get("candidate_rows_total") or local_entry.get("candidate_rows_total"),
                        "splits": meta.get("splits") or local_entry.get("splits"),
                        "dataset_version": d.get("dataset_version") or meta.get("dataset_version") or local_entry.get("dataset_version"),
                        "dataset_source": d.get("dataset_source") or meta.get("dataset_source") or local_entry.get("dataset_source"),
                        "is_synthetic_training_data": d.get("is_synthetic_training_data", local_entry.get("is_synthetic_training_data", False)),
                        "rejection_reasons": d.get("rejection_reasons", []),
                        "evaluation_metrics": eval_metrics,
                        "cross_validation_5fold_groupkfold": merged_cv,
                        "evaluation_methodology": meta.get("evaluation_methodology") or local_entry.get("evaluation_methodology"),
                    }
            except Exception as exc:
                logger.warning(f"Failed listing Firestore MLModelRegistry: {exc}")

        ordered = sorted(
            versions.values(),
            key=lambda x: (_parse_version_number(x.get("version_id", "")), str(x.get("trained_at_utc", ""))),
            reverse=True,
        )
        return ordered[:limit]

    def sync_active_version_to_local(self) -> Optional[Dict[str, str]]:
        """
        Ensures the local active artifact directory matches Firestore `MLPipelineState/active_model`.
        Returns paths dict if local files were updated from a remote active version, else None.
        """
        if self.db is None:
            return None
        remote = self.get_active_model_record()
        remote_ver = str(remote.get("active_version") or "").strip()
        if not remote_ver:
            return None

        local = self.read_local_active_state()
        local_ver = str(local.get("active_version") or "").strip()
        local_sha = local.get("artifact_sha256")
        remote_sha = remote.get("artifact_sha256")

        if local_ver == remote_ver and (not remote_sha or local_sha == remote_sha):
            return None

        paths, meta = self.materialize_version_locally(remote_ver)
        ok, msg = validate_loaded_recommender(
            paths["model"], paths["schema"], paths["metadata"], expected_sha256=remote_sha
        )
        if not ok:
            logger.error(f"Remote active version {remote_ver} failed integrity validation: {msg}")
            return None

        with open(paths["model"], "rb") as f:
            model_bytes = f.read()
        with open(paths["schema"], "r", encoding="utf-8") as f:
            schema = json.load(f)

        atomic_write_bytes(self.active_model_path, model_bytes)
        atomic_write_json(self.active_schema_path, schema)
        atomic_write_json(self.active_meta_path, meta)
        atomic_write_json(self.active_state_path, remote)
        return {
            "model": self.active_model_path,
            "schema": self.active_schema_path,
            "metadata": self.active_meta_path,
            "active_version": remote_ver,
        }
