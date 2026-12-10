"""
Admin-initiated retraining job, executed by GitHub Actions (never by Render).

    cd ml && python -m training.run_retrain_job --job-id <id> --run-url <url>

Steps: mark the job running -> sync genuine outcomes from Firestore -> re-check
eligibility (valid genuine labelled outcomes only) -> train + evaluate the
candidate against the champion on the same split -> promote only if every gate
passes (handled by run_retraining_pipeline) -> record the result.

A promoted model is stored as versioned Firestore chunks + registry entry by
ModelArtifactStore, so the Render service downloads and hot-reloads it on its
next registry poll, and it survives Render restarts. The previous champion stays
registered for rollback.
"""
from __future__ import annotations

import argparse
import json
import logging
import os
import sys
from datetime import datetime, timezone
from typing import Any, Dict

ML_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
if ML_ROOT not in sys.path:
    sys.path.insert(0, ML_ROOT)

from api.ai_data_routes import RETRAIN_JOB_DOC, STATE_COLLECTION, TRIGGER_STATE_DOC, retraining_eligibility  # noqa: E402

logger = logging.getLogger("trucklink.retrain_job")


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


def run_job(db: Any, job_id: str, run_url: str = "") -> Dict[str, Any]:
    from training.real_data_collector import collect_and_sync_genuine_outcomes
    from training.retrain_pipeline import run_retraining_pipeline

    job_ref = db.collection(STATE_COLLECTION).document(RETRAIN_JOB_DOC)
    trig_ref = db.collection(STATE_COLLECTION).document(TRIGGER_STATE_DOC)
    current = (job_ref.get().to_dict() or {}) if job_ref.get().exists else {}
    if current.get("job_id") not in (None, job_id):
        # Another request replaced this job; do not overwrite its status.
        return {"status": "superseded", "job_id": job_id}

    job_ref.set({"job_id": job_id, "status": "running", "started_at_utc": _now(),
                 "github_run_url": run_url, "stage": "syncing_outcomes"}, merge=True)
    try:
        sync = collect_and_sync_genuine_outcomes(db=db)
        valid = int(sync.get("eligible_records_total") or 0)
        trig = trig_ref.get().to_dict() or {}
        elig = retraining_eligibility(valid, int(trig.get("last_trained_at_outcome_count") or 0))
        if not elig["manual_retraining_allowed"]:
            out = {"status": "rejected_insufficient_data", "stage": "done", "finished_at_utc": _now(),
                   "valid_genuine_outcomes": valid, "eligibility": elig,
                   "message": f"Only {valid} valid genuine outcomes; {elig['minimum_required']} required. "
                              "Champion model unchanged."}
            job_ref.set(out, merge=True)
            return out

        job_ref.set({"stage": "training_and_evaluating", "valid_genuine_outcomes": valid}, merge=True)
        res = run_retraining_pipeline(db=db, force=True, trigger_source=f"admin_job:{job_id}")
        pipeline_status = str(res.get("status"))
        if pipeline_status in ("promoted", "rejected"):
            trig_ref.set({"last_trained_at_outcome_count": valid,
                          "last_trained_job_id": job_id}, merge=True)
        decision = res.get("decision") or {}
        out = {
            "status": "completed" if pipeline_status in ("promoted", "rejected", "postponed_insufficient_data")
            else "failed",
            "stage": "done",
            "finished_at_utc": _now(),
            "pipeline_status": pipeline_status,
            "promoted": pipeline_status == "promoted",
            "candidate_version": res.get("candidate_version"),
            "active_version": res.get("active_version"),
            "rejection_reasons": (decision.get("rejection_reasons") if isinstance(decision, dict) else None)
            or res.get("rejection_reasons"),
            "message": {
                "promoted": "Candidate beat the champion on every gate and is now active.",
                "rejected": "Candidate did not beat the champion; the champion stays active.",
                "postponed_insufficient_data": "The genuine dataset failed validation; champion unchanged.",
            }.get(pipeline_status, f"Pipeline ended with status '{pipeline_status}'."),
        }
        job_ref.set(json.loads(json.dumps(out, default=str)), merge=True)
        return out
    except Exception as exc:  # record the failure, keep the champion
        out = {"status": "failed", "stage": "done", "finished_at_utc": _now(),
               "message": f"{type(exc).__name__}: training failed; champion model unchanged."}
        job_ref.set(out, merge=True)
        raise


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--job-id", required=True)
    ap.add_argument("--run-url", default="")
    args = ap.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(levelname)s] %(name)s: %(message)s")

    from api.firestore_repository import FirestoreRepository

    repo = FirestoreRepository()
    if not repo.is_connected:
        logger.error("Firestore credentials missing (FIREBASE_CREDENTIALS_JSON secret).")
        return 1
    out = run_job(repo.db, args.job_id, args.run_url)
    print(json.dumps(out, indent=2, default=str))
    return 0 if out.get("status") in ("completed", "rejected_insufficient_data", "superseded") else 1


if __name__ == "__main__":
    sys.exit(main())
