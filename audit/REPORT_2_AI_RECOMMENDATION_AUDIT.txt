# TruckLink AI — Machine Learning & AI Recommendation Audit (Report 2 of 2)

**Audit date:** 10 December 2026
**Mode:** read-only.
- The model, dataset and registry were not modified. Artifact SHA-256 `f02a5d41…` was the same before and after.
- Nothing was retrained or promoted.
- The independent evaluation script lives in the session scratchpad, **not** in the repo.

---

## 1. Actual AI Architecture

| # | Item | What the code actually does | Evidence |
|---|---|---|---|
| 1 | Training dataset | `ml/data/history.csv` (candidate rows), plus `brokers.csv`, `drivers.csv`, `requests.csv` | `ml/data/` |
| 2 | Size | **81,126 candidate rows · 12,500 requests · 300 brokers · 2,400 drivers** | `dataset_metadata.json` |
| 3 | Columns | Broker statistics (rating, reviews, requests, acceptance/completion/cancellation rates, response time, tenure, verified), fleet features (active matching drivers, nearest/average driver distance), shipment features (weight, trip km, vehicle, cargo), the eligibility reason, and labels | `feature_schema.json` |
| 4 | Label | `is_successful` (broker accepted **and** completed). `relevance_grade` 0–3 is used for NDCG and sample weights. | `generate_historical_dataset.py:527–591` |
| 5 | Training script | `ml/training/train_model.py`. Continuous retraining is in `ml/training/retrain_pipeline.py`. | — |
| 6 | Preprocessing | `build_feature_matrix()`: numeric features, availability flags, 9 hand-weighted "priority component" scores, one-hot vehicle and cargo → **44 features** | `training/feature_engineering.py:350` |
| 7 | Algorithm | `HistGradientBoostingClassifier` with **monotonic constraints**, compared against RandomForest and ExtraTrees variants | `model_metadata.json` |
| 8 | Hyperparameters | `max_iter=250, max_depth=6, lr=0.05, min_samples_leaf=25, l2=2.0`; grade weights 3→2.0, 2→1.4 | `model_metadata.json` |
| 9 | Split | `GroupShuffleSplit` by `request_id`: 65% train / 15% validation / 20% test. Also 5-fold `GroupKFold` cross-validation. | `train_model.py:269–277` |
| 10 | Metrics | ROC-AUC, PR-AUC, accuracy, precision, recall, F1, confusion matrix, P@1, P@3, R@3, NDCG@3, MRR, MAP, plus baselines | `train_model.py:85–180` |
| 11 | Format | joblib pickle (283 KB) + feature schema JSON + metadata JSON | `ml/models/` |
| 12 | Loading | `BrokerRecommender` loads it at startup and hot-swaps it from the Firestore registry (polled every 60 s) | `ml/api/main.py:65–128` |
| 13 | Endpoints | `POST /recommend` (Firebase ID token), `/health`, `/ready`, admin `/admin/ml/*`, `POST /internal/ml/scheduled-check` (cron secret) | `ml/api/*.py` |
| 14 | Request flow | Flutter → `/recommend` → Firestore reads (all brokers, drivers, active orders) → **hard eligibility filter** → ML probability → `final = 0.4·ML + 0.6·priority` → sort → top K | `main.py:297–455`; `recommender.py:319–545` |
| 15 | Flutter | `recommendationApiService.dart` (45 s timeout, sends `request_id`); `brokerRecommendationCubit.dart` keeps **only `.first`** | lines 75, 103; cubit 83–94 |
| 16 | Production model | `ml/models/broker_recommender.pkl`, registered as `v001` (`active_model.json`), mirrored to Firestore `MLModelRegistry` and `MLModelArtifacts` chunks | `models/artifact_store.py` |
| 17 | Retraining trigger | (a) GitHub Actions cron every 6 h, which **is invalid** and never ran; (b) a background thread inside `/recommend` on Render, at most once an hour | `.github/workflows/ml_retraining.yml`; `main.py:131` |
| 18 | Automatic? | **The code is real and complete, but it has never run in production.** It waits for ≥ 500 *genuine* labelled outcomes. Live Firestore had 41 orders and 26 completed when last inspected (8 December 2026, per metadata). | `retrain_pipeline.py:552`; `dataset_metadata.json` |
| 19 | Promotion | The candidate is trained → evaluated on a held-out split → compared with production by `compare_and_decide_promotion()` (thresholds + no-regression + composite improvement) → uploaded to the Firestore registry → `MLPipelineState/active_model` is flipped → Render polls and hot-swaps. Rollback goes through `rollback_model_version()`. | `retrain_pipeline.py:357–448, 710–780`; `artifact_store.py:740` |

**Bottom line:** the *engineering* is unusually complete for an FYP: versioned registry, checksums, locks, gates and rollback. The weakness is the *data*: the model has never seen a real interaction.

---

## 2. Dataset Analysis

| Property | Value |
|---|---|
| Source | `synthetic_simulation` (`is_synthetic: true`) |
| Real records | **0** (`genuine_records_count: 0`) |
| Duplicates / missing cells | 0 / 0 (measured) |
| Positive rate (all rows) | 25.2% (20,447 / 81,126) |
| Grade distribution | 0: 60,679 · 1: 4,783 · 2: 8,397 · 3: 7,267 |
| Eligibility | eligible 26,525 · no matching driver 25,843 · broker offline 10,740 · driver unavailable 10,627 · driver too far 7,391 |
| **Eligible brokers per request** | **mean 2.29**; **86.6% of requests have ≤ 3 eligible brokers**; only 309 test requests have > 3 (measured) |
| Positive rate among *eligible* rows (test) | **77.5%** (measured) |

**How the labels were made:** `generate_historical_dataset.py:527–591` builds them from a hand-written formula:
- `accept_logit = −0.35 + 1.7·true_rel + 1.3·prox_factor + 0.7·fleet_slack + 0.5·resp_factor − …`
- then a completion stage and a "satisfaction" stage built from the same ingredients
- **every ineligible row is labelled 0 by construction**

**Consequences:**
1. The model can only learn **the simulator's formula**. Its top feature is `distance_score`, with 0.90 importance. That is because the simulator's `prox_factor` is a sigmoid of driver distance. This "accuracy" measures how well the model recovers its own generator, not real broker behaviour.
2. `true_rel` is a hidden per-broker reliability value that statistics like rating and completion only partly reveal. That is a reasonable design and avoids pure circularity, but the coefficients are invented.
3. **This dataset cannot tell you whether the recommender works for real shippers.** It is a reasonable bootstrap until real data exists.

**Which real events should become training rows** (needed for §7):

| Real event | Training role |
|---|---|
| Recommendation shown (`MLRecommendationEvents`, already logged) | **Exposure record**: the candidate set and point-in-time features. This is the row source. |
| Shipper selects a broker | Implicit positive for *selection* (a separate model or label). Not a quality label on its own. |
| Broker accepts or quotes | Positive for "broker responsiveness" |
| Broker rejects or ignores (times out) | **Negative for the broker** |
| Shipper rejects the quote | Mostly a *price* signal. **Exclude** from the broker-quality label, or model it separately. |
| **Shipper cancels before assignment** | **Exclude.** It is the shipper's decision, not the broker's fault. *The current collector labels it 0 against the broker (ML-07).* |
| Driver assigned | Positive intermediate milestone |
| Driver rejects / no driver found | Negative for the broker (fleet reliability) |
| Order completed | **Main positive.** Grade it using on-time delivery and the review rating. |
| Cancelled after assignment by the broker or driver | **Strong negative** |
| Delivery review 1–5 | Graded relevance (for example, 4–5 → 3, 3 → 2, completed without review → 1) |

---

## 3. Training Pipeline Audit

**What is good:**
- request-grouped splits (no row from one request appears in both train and test)
- `GroupKFold` cross-validation
- a separate test split
- baselines (distance-only, previous v1)
- monotonic constraints, which stop nonsensical rankings like "more cancellations → higher rank"
- deterministic seeds
- atomic writes
- metadata that states its own limitations honestly (`known_limitations`)

**Problems:**
- The headline metrics mix eligible and ineligible rows (ML-02).
- The ranking metrics at K=3 are almost automatically high (ML-03).
- The split is by request, not by time and not by broker. So the test set has **the same 300 brokers** as training. It does not measure new brokers (cold start) or drift.
- The training environment (Python 3.13, sklearn 1.6.1) differs from Render (Python 3.11, sklearn `<1.7`). Pin the versions exactly.

---

## 4. Model Evaluation

### 4.1 Metrics reported by the project (from `model_metadata.json`)

| Split | ROC-AUC | PR-AUC | Accuracy | F1 | Eligible P@1 | Eligible NDCG@3 | Top-3 hit rate |
|---|---|---|---|---|---|---|---|
| Train | 0.9713 | 0.8841 | 0.9282 | 0.872 | 0.893 | 0.9352 | 1.000 |
| Validation | 0.9649 | 0.8463 | 0.9231 | 0.8669 | 0.8749 | 0.9263 | 0.998 |
| **Test** | **0.9678** | **0.8549** | **0.9265** | **0.8684** | **0.8678** | **0.9258** | **0.998** |
| 5-fold CV (mean ± sd) | 0.9656 ± 0.0013 | 0.8503 | 0.9242 | 0.8654 | 0.8659 | 0.9231 | — |

The train and test scores are close, so there is **no sign of overfitting *within* the synthetic world.**

### 4.2 Independent re-evaluation (measured in this audit, test split, the existing artifact)

| Measure | Value | Interpretation |
|---|---|---|
| ROC-AUC, all candidates | 0.9678 | Matches the reported figure. The pipeline is reproducible. |
| **ROC-AUC, eligible candidates only** | **0.6703** | The real discrimination task in production, because ineligible brokers are filtered out *before* the model runs. **The 0.97 comes mostly from spotting ineligible rows**, which the hard filter already does. |
| PR-AUC, eligible only | 0.8553 | High because 77.5% of eligible rows are positive (the baseline is 0.775) |

**Choosing the best broker** (eligible-only, requests with ≥ 2 eligible brokers and ≥ 1 success, n = 1,634):

| Scorer | P@1 | NDCG@1 | NDCG@3 |
|---|---|---|---|
| **ML model** | **0.868** | **0.835** | **0.926** |
| Production blend 0.4·ML + 0.6·priority (*reported in metadata, not re-run*) | 0.859 | — | 0.923 |
| Nearest driver only | 0.835 | 0.786 | 0.908 |
| Highest rating only | 0.834 | 0.746 | 0.889 |
| Random | 0.785 | 0.669 | 0.854 |

**Only requests with more than 3 eligible brokers** (n = 309), the case where "top 3" is a real choice:

| Scorer | P@1 | NDCG@1 | NDCG@3 |
|---|---|---|---|
| ML model | 0.884 | 0.838 | 0.871 |
| Nearest driver | 0.819 | 0.762 | 0.834 |
| Random | 0.786 | 0.624 | 0.720 |

### 4.3 What these numbers do and do not show

1. **Training score:** about 0.97 AUC. **Validation:** about 0.965. **Test:** about 0.968. All three are **synthetic**.
2. **The meaningful synthetic result:** the model beats "nearest driver" by about **+3 to +6 points of P@1** and random by about **+8 to +10 points**. The production blend gives up roughly 1 point of P@1 against the pure model.
3. **Real-world performance: unknown, and impossible to measure yet.** There are no real labelled outcomes. Nobody, including this audit, can state a real accuracy figure.

---

## 5. Recommendation Quality

| Check | Result | Evidence |
|---|---|---|
| Ineligible brokers can appear? | **No.** Hard filter before the ML step. | `recommender.py:362–397` |
| Offline or blocked brokers? | **No.** Checks `is_online`/`isOnline`/`availability_status`/blocked. | `recommender.py:115–141`; `firestore_repository.py:109–125` |
| Broker with no available matching driver? | **No.** Requires ≥ 1 driver with matching vehicle, available, live GPS, fresh heartbeat. | `feature_builder.py:136–330` |
| Vehicle type compatibility enforced? | **Yes.** Normalized canonical types. | `feature_builder.py:88–123, 291–301` |
| Stale GPS / availability treated as fresh? | **No.** Heartbeat must be ≤ **120 s** old; drivers on an active ride are excluded. | `feature_builder.py:27, 221–241`; `main.py:337–360` |
| Zero eligible brokers? | ML is skipped (`ai_executed=false`) and a clear message is returned | `main.py:313–334` |
| Explainability | Reason codes, tags, summary and per-component score breakdown | `recommender.py:143–318` |
| **Returns top 3?** | **No. Exactly 1**, in three places (ML-04) | — |
| Dummy data affecting predictions? | The **model weights** come only from synthetic data. **Live inputs** come from real Firestore, which can be forged (ML-06). | — |

---

## 6. Problems and Risks

### ML-01 — The model has been trained only on synthetic data
- **Severity:** HIGH (quality) · **Essential:** Yes (to be honest about the claim; to plan data collection)
- **Evidence:** `genuine_records_count: 0`; labels come from the formula in `generate_historical_dataset.py:527–591`; `distance_score` importance is 0.90.
- **Impact:** the recommendation reflects the author's assumptions about what makes a good broker, not learned real behaviour.
- **Fix:** keep it as a **cold-start bootstrap**, present it as such in the FYP report, and begin collecting the real events listed in §2.

### ML-02 — Headline accuracy is inflated by rows that production never scores
- **Severity:** MEDIUM · **Essential:** Yes (for correct reporting)
- **Evidence:** ROC-AUC 0.968 on all rows vs **0.670 on eligible rows** (measured).
- **Fix:** report and gate **only eligible-only metrics**, with ranking metrics as the primary measure.

### ML-03 — Top-3 metrics are almost automatically high
- **Severity:** MEDIUM · **Essential:** Yes (for correct reporting)
- **Evidence:** 86.6% of requests have ≤ 3 eligible brokers. With 3 or fewer candidates, the top 3 contains everyone, so "top-3 hit rate 0.998" carries almost no information.
- **Fix:** use **P@1 and NDCG@1**, and NDCG@3 only on requests with > 3 eligible brokers. Always report the lift over the nearest-driver and random baselines (§4.2).

### ML-04 — The top-3 requirement is not met; the system returns 1 broker
- **Severity:** MEDIUM (requirement mismatch) · **Essential:** Yes, if top 3 is required
- **Evidence:**
  - `render.yaml`: `TOP_K_RECOMMENDATIONS: "1"`
  - `ml/api/main.py:71`: `top_k = min(1, max(1, …))`, which forces 1 whatever the environment says
  - `brokerRecommendationCubit.dart:83`: `eligibleRecs.isNotEmpty ? [eligibleRecs.first] : []`
- **Fix:**
  - change the clamp to `min(3, max(1, …))`
  - set `TOP_K_RECOMMENDATIONS=3`
  - make the cubit keep up to 3, and show a ranked list with reason codes
  - log which rank the shipper picked (that rank is the real ranking label)

### ML-05 — The eligibility filter is correct (positive finding)
- **Severity:** INFORMATIONAL
- **Recommendation:** keep it unchanged. It is the most valuable part of the recommender in production.

### ML-06 — Live features and future labels can be poisoned through Firestore
- **Severity:** HIGH · **Essential:** Yes
- **Evidence:** Report 1, APP-02 (anyone can write broker rating and statistics fields) and APP-05 (anyone can create fake completed orders). Both were reproduced in the emulator.
- **Impact:**
  - **Live rankings can be manipulated today.**
  - Once retraining starts, fake "completed" orders become positive labels.
- **Fix:** the Report 1 rule fixes. In the collector, also accept only orders whose `completed` was written by the assigned driver and that have a matching `MLRecommendationEvents` exposure.

### ML-07 — The real-data labelling will produce misleading labels
- **Severity:** MEDIUM · **Essential:** Yes, before any real retraining
- **Evidence:** `real_data_collector.py:145–184` labels `cancelled` and `shipper_rejected_quote` as **0 for the broker**. Shipper cancellation (added in Task 5) is not the broker's failure, and quote rejection is mostly about price.
- **Selection bias:** a real request is only ever sent to **one** broker, so real data has one labelled candidate per request. There are no counterfactuals and no ranking groups. The ranking gate (`min_ranking_groups=20` of multi-candidate groups) will almost never apply.
- **Fix:**
  - Exclude shipper cancellations and quote rejections from the quality label.
  - Join outcomes to the logged exposure (all candidates shown, plus the rank the shipper picked).
  - Treat unpicked candidates as **unlabelled, not negative** (the collector already avoids inventing negatives, which is good).
  - Consider training the real model on **broker acceptance + completion given selection**, and keep the ranking blend.

### ML-08 — Retraining is real code but cannot currently run safely
- **Severity:** MEDIUM · **Essential:** Yes, if you want retraining
- **Evidence:**
  - The GitHub workflow is invalid: `secrets` is used in a step `if:`, and all 10 recent runs failed (Report 1, APP-08).
  - The only other trigger runs training **inside the Render inference instance**, in a background thread (`main.py:131–190`).
- **Fix:** see §8. Train in GitHub Actions or locally, and set `ML_AUTO_RETRAIN_ENABLED=false` on Render.

### ML-09 — The promotion gate's comparison logic is fragile
- **Severity:** MEDIUM · **Essential:** Recommended
- **Evidence** (`retrain_pipeline.py:357–448`, `config/retraining_config.py:54–82`):
  - The challenger needs only **+0.001** composite improvement (`min_primary_improvement`). With 500 real outcomes, the test set is about 100 rows, where sampling noise is about ±0.05. A +0.001 "win" is noise.
  - The champion was trained on synthetic data and is judged on *real* rows. A challenger trained on 400 real rows will probably "beat" it while generalizing worse.
  - The gates are mainly classification metrics, which are not the production objective.
- **Fix:** see §7. Use a temporal holdout, bootstrap confidence intervals, a minimum improvement larger than the noise, and a shadow period.

### ML-10 — Model integrity and dependency pinning
- **Severity:** LOW
- **Evidence:** the model is a joblib **pickle** loaded from Firestore chunks. The SHA-256 is stored in the same registry, so it protects against corruption, not against a compromised Admin SDK key. Nobody else can write it (`allow write: if false`, verified). Training used sklearn 1.6.1, while Render allows `<1.7`.
- **Fix:** pin `scikit-learn==1.6.1`. Keep the service-account key only in Render and GitHub secrets. Optionally sign artifacts with an HMAC key held separately from Firestore.

### ML-11 — The hand-tuned 60% priority score dominates the ML
- **Severity:** LOW / design note
- **Evidence:** `blend_weights` ML 0.4 / priority 0.6. The reported blend P@1 (0.859) is slightly *below* the pure ML score (0.868).
- **Fix:** acceptable for explainability and cold start. Once real data exists, tune the blend weight on a real validation set rather than fixing it.

---

## 7. Retraining Strategy: Evaluating "retrain after 500 new requests"

| Question | Answer |
|---|---|
| 1. Is 500 a sensible threshold? | Reasonable as a **minimum before the first real training**, but only if it counts **mature, labelled outcomes**, not raw requests. At about 26 completed orders in total so far, 500 is months away at FYP scale. |
| 2. Should all requests count equally? | **No.** Count only **final** outcomes (completed, or broker/driver failure). Exclude shipper cancellations, quote rejections, still-open orders and test accounts. |
| 3. Only mature interactions? | **Yes.** Wait until an order is final, plus a short settling window (for example, 24 h after `completed`, so reviews can arrive). |
| 4. Rejected, cancelled, incomplete? | See §2: broker reject → negative; shipper cancel → excluded; driver/broker cancel after assignment → strong negative; open → wait. |
| 5. Count, time, or performance? | **A combination:** retrain when **(≥ N new mature outcomes AND ≥ 7 days since the last run)**, **or** when monitored live metrics drift (for example, the share of top-1 recommendations accepted drops by more than 10 points). Never retrain on count alone. |
| 6. Avoiding low-quality data? | Validate before training: schema, no duplicates, label balance (≥ 10% of each class), ≥ 20 distinct brokers, outcomes linked to an exposure log, and none from test or admin accounts. Otherwise abort the run. *(The pipeline already has a dataset builder; add these as hard checks.)* |
| 7. Preventing a worse model? | **Champion/challenger** on the **same temporal holdout** (the most recent 20% of real outcomes by time). Promote only if the challenger's **eligible-only P@1 and NDCG@1** beat the champion by more than the bootstrap 95% confidence interval, with no regression in the business checks. |
| 8. Versioning | Already implemented (`v001`, `v002`… in `MLModelRegistry`, with checksum, metadata and deployment history). **Keep it.** |
| 9. Rollback | Already implemented (`rollback_model_version`, admin route). Keep `previous_version` loadable. |
| 10. Evaluating before activating | Offline gate (as above) → **shadow mode** for 1–2 weeks (score with both models, serve the champion, log both) → promote only if the challenger's picks match accepted brokers at least as often. |

**Recommended champion/challenger flow:**

```
mature real outcomes ──► validate dataset ──► train Challenger
                                               │
                    same temporal holdout ◄────┘
                               │
     Champion metrics ◄────────┼────────► Challenger metrics (eligible-only P@1, NDCG@1, CIs)
                               │
                 better than CI and business checks pass?
                   │ no                        │ yes
            keep Champion           register vN (inactive) ─► shadow 1–2 weeks
                                                               │
                                                     still better? ─► activate vN
                                                     (keep vN-1 for one-click rollback)
```

**Practical guidance for an FYP:** you will not reach 500 real outcomes soon.
- The honest, professional position is: **"bootstrap model on simulated data + rule-based eligibility; retraining infrastructure is ready and gated; it activates once enough real outcomes exist."**
- Until then, *do not* retrain on a few dozen real orders.

---

## 8. Free Retraining Architecture: Compared Options

All facts were checked against official documentation on 10 December 2026.

| Option | Credit card? | Scheduled or triggered | Secure data access | Save and publish model | Limits | Fit |
|---|---|---|---|---|---|---|
| **Your own computer** | No | Manual (or Windows Task Scheduler) | Service-account JSON kept locally, never committed | Yes: run `retrain_pipeline.py`; it uploads to the Firestore registry; Render hot-swaps | Your time; the machine must be on | **Best for the FYP now.** Simple and fully under your control. |
| **GitHub Actions** (repo is public) | **No.** Standard runners are "free and unlimited on public repositories" ([GitHub Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions)) | Cron + manual dispatch. Scheduled workflows in public repos **auto-disable after 60 days without repo activity** ([disable/enable workflows](https://docs.github.com/actions/managing-workflow-runs/disabling-and-enabling-a-workflow)) | Repository secret `FIREBASE_CREDENTIALS_JSON` (already designed for this) | Yes, through the Firestore registry, as the pipeline does now | 6 h per job; private repos on Free get a monthly allowance (about $12 ≈ 2,000 Linux minutes) | **Best automated option.** It already exists; the workflow file just needs fixing (Report 1, APP-08). |
| Kaggle Notebooks | No card for CPU notebooks (phone verification is commonly required for some features; **not confirmed in official docs**) | Scheduled notebooks exist (daily/weekly/monthly, per Kaggle docs and announcements) | Needs the service-account JSON as a Kaggle Secret | Possible, but awkward | 12 h per session | Possible, but adds a third platform. Not recommended. |
| Google Colab (free) | No | **No reliable scheduling** | Manual upload of credentials | Manual | Interactive sessions; can disconnect | Fine for experiments only |
| Hugging Face Spaces | Per current HF docs, **Docker/Gradio Spaces on free CPU Basic now need a PRO subscription**; only static Spaces are free ([Spaces overview](https://huggingface.co/docs/hub/en/spaces-overview)) | — | — | — | — | **Not a free host** for this FastAPI service |
| **Render free web service** (current inference host) | **No card** ([Render free tier](https://render.com/articles/platforms-with-a-real-free-tier-for-developers-in-2026)) | Not for training | Env secrets | Loads the active model from the Firestore registry | Spins down after 15 min idle (~1 min cold start); 750 instance-hours/month | **Keep it for inference only.** Do not train on it. |

## 9. Firebase Billing Analysis

| Question | Answer (official sources) |
|---|---|
| What does Spark include? | Auth, Firestore with a **daily** allowance of **50,000 reads / 20,000 writes**, FCM, Hosting. Going over **shuts that product off** rather than billing you ([pricing plans](https://firebase.google.com/docs/projects/billing/firebase-pricing-plans)). |
| Are Cloud Functions needed for retraining? | **No.** The design already trains outside Firebase (Render, GitHub or local) using the Admin SDK. |
| Do Cloud Functions need Blaze? | **Yes.** "Cloud Functions for Firebase requires that your project be on the Blaze pricing plan" ([Functions quotas](https://firebase.google.com/docs/functions/quotas)). Your project has **none deployed** (verified). |
| Can a Firestore trigger run on Spark? | **No.** Firestore triggers are Cloud Functions, so Blaze is required. Use the GitHub cron instead. |
| Can Firebase alone retrain? | **No.** Firebase has no free compute for Python training. |
| External compute + Firebase as the database? | **Yes, and this is what the repo already does.** Admin SDK access from GitHub Actions, Render or local works on Spark. |
| Model storage | Cloud Storage now **requires Blaze** (from 3 Feb 2026) ([Storage FAQ](https://firebase.google.com/docs/storage/faqs-storage-changes-announced-sept-2024)). **The repo already stores the 283 KB model as Firestore chunks**, which works on Spark. Each model download costs only a few reads. |
| Credit card required? | **Not for the recommended architecture.** Spark + public GitHub Actions + Render free + local all work without a card. The only card-requiring items in your project are **Cloud Functions** (APP-09) and **Storage** (APP-10). |
| Quota caveat | The pipeline's reads are small. The real Spark risk is the **driver GPS write rate** (Report 1, APP-07), which can exhaust the daily quotas and block the whole app. |

## 10. Recommended Professional Architecture (free, no credit card)

```
 Flutter app ──► Firestore (Spark)  ◄── Admin SDK ──  FastAPI on Render free
   │  orders, outcomes                                 • /recommend: eligibility filter
   │  MLRecommendationEvents (exposures, logged)       •   + active model, top-3
   │                                                   • polls MLPipelineState every 60 s
   │                                                   • ML_AUTO_RETRAIN_ENABLED = false
   ▼
 GitHub Actions (public repo, free)   — or your PC (manual) —
   cron weekly + manual dispatch
   1. collect mature outcomes (exclude shipper cancels / quote rejects)
   2. validate dataset (counts, balance, broker diversity, exposure linkage)
   3. train Challenger (same features, pinned sklearn 1.6.1)
   4. evaluate Champion vs Challenger on the latest-20% temporal holdout
      (eligible-only P@1 / NDCG@1 + bootstrap CI)
   5. if better: register vN as INACTIVE (Firestore chunks) → shadow flag
   6. after shadow period (manual approval in Admin Panel ML page): activate
   7. rollback = flip active_version to vN-1 (already implemented)
```

**This needs almost no new infrastructure:**
- Fix the workflow file.
- Disable in-process retraining on Render.
- Tighten the labels and gates.
- Add a "shadow" state to the existing registry.

---

## 11. Improvement Roadmap

**Essential**
1. Return **top 3** (ML-04): API clamp, `render.yaml`, Flutter cubit and UI. Log the chosen rank.
2. Fix the **labels** (ML-07): exclude shipper cancellations and quote rejections; link outcomes to exposures.
3. Close **feature and label poisoning** (ML-06), using the Report 1 rule fixes APP-02 and APP-05.
4. Report **eligible-only P@1/NDCG@1 with baselines** (ML-02, ML-03) in the FYP write-up instead of 0.97 AUC.
5. **Move training off Render** and fix the GitHub workflow (ML-08).
6. **Strengthen the promotion gate** (ML-09): temporal holdout, confidence intervals, a meaningful minimum improvement, a shadow period.
7. Pin `scikit-learn==1.6.1` (ML-10).

**Optional / advanced**
- A dedicated learning-to-rank objective (for example, LightGBM `lambdarank`), *only* once real multi-candidate exposure data exists. On today's synthetic data it would only fit the simulator better.
- Calibrating the ML probability (isotonic regression) so the 0.4/0.6 blend is meaningful. Tune the blend weight on real validation data.
- Monitoring: daily share of top-1 recommendations accepted, coverage (share of brokers ever recommended), and broker exposure fairness.
- Cold start for new brokers: an exploration slot (for example, rank 3 sometimes goes to a new eligible broker), logged for learning.
- Road distance (OSRM, free and self-hostable) instead of straight-line Haversine, if distance stays the top factor.
- **Not recommended:** deep learning, feature stores or paid MLOps platforms. Gradient boosting with monotonic constraints is the right model family for this data size.

---

## 12. Final AI Verdict

| # | Question | Answer |
|---|---|---|
| 1 | Correctly implemented? | **Yes as software.** Clean pipeline, grouped splits, gates, registry and rollback. **No as a learned real-world model:** it has learned a simulator. |
| 2 | Technically suitable? | **Yes.** Hard eligibility filtering + gradient-boosted scoring + an explainable priority blend is a sound design for broker matching. |
| 3 | Dataset sufficient? | **No for real-world claims** (0 real rows). **Yes as a cold-start bootstrap.** |
| 4 | Evaluated correctly? | **Partly.** The method is correct, but the headline metrics (0.97 AUC, ~1.0 top-3 hit) are inflated. Honest numbers: eligible-only AUC **0.67**; P@1 **0.868** vs **0.835** nearest-driver vs **0.785** random (synthetic test split). |
| 5 | Top-3 satisfied? | **No. It returns 1** (hard clamp in `main.py:71`, `render.yaml`, and `.first` in Flutter). |
| 6 | Is retraining at 500 necessary? | **Not now.** Useful later, if it counts *mature, correctly labelled* outcomes, is combined with a time floor, and goes through champion/challenger with a shadow period. |
| 7 | Is retraining real or planned? | **Real code, never executed:** the workflow is invalid, the threshold is unmet, and the only other trigger is unsafe (inside Render). |
| 8 | Possible without paid Firebase? | **Yes.** Training runs outside Firebase; the model is stored in Firestore chunks (works on Spark). |
| 9 | Possible without a credit card? | **Yes:** local PC + GitHub Actions (public repo) + Render free + Firebase Spark. |
| 10 | Best architecture | §10: GitHub Actions or a local trainer → gated challenger → inactive registry entry → shadow → activate. Render serves inference only. |
| 11 | Fix first | Top-3 output, the rule-level poisoning fixes, label definitions, honest metrics, workflow fix + disable in-process retraining. |
| 12 | Keep unchanged | Eligibility filter, heartbeat freshness, monotonic HGB, artifact registry and rollback, exposure logging, reason codes and explanations. |

---

# PART 8 — Combined Priority Summary (Reports 1 and 2)

| ID | Issue | Module | Severity | Essential? | Recommended Action |
|---|---|---|---|---|---|
| APP-01 | Anyone can join and read any private chat | Chat / Rules | CRITICAL | Yes | Participant-only update; freeze `participants` |
| APP-02 | Anyone can rewrite broker/driver ratings and stats (AI features) | Broker/Driver/AI | HIGH | Yes | Server-side aggregates, or review-bound rule validation |
| APP-03 | Blocked broker/driver can self-unblock; broker can self-verify | Admin/Rules | HIGH | Yes | Deny `status`/verification fields to owners |
| APP-04 | Participants can change fares and set `completed` | Orders/Financials | HIGH | Yes | Freeze money fields; status transition map in rules |
| APP-05 | Anyone can create fake orders, inbox requests, offers | Database/AI | HIGH | Yes | Require caller identity + pending state on create |
| APP-06 | All profiles and live driver GPS readable by any user | Privacy | HIGH | Yes | Owner/counterparty/admin reads; public profile split |
| APP-07 | 2-second GPS writes exhaust the Spark quota | Driver/Perf | HIGH | Yes (on Spark) | Throttle writes to ~50 m / 30–60 s; 60 s heartbeat |
| ML-06 | Live features and future labels can be poisoned | AI | HIGH | Yes | Rule fixes + collector exposure linkage |
| ML-01 | Model trained only on synthetic data | AI | HIGH (quality) | Yes (disclosure + data plan) | Treat as bootstrap; collect real exposures/outcomes |
| ML-04 | Returns 1 broker, not 3 | AI/Flutter | MEDIUM | Yes | Clamp to 3, env var, cubit and UI list |
| ML-07 | Shipper cancels/quote rejections labelled as broker failures | AI | MEDIUM | Yes | Exclude; link outcomes to exposures |
| ML-08 / APP-08 | Retraining workflow invalid; training runs inside Render | AI/CI | MEDIUM | Yes | Fix `if:` secret usage; `ML_AUTO_RETRAIN_ENABLED=false` |
| ML-09 | Promotion gate threshold below noise; synthetic champion vs real | AI | MEDIUM | Recommended | Temporal holdout, CIs, shadow period |
| ML-02/03 | Headline metrics inflated | AI | MEDIUM | Yes (reporting) | Report eligible-only P@1/NDCG@1 + baselines |
| APP-09 | No Cloud Functions; Admin callables broken | Admin | MEDIUM | Yes | Move to FastAPI admin routes |
| APP-10 | Storage needs Blaze (photo upload) | Shipper | MEDIUM | Yes | Blaze, or avoid Storage |
| APP-11 | API dev-mode auth bypass if `ENVIRONMENT` unset | API | MEDIUM | Yes | Default to production; fail closed |
| APP-12 | CORS `*`, raw errors, no rate limit | API | MEDIUM | Recommended | Restrict origins; generic errors; per-UID limit |
| APP-13 | N+1 Firestore reads per recommendation | API/Perf | MEDIUM | Recommended | 15–30 s snapshot cache; single driver query |
| APP-14 | Order counter writable / random fallback | Database | MEDIUM | Yes | Increment-by-one rule; no random fallback |
| APP-15 | Notification spoofing | Notifications | MEDIUM | Recommended | Counterparty check |
| APP-16 | Duplicate or early reviews | Reviews | MEDIUM | Yes | One per order per reviewer; completed only |
| APP-17 | Order ID collision / request reuse | Shipper | MEDIUM (risk) | Recommended | Firestore auto-IDs; clear `currentRequest` |
| APP-18 | Training thread inside the inference server | API | MEDIUM | Yes | Disable on Render |
| APP-19 | Render cold start vs 45 s timeout | Shipper/API | MEDIUM | Recommended | Warm-up ping; waking-up UI; manual fallback |
| APP-20 | Order mirror drift | Database | MEDIUM (risk) | Recommended | Read canonical `Orders` in detail views |
| APP-21 | npm audit: 1 critical, 6 high (transitive) | Admin | MEDIUM | Recommended | `npm audit fix`; rebuild |
| ML-10 | Pickle artifact; sklearn not pinned | AI | LOW | Recommended | Pin `scikit-learn==1.6.1` |
| ML-11 | 60% hand-tuned blend dominates the ML | AI | LOW | Optional | Tune on real data later |
| APP-22 | Failing presence unit test (already failing before) | Driver | LOW | Recommended | Reconcile test vs `evaluatePresence` |
| APP-23 | Admin check differs between rules and API | Admin | LOW | Optional | Require claim AND document everywhere |
| APP-24 | Lint warnings | Admin | LOW | Optional | Fix the hook dependencies |
| APP-25 | Dead rule helpers | Rules | LOW | Optional | Remove or implement `isNotBlocked` |
| APP-26 | Indexes not exported to the repo | Database | LOW | Optional | Export `firestore.indexes.json` |
| APP-27 | Public repository | Repo | INFO | Optional | Private if required |
| APP-28 | Nominatim usage policy | Shipper | LOW | Optional | Keep submit-only search |

### Priority 1 — Must Fix
APP-01 · APP-02 · APP-03 · APP-04 · APP-05 · APP-06 · APP-07 · ML-06 · ML-04 · ML-07 · APP-08/ML-08 + APP-18 · APP-11 · APP-14 · APP-16 · ML-02/03 (honest reporting)

### Priority 2 — Should Improve
APP-09 · APP-10 · APP-12 · APP-13 · APP-15 · APP-17 · APP-19 · APP-20 · APP-21 · ML-09 · ML-10 · APP-22

### Priority 3 — Optional
ML-11 · APP-23 · APP-24 · APP-25 · APP-26 · APP-27 · APP-28 · the advanced items in §11 (learning-to-rank, calibration, exploration, road distance)

---

## What could not be verified
- **The Firebase billing plan** (Spark vs Blaze), and therefore whether Storage uploads currently work.
- **The Storage security rules:** not in the repo; managed only in the console.
- **Composite indexes:** not exported.
- **The live Render environment variables** (`ENVIRONMENT`, `ML_AUTO_RETRAIN_ENABLED`, whether secrets are set), and the GitHub repo variables and secrets (`ENABLE_ML_AUTO_RETRAIN`).
- **The exact cause of each failed workflow run:** the logs need GitHub authentication. The pattern (failing `push` runs on a workflow that has no `push` trigger) plus the documented `secrets`-in-`if` restriction strongly indicates a workflow-file validation error.
- **Real-world recommendation accuracy:** there are no real labelled outcomes yet.
- **Device and runtime behaviour:** no app was run on a phone during this audit.

## Sources (official documentation, checked 10 December 2026)
- [Firebase pricing plans](https://firebase.google.com/docs/projects/billing/firebase-pricing-plans) · [Firebase pricing](https://firebase.google.com/pricing)
- [Cloud Functions quotas (Blaze requirement)](https://firebase.google.com/docs/functions/quotas)
- [Cloud Storage for Firebase billing changes (Blaze from 3 Feb 2026)](https://firebase.google.com/docs/storage/faqs-storage-changes-announced-sept-2024)
- [GitHub Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions) · [Product usage included](https://docs.github.com/en/billing/reference/product-usage-included)
- [Disabling and enabling a workflow (60-day rule)](https://docs.github.com/actions/managing-workflow-runs/disabling-and-enabling-a-workflow)
- [Workflow syntax (secrets not allowed in `if:`)](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax) · [Contexts reference](https://docs.github.com/en/actions/reference/context-and-expression-syntax-for-github-actions)
- [Render: platforms with a real free tier (2026)](https://render.com/articles/platforms-with-a-real-free-tier-for-developers-in-2026) · [Render free instance types](https://render.com/blog/free-tier)
- [Hugging Face Spaces overview](https://huggingface.co/docs/hub/en/spaces-overview) · [Spaces GPUs/hardware](https://huggingface.co/docs/hub/en/spaces-gpus)
- [Kaggle Notebooks docs](https://www.kaggle.com/docs/notebooks)
