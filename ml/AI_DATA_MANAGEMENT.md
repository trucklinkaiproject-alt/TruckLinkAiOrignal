# AI recommendation, data management and retraining

## Live recommendation (Render, `/recommend`, unchanged request/response contract)

1. Hard eligibility filters (never overridden by the model): broker online and not
   blocked; at least one driver who is online, available, has the **exact** vehicle
   type, a valid GPS fix, a fresh heartbeat, is not on an active ride, and is within
   `MAX_ACCEPTABLE_DRIVER_DISTANCE_KM`.
2. The champion model predicts the probability of successful completion for every
   eligible broker, for this specific shipment (shipment features + that broker's
   closest eligible driver + broker history).
3. Final ranking, strategy C `ml_distance_performance` (`inference/ranking_strategy.py`):

   | Factor | Weight |
   |---|---|
   | Closest eligible driver's proximity | **0.30** (must be strictly the largest) |
   | ML success probability | 0.25 |
   | Low cancellation rate | 0.25 |
   | Completion rate | 0.15 |
   | Genuine rating weighted by review count | 0.05 |

   The weights come from a validation grid (see `reports/model_selection_report.md`), not from
   intuition. They can be changed with `RANKING_STRATEGY` / `RANKING_WEIGHT_<KEY>`; the code refuses
   any set in which distance is not strictly the top weight.
4. Exactly **one** broker is returned (`top_k = 1`, not configurable).

Reproduce the evaluation: `cd ml && python -m training.model_selection_report`.

**Data honesty:** every row in `ml/data/` is synthetic (`is_synthetic=True`). Its
labels come from the simulation in `training/generate_historical_dataset.py`. The
reported metrics describe agreement with that simulation, not real-world accuracy.
The champion (v001) was trained on that synthetic data and stays the champion until
genuine outcomes allow a real retraining.

## Real outcome collection

`training/real_data_collector.py` turns finished, non-synthetic orders into
`MLTrainingOutcomes/{order}_{broker}` documents (stable ids, de-duplicated). Orders
without a reliable outcome are skipped and counted as invalid. Shipper-initiated
cancellations and rejections are never labelled as broker failures. Run it from
the Admin Panel ("Sync Genuine Outcomes") or as part of a training job.

## Admin Panel → AI Pipeline page

* **AI Data Management:** live Firestore counts (aggregation queries, cheap on
  quota). When the quota is exhausted, the last synchronised figures are shown and
  labelled *cached*. Counts are never invented.
* **CSV exports** (Requests, Brokers, Drivers, Training records):
  `GET /admin/exports/{dataset}.csv`.
  * Built server-side from every page (500 per page), de-duplicated.
  * Tokens and secrets are stripped.
  * A quota failure returns HTTP 429; a partial file is never returned.
* **Model Retraining:** milestones 500 / 1,000 / 5,000 / 10,000 *valid genuine*
  outcomes (`ML_TRAINING_MILESTONES`). The button is enabled at the first milestone.

## Retraining flow (no Firebase Cloud Functions, no Blaze plan)

```
Admin Panel --(Firebase ID token)--> Render POST /admin/ml/retrain-request
   checks: admin claim, >= 500 valid genuine outcomes, no job queued/running
   --(GITHUB_DISPATCH_TOKEN, server-side only)--> GitHub workflow_dispatch
GitHub Actions (.github/workflows/ml_retraining.yml, concurrency 1)
   python -m training.run_retrain_job
   sync outcomes -> re-check eligibility -> train candidate -> evaluate vs champion
   on the same split -> promote only if all gates pass -> record result
Render polls MLModelRegistry (ML_ACTIVE_MODEL_POLL_SECONDS) and hot-reloads.
```

Model artifacts are stored as versioned chunks in `MLModelArtifacts/{version}/chunks`
plus `MLModelRegistry`, so a promoted model survives Render restarts and redeploys.
The previous champion stays registered for rollback (Admin Panel → Rollback).

### One-time setup (by the project owner)

1. **GitHub repository secret** `FIREBASE_CREDENTIALS_JSON`: the service-account JSON.
2. **Render environment variable** `GITHUB_DISPATCH_TOKEN`: a fine-grained GitHub
   token limited to this repository with *Actions: Read and write*. It never reaches
   the browser.

## Firestore additions (all in existing admin-only collections; no rule changes)

| Document | Fields | Written by |
|---|---|---|
| `MLPipelineState/data_stats_cache` | `stats`, `synced_at_utc` | Render (Admin SDK) |
| `MLPipelineState/retrain_job` | `job_id`, `status` (queued/running/completed/failed/rejected_insufficient_data), `stage`, `requested_by_*`, `requested_at_utc`, `started_at_utc`, `finished_at_utc`, `github_run_url`, `pipeline_status`, `promoted`, `candidate_version`, `active_version`, `rejection_reasons`, `message` | Render + GitHub job |
| `MLPipelineState/trigger_state` (existing) | + `total_genuine_outcome_records`, `last_trained_at_outcome_count`, `last_trained_job_id`, `last_sync_summary.synthetic_skipped`, `last_sync_summary.invalid_skipped` | collector / job |

`MLPipelineState` is already `read: isAdmin()`, `write: false` (server only), so the
existing rules cover these documents.

## Shipper app: Pending Sync queue

If creating a shipment request fails because Firebase is out of quota or
unreachable:
* The complete request is saved on the device (`PendingOrderSyncService`,
  SharedPreferences).
* The shipper sees **"saved on this device, not sent yet"** and a *Pending Sync*
  banner on the home screen. It is never reported as submitted.
* Retries happen automatically with backoff (30 s, doubling, capped at 30 min), on
  app resume, or via "Retry now".
* Before any resend the server is checked for `Orders/{orderId}`, so a write that
  already landed is never duplicated.
* An item is removed only after Firestore confirms the order.
