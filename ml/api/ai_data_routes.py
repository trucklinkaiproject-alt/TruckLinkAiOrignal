"""
AI data-management routes for the Admin Panel.

  GET  /admin/ml/data-stats            live Firestore counts (aggregation queries),
                                       cached copy when the daily quota is exhausted
  GET  /admin/exports/{dataset}.csv    full paginated CSV export (requests, brokers,
                                       drivers, training-outcomes)
  POST /admin/ml/retrain-request       admin-initiated retraining, executed by a
                                       GitHub Actions workflow (never on Render)
  GET  /admin/ml/retrain-job           status of the latest retraining job

All routes require verify_admin_token (Firebase ID token + admin claim + active
Admins doc). No secret is ever returned to the browser: the GitHub token lives
only in this server's environment (GITHUB_DISPATCH_TOKEN).
"""
from __future__ import annotations

import csv
import io
import json
import logging
import os
import urllib.error
import urllib.request
import uuid
from datetime import date, datetime, timedelta, timezone
from typing import Any, Callable, Dict, Iterable, List, Optional, Tuple

from fastapi import APIRouter, Depends, HTTPException, Response, status

from api.auth import verify_admin_token

logger = logging.getLogger("trucklink.ai_data_routes")

ai_data_router = APIRouter(tags=["Admin AI Data Management"])

STATE_COLLECTION = "MLPipelineState"
STATS_CACHE_DOC = "data_stats_cache"
RETRAIN_JOB_DOC = "retrain_job"
TRIGGER_STATE_DOC = "trigger_state"

EXPORT_DATASETS: Dict[str, str] = {
    "requests": "Orders",
    "brokers": "Broker",
    "drivers": "Driver",
    "training-outcomes": "MLTrainingOutcomes",
}
# Never export credentials / push tokens, whatever collection they sit in.
_SENSITIVE_KEY_PARTS = ("token", "password", "secret", "private_key", "fcm")
EXPORT_PAGE_SIZE = 500
JOB_STALE_AFTER = timedelta(hours=3)

_db_provider: Optional[Callable[[], Any]] = None
_stats_memory_cache: Dict[str, Any] = {}


def configure_ai_data_routes(*, db_provider: Callable[[], Any]) -> None:
    global _db_provider
    _db_provider = db_provider


def _db() -> Any:
    db = _db_provider() if _db_provider else None
    if db is None:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, "Firestore is not connected on this server.")
    return db


def _utc_now() -> datetime:
    return datetime.now(timezone.utc)


def is_quota_error(exc: BaseException) -> bool:
    """True for Firestore 'RESOURCE_EXHAUSTED' / HTTP 429 (daily quota used up)."""
    name = type(exc).__name__
    text = str(exc).lower()
    return name in ("ResourceExhausted", "TooManyRequests") or "resource_exhausted" in text \
        or "quota exceeded" in text or "429" in text


# ────────────────────────────── milestones ───────────────────────────────
def training_milestones() -> List[int]:
    raw = os.getenv("ML_TRAINING_MILESTONES", "500,1000,5000,10000")
    vals = sorted({int(x) for x in raw.split(",") if x.strip().isdigit() and int(x) > 0})
    return vals or [500, 1000, 5000, 10000]


def retraining_eligibility(valid_genuine_outcomes: int, last_trained_count: int = 0) -> Dict[str, Any]:
    """Eligibility is computed ONLY from valid, genuine, labelled outcomes."""
    ms = training_milestones()
    minimum = ms[0]
    upcoming = [m for m in ms if m > last_trained_count]
    next_ms = upcoming[0] if upcoming else None
    return {
        "milestones": ms,
        "minimum_required": minimum,
        "valid_genuine_outcomes": int(valid_genuine_outcomes),
        "last_trained_at_outcome_count": int(last_trained_count),
        "next_milestone": next_ms,
        "milestone_reached": next_ms is not None and valid_genuine_outcomes >= next_ms,
        "remaining_to_next_milestone": max(0, (next_ms or 0) - valid_genuine_outcomes) if next_ms else 0,
        "manual_retraining_allowed": valid_genuine_outcomes >= minimum,
    }


# ─────────────────────────────── data stats ──────────────────────────────
def _count(query: Any) -> int:
    res = query.count(alias="n").get()
    first = res[0]
    item = first[0] if isinstance(first, (list, tuple)) else first
    return int(item.value)


def compute_live_stats(db: Any) -> Dict[str, Any]:
    from google.cloud.firestore_v1.base_query import FieldFilter

    orders = db.collection("Orders")

    def by_status(*values: str) -> int:
        if len(values) == 1:
            return _count(orders.where(filter=FieldFilter("status", "==", values[0])))
        return _count(orders.where(filter=FieldFilter("status", "in", list(values))))

    total = _count(orders)
    completed = by_status("completed", "delivered")
    cancelled = by_status("cancelled")
    rejected = by_status("rejected")
    pending = by_status("pending")
    synthetic_orders = _count(orders.where(filter=FieldFilter("is_synthetic", "==", True)))
    outcomes = db.collection("MLTrainingOutcomes")
    outcome_records = _count(outcomes)
    training_ready = _count(outcomes.where(filter=FieldFilter("eligible_for_training", "==", True)))

    trig_snap = db.collection(STATE_COLLECTION).document(TRIGGER_STATE_DOC).get()
    trig = trig_snap.to_dict() if getattr(trig_snap, "exists", False) else {}
    summary = (trig or {}).get("last_sync_summary") or {}
    terminal = completed + cancelled + rejected
    return {
        "orders": {
            "total_shipment_requests": total,
            "completed": completed,
            "cancelled": cancelled,
            "rejected": rejected,
            "pending": pending,
            "other_in_progress": max(0, total - terminal - pending),
        },
        "brokers": _count(db.collection("Broker")),
        "drivers": _count(db.collection("Driver")),
        "synthetic_orders": synthetic_orders,
        "training": {
            "genuine_labeled_outcomes": outcome_records,
            "training_ready_records": training_ready,
            "labeled_but_not_training_ready": max(0, outcome_records - training_ready),
            "invalid_or_incomplete_orders_last_sync": summary.get("invalid_skipped",
                                                                 summary.get("invalid_or_synthetic_skipped")),
            "synthetic_orders_skipped_last_sync": summary.get("synthetic_skipped"),
            "awaiting_synchronization": max(0, terminal - synthetic_orders - outcome_records
                                            - int(summary.get("invalid_skipped") or 0)),
            "last_outcome_sync_at_utc": (trig or {}).get("last_sync_at_utc"),
            "last_trained_at_outcome_count": int((trig or {}).get("last_trained_at_outcome_count") or 0),
        },
        "definitions": {
            "genuine_labeled_outcomes": "MLTrainingOutcomes records built from finished, non-synthetic orders",
            "training_ready_records": "outcome records whose label and recommendation-time features passed validation",
            "awaiting_synchronization": "finished genuine orders not yet converted into outcome records "
                                        "(run 'Sync outcomes')",
            "total_shipment_requests": "all root Orders documents; NOT the number of training examples",
        },
    }


@ai_data_router.get("/admin/ml/data-stats")
def get_data_stats(refresh: bool = True, admin: Dict[str, Any] = Depends(verify_admin_token)) -> Dict[str, Any]:
    db = _db()
    cache_ref = db.collection(STATE_COLLECTION).document(STATS_CACHE_DOC)
    if refresh:
        try:
            stats = compute_live_stats(db)
            stats["training"]["eligibility"] = retraining_eligibility(
                stats["training"]["training_ready_records"], stats["training"]["last_trained_at_outcome_count"])
            snap = {"stats": stats, "synced_at_utc": _utc_now().isoformat()}
            _stats_memory_cache.update(snap)
            try:
                cache_ref.set(snap)
            except Exception as exc:  # cache write is best-effort
                logger.info(f"data stats cache write skipped: {exc}")
            return {**snap, "freshness": "live", "quota_exceeded": False}
        except Exception as exc:
            quota = is_quota_error(exc)
            logger.warning(f"Live data stats failed (quota={quota}): {type(exc).__name__}")
            cached = dict(_stats_memory_cache)
            if not cached:
                try:
                    cs = cache_ref.get()
                    cached = cs.to_dict() if getattr(cs, "exists", False) else {}
                except Exception:
                    cached = {}
            if cached.get("stats"):
                return {**cached, "freshness": "cached", "quota_exceeded": quota,
                        "message": ("Firebase daily quota exceeded; showing the last synchronised figures."
                                    if quota else "Live figures unavailable; showing the last synchronised figures.")}
            raise HTTPException(
                status.HTTP_429_TOO_MANY_REQUESTS if quota else status.HTTP_503_SERVICE_UNAVAILABLE,
                "Firebase daily quota exceeded and no cached figures exist yet. Try again after the quota resets."
                if quota else "Live figures are unavailable and no cached figures exist yet.",
            )
    cached = dict(_stats_memory_cache)
    if not cached:
        cs = cache_ref.get()
        cached = cs.to_dict() if getattr(cs, "exists", False) else {}
    if not cached.get("stats"):
        raise HTTPException(status.HTTP_404_NOT_FOUND, "No cached figures yet; request live figures.")
    return {**cached, "freshness": "cached", "quota_exceeded": False}


# ───────────────────────────────── CSV ───────────────────────────────────
def _cell(value: Any) -> str:
    if value is None:
        return ""
    if isinstance(value, (datetime, date)):
        return value.isoformat()
    if hasattr(value, "isoformat"):
        try:
            return value.isoformat()
        except Exception:
            pass
    if hasattr(value, "latitude") and hasattr(value, "longitude"):  # GeoPoint
        return f"{value.latitude},{value.longitude}"
    if isinstance(value, (dict, list)):
        return json.dumps(value, default=str, ensure_ascii=False)
    if isinstance(value, bool):
        return "true" if value else "false"
    return str(value)


def _is_sensitive(key: str) -> bool:
    k = key.lower()
    return any(part in k for part in _SENSITIVE_KEY_PARTS)


def iter_collection_pages(db: Any, collection: str, page_size: int = EXPORT_PAGE_SIZE) -> Iterable[Tuple[str, Dict[str, Any]]]:
    """Every document, ordered by id, page by page (never only the first page)."""
    last_snap: Any = None
    coll = db.collection(collection)
    while True:
        q = coll.order_by("__name__").limit(page_size)  # order by document id
        if last_snap is not None:
            q = q.start_after(last_snap)  # cursor = last snapshot, no extra read
        docs = list(q.stream())
        for d in docs:
            yield d.id, (d.to_dict() or {})
        if len(docs) < page_size:
            return
        last_snap = docs[-1]


def rows_to_csv(rows: Iterable[Tuple[str, Dict[str, Any]]]) -> Tuple[str, int]:
    seen, records, keys = set(), [], set()
    for doc_id, data in rows:
        if doc_id in seen:  # duplicate protection across page boundaries
            continue
        seen.add(doc_id)
        clean = {k: v for k, v in data.items() if not _is_sensitive(k)}
        keys.update(clean)
        records.append((doc_id, clean))
    header = ["document_id"] + sorted(keys)
    buf = io.StringIO()
    w = csv.writer(buf, lineterminator="\n")
    w.writerow(header)
    for doc_id, data in records:
        w.writerow([doc_id] + [_cell(data.get(k)) for k in header[1:]])
    return buf.getvalue(), len(records)


@ai_data_router.get("/admin/exports/{dataset}.csv")
def export_dataset_csv(dataset: str, admin: Dict[str, Any] = Depends(verify_admin_token)) -> Response:
    collection = EXPORT_DATASETS.get(dataset)
    if collection is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, f"Unknown dataset '{dataset}'.")
    db = _db()
    try:
        # Build the whole file before responding so a quota failure half-way
        # can never be delivered as if it were a complete export.
        body, n = rows_to_csv(iter_collection_pages(db, collection))
    except HTTPException:
        raise
    except Exception as exc:
        if is_quota_error(exc):
            raise HTTPException(status.HTTP_429_TOO_MANY_REQUESTS,
                                "Firebase daily quota exceeded; the export was NOT completed. "
                                "Try again after the quota resets.")
        logger.error(f"Export {dataset} failed: {type(exc).__name__}")
        raise HTTPException(status.HTTP_500_INTERNAL_SERVER_ERROR, "Export failed; nothing was exported.")
    stamp = _utc_now().strftime("%Y%m%d_%H%M%S")
    return Response(
        content=body,
        media_type="text/csv; charset=utf-8",
        headers={
            "Content-Disposition": f'attachment; filename="trucklink_{dataset}_{stamp}.csv"',
            "X-Export-Row-Count": str(n),
            "X-Export-Generated-At": _utc_now().isoformat(),
            "Access-Control-Expose-Headers": "Content-Disposition, X-Export-Row-Count, X-Export-Generated-At",
        },
    )


# ─────────────────────────────── retraining ──────────────────────────────
def _github_dispatch(job_id: str, requested_by: str) -> None:
    token = (os.getenv("GITHUB_DISPATCH_TOKEN") or "").strip()
    repo = (os.getenv("GITHUB_REPOSITORY") or "trucklinkaiproject-alt/TruckLinkAiOrignal").strip()
    workflow = (os.getenv("GITHUB_RETRAIN_WORKFLOW") or "ml_retraining.yml").strip()
    ref = (os.getenv("GITHUB_RETRAIN_REF") or "main").strip()
    if not token:
        raise HTTPException(
            status.HTTP_503_SERVICE_UNAVAILABLE,
            "Retraining runner is not configured: set GITHUB_DISPATCH_TOKEN on the Render service.",
        )
    req = urllib.request.Request(
        f"https://api.github.com/repos/{repo}/actions/workflows/{workflow}/dispatches",
        data=json.dumps({"ref": ref, "inputs": {"job_id": job_id, "requested_by": requested_by}}).encode(),
        method="POST",
        headers={
            "Authorization": f"Bearer {token}",
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "trucklink-ai-retrain",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            if resp.status not in (200, 201, 204):
                raise HTTPException(status.HTTP_502_BAD_GATEWAY, f"GitHub returned HTTP {resp.status}.")
    except urllib.error.HTTPError as e:
        raise HTTPException(status.HTTP_502_BAD_GATEWAY,
                            f"GitHub refused the training request (HTTP {e.code}). Check the token's Actions permission.")
    except urllib.error.URLError:
        raise HTTPException(status.HTTP_502_BAD_GATEWAY, "Could not reach GitHub to start training.")


def _parse_time(v: Any) -> Optional[datetime]:
    if isinstance(v, datetime):
        return v if v.tzinfo else v.replace(tzinfo=timezone.utc)
    if isinstance(v, str):
        try:
            return datetime.fromisoformat(v.replace("Z", "+00:00"))
        except ValueError:
            return None
    return None


def job_is_active(job: Dict[str, Any], now: Optional[datetime] = None) -> bool:
    if job.get("status") not in ("queued", "running"):
        return False
    started = _parse_time(job.get("requested_at_utc"))
    return started is not None and (now or _utc_now()) - started < JOB_STALE_AFTER


@ai_data_router.post("/admin/ml/retrain-request")
def request_retraining(admin: Dict[str, Any] = Depends(verify_admin_token)) -> Dict[str, Any]:
    db = _db()
    from google.cloud import firestore as gfs

    try:
        trig_snap = db.collection(STATE_COLLECTION).document(TRIGGER_STATE_DOC).get()
        trig = trig_snap.to_dict() if getattr(trig_snap, "exists", False) else {}
        valid = int((trig or {}).get("total_collected_eligible_outcomes") or 0)
        elig = retraining_eligibility(valid, int((trig or {}).get("last_trained_at_outcome_count") or 0))
    except Exception as exc:
        if is_quota_error(exc):
            raise HTTPException(status.HTTP_429_TOO_MANY_REQUESTS,
                                "Firebase daily quota exceeded; cannot verify training data right now.")
        raise
    if not elig["manual_retraining_allowed"]:
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            f"Not enough genuine labelled outcomes: {valid} valid, {elig['minimum_required']} required. "
            "Synthetic or invalid records do not count.",
        )

    job_ref = db.collection(STATE_COLLECTION).document(RETRAIN_JOB_DOC)
    job_id = f"job_{_utc_now().strftime('%Y%m%d%H%M%S')}_{uuid.uuid4().hex[:6]}"
    new_job = {
        "job_id": job_id,
        "status": "queued",
        "requested_by_uid": admin.get("uid", ""),
        "requested_by_email": admin.get("email", ""),
        "requested_at_utc": _utc_now().isoformat(),
        "valid_genuine_outcomes_at_request": valid,
        "runner": "github_actions",
    }

    @gfs.transactional
    def _claim(txn: Any) -> Optional[Dict[str, Any]]:
        snap = job_ref.get(transaction=txn)
        cur = snap.to_dict() if getattr(snap, "exists", False) else {}
        if cur and job_is_active(cur):
            return cur
        txn.set(job_ref, new_job)
        return None

    active = _claim(db.transaction())
    if active:
        raise HTTPException(status.HTTP_409_CONFLICT,
                            f"A retraining job is already {active.get('status')} ({active.get('job_id')}).")
    try:
        _github_dispatch(job_id, admin.get("email") or admin.get("uid") or "admin")
    except HTTPException as exc:
        job_ref.set({"status": "failed", "finished_at_utc": _utc_now().isoformat(),
                     "message": exc.detail}, merge=True)
        raise
    try:
        db.collection("AuditLogs").add({
            "adminId": admin.get("uid", ""), "adminEmail": admin.get("email", ""),
            "action": "ml_retrain_requested", "targetCollection": STATE_COLLECTION,
            "targetId": job_id, "timestamp": gfs.SERVER_TIMESTAMP,
            "details": {"valid_genuine_outcomes": valid, "runner": "github_actions"},
        })
    except Exception:
        pass
    return {"success": True, "job": new_job, "eligibility": elig}


@ai_data_router.get("/admin/ml/retrain-job")
def get_retrain_job(admin: Dict[str, Any] = Depends(verify_admin_token)) -> Dict[str, Any]:
    db = _db()
    try:
        snap = db.collection(STATE_COLLECTION).document(RETRAIN_JOB_DOC).get()
    except Exception as exc:
        if is_quota_error(exc):
            raise HTTPException(status.HTTP_429_TOO_MANY_REQUESTS, "Firebase daily quota exceeded.")
        raise
    job = snap.to_dict() if getattr(snap, "exists", False) else None
    if job and job.get("status") in ("queued", "running") and not job_is_active(job):
        job = {**job, "status": "stale", "message": "No update for over 3 hours; the run probably failed. "
                                                    "Check the GitHub Actions log, then start a new job."}
    return {"job": job, "runner_configured": bool((os.getenv("GITHUB_DISPATCH_TOKEN") or "").strip())}
