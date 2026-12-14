# TruckLink AI — Complete AI/ML Module Technical Investigation & Viva Defense Guide

> **Document Purpose:** Strictly read-only technical audit and complete explanation of the AI/ML Broker Recommendation System integrated into TruckLink AI, prepared for Final Year Project (FYP) presentation, technical viva, and live demonstration defense.
> **Verification Standard:** Every file path, symbol name, hyperparameter, dataset count, formula, API endpoint, and metric below was directly inspected in the codebase and existing saved artifacts. Metrics not recorded by the existing training script are explicitly marked as **NOT MEASURED IN THE EXISTING IMPLEMENTATION** (with clearly labeled read-only artifact verification where noted).

---

## 1. AI Module Overview

### What AI Exists in TruckLink AI
TruckLink AI integrates a **Supervised Machine Learning Broker Recommendation Microservice** built with **Python, scikit-learn, pandas, NumPy, Joblib, FastAPI, and Uvicorn**, deployed alongside the **Flutter** mobile application and **Cloud Firestore**.

Its core job is to rank **genuine, eligible logistics brokers** for a shipper's shipment request and return up to the **Top 3** recommended brokers with:
- A probabilistic suitability score (`recommendation_score`, `0.0` to `1.0`, displayed as `% Match` in Flutter)
- Rank (`#1 BEST AI MATCH`, `#2`, `#3`)
- Nearest matching available driver distance in kilometers (using live driver GPS via Haversine distance)
- Active matching driver count
- Machine-explainable reason tags (`reason_codes`, e.g., `DRIVER_CLOSE_PROXIMITY`, `HIGH_COMPLETION_RATE`)

### Where It Lives in the Project
| Component | File Path | Role |
|---|---|---|
| FastAPI Server | `ml/api/main.py` | Exposes `/health`, `/ready`, `/recommend`, and `/admin/*` endpoints |
| Pydantic Contracts | `ml/api/schemas.py` | Validates request payloads and response schemas |
| Firebase Auth Guard | `ml/api/auth.py` | Verifies Firebase ID tokens (`verify_firebase_token`, `verify_admin_token`) |
| Firestore Repository | `ml/api/firestore_repository.py` | Reads live `/Broker`, `/Broker/{id}/DriverNetwork`, and `/Driver` records |
| Core ML Recommender | `ml/inference/recommender.py` | Pre-filters eligible brokers, runs `predict_proba`, attaches reason codes, returns Top 3 |
| Live Feature Builder | `ml/inference/feature_builder.py` | Haversine distance, vehicle normalization, driver availability filtering, candidate row assembly |
| Feature Engineering | `ml/training/feature_engineering.py` | Shared 17-feature matrix builder (`build_feature_matrix`) used in both training and inference |
| Training Script | `ml/training/train_model.py` | Trains `RandomForestClassifier`, evaluates test split, saves `.pkl`, schema, and metadata |
| Model Evaluation Script | `ml/training/evaluate_model.py` | Smoke-tests saved `.pkl` on a 500-row random sample from `ml/data/history.csv` |
| Dataset Generator | `ml/training/generate_historical_dataset.py` | Generates reproducible synthetic historical CSVs (`brokers.csv`, `drivers.csv`, `requests.csv`, `history.csv`) |
| Dataset Auditor | `ml/training/verify_dataset.py` | Audits CSV row counts, nulls, duplicates, canonical categories, and positive label rate |
| Saved ML Model | `ml/models/broker_recommender.pkl` | Serialized `RandomForestClassifier` (475,113 bytes) |
| Feature Schema | `ml/models/feature_schema.json` | Canonical categories + 17 ordered feature definitions |
| Model Metadata | `ml/models/model_metadata.json` | Training timestamp, sample counts, test metrics, target definition |
| Flutter API Client | `TruckLinkAiOrignal/lib/Core/Services/recommendationApiService.dart` | Sends authenticated `POST /recommend` HTTP requests |
| Flutter State Cubit | `TruckLinkAiOrignal/lib/Features/User Module/bloc/brokerRecommendationBloc/brokerRecommendationCubit.dart` | Manages `Loading`, `Loaded`, `Empty`, `Error` UI states |
| Flutter Broker UI | `TruckLinkAiOrignal/lib/Features/User Module/Pages/brokerselectionpage.dart` | Orchestrates eligibility check, AI cards, online brokers, and offline toggle |
| Flutter AI Card | `TruckLinkAiOrignal/lib/Features/User Module/Widgets/aiRecommendationCard.dart` | Renders rank badge, `% Match`, distance, driver count, rating, and reason chips |
| Flutter Data Model | `TruckLinkAiOrignal/lib/Features/User Module/Models/brokerRecommendationModel.dart` | Parses JSON items returned by `/recommend` |
| Admin CRUD Routes | `ml/api/admin_routes.py` | Non-ML Firebase Admin SDK endpoints for managing Broker/Driver/Shipper accounts |
| Cloud Deployment | `render.yaml`, `Dockerfile`, `requirements.txt`, `DEPLOYMENT_RENDER.md` | Render Free Tier & container deployment configuration |

### High-Level Architecture & Why It Is Integrated
When a Shipper creates a shipment request (origin pickup coordinates, required vehicle type, cargo item, etc.), choosing from dozens of brokers manually is error-prone: a broker might be offline, lack the required truck type, or have their nearest driver hundreds of kilometers away. The AI module automates **eligibility verification + multi-factor ranking** so shippers see the most reliable, closest, fleet-ready brokers first without manual guesswork.

---

## 2. Exact ML Model & Algorithm Used

### Saved Model Classification
- **Exact Class:** `sklearn.ensemble._forest.RandomForestClassifier` (`scikit-learn` `1.6.1`, saved via `joblib` `1.4.2`)
- **Saved Artifact:** `ml/models/broker_recommender.pkl` (`475,113` bytes)
- **Model Metadata (`ml/models/model_metadata.json`):**
  - `"model_type": "RandomForestClassifier"`
  - `"library": "scikit-learn"`
  - `"trained_at_utc": "2026-10-30T22:10:30.269959+00:00"`
  - `"feature_count": 17`
  - `"classes_": [0, 1]` (Binary classification: `0` = unsuccessful / unsuitable match, `1` = successful match)

### Exact Hyperparameters (Verified in both `ml/training/train_model.py` and `broker_recommender.pkl.get_params()`)
| Hyperparameter | Configured Value | Why It Is Set |
|---|---|---|
| `n_estimators` | `120` | Ensemble of 120 decision trees reduces variance and stabilizes probability estimates (`predict_proba`) |
| `max_depth` | `7` | Caps tree depth to prevent memorizing noise / overfitting on the 3,608 training rows |
| `min_samples_split` | `6` | Requires at least 6 samples to split an internal node |
| `min_samples_leaf` | `3` | Requires at least 3 samples in every leaf node, smoothing predicted probabilities |
| `class_weight` | `"balanced"` | Reweights classes inversely proportional to frequency to compensate for the 95.22% vs 4.78% class imbalance |
| `criterion` | `"gini"` (default) | Uses Gini impurity to evaluate split quality |
| `max_features` | `"sqrt"` (default) | Samples $\sqrt{17} \approx 4$ candidate features per split for tree decorrelation |
| `bootstrap` | `True` (default) | Trains each tree on a bootstrap sample of the training set |
| `random_state` | `42` | Guarantees deterministic reproducibility |
| `n_jobs` | `-1` | Parallelizes tree building across all available CPU cores |

### System Paradigm: Hybrid Rule-Based Filtering + Supervised ML Scoring
TruckLink AI is **NOT** a deep learning model, **NOT** an LLM, and **NOT** reinforcement learning or clustering. It uses a **two-stage hybrid architecture**:
1. **Stage 1 — Deterministic Domain Pre-Filtering (Rule-Based):** Hard operational constraints filter out blocked/offline brokers, brokers without matching vehicle drivers, offline/on-ride drivers, missing GPS, and drivers $> 150.0\text{ km}$ away (`MAX_ACCEPTABLE_DRIVER_DISTANCE_KM`). If 0 brokers pass Stage 1, Stage 2 is **skipped completely** (`ai_executed = False`).
2. **Stage 2 — Supervised Binary Classification Ranked by Probability:** The `RandomForestClassifier` predicts $P(y = 1 \mid \mathbf{x})$ via `model.predict_proba(X)[:, 1]` for every eligible broker, and brokers are sorted descending by `(recommendation_score, -nearest_driver_distance_km, broker_rating)` to pick the Top 3 (`TOP_K_RECOMMENDATIONS = 3`).

### Why Random Forest Over Deep Learning / Linear Models / Collaborative Filtering?
- **Tabular structured features (17 numeric/one-hot columns):** Tree ensembles consistently excel on small-to-medium tabular datasets (`4,520` rows) without needing GPU acceleration or heavy feature scaling (unlike Neural Networks or SVMs).
- **Non-linear interactions:** Handles thresholds and interactions between driver proximity, distance decay, active driver count, and broker reliability naturally.
- **Cold-start & low-latency CPU deployment:** Inference runs in milliseconds on CPU inside Render's 512 MB Free Tier without PyTorch/TensorFlow overhead.
- **Explainability:** Exposes `feature_importances_` and pairs cleanly with transparent business `reason_codes`.

---

## 3. Dataset Analysis (`ml/data/`)

All four CSV datasets are stored in `ml/data/` and were generated deterministically with `SEED = 42` by `ml/training/generate_historical_dataset.py` (**synthetic simulation modeled after Pakistani logistics hubs and TruckLink AI's Flutter schemas — NOT scraped from live Firestore users**).

### Dataset Inventory & Integrity Check
| File | Size (Bytes) | Rows | Columns | Missing / Null Values | Duplicate Rows | Source |
|---|---:|---:|---:|---:|---:|---|
| `ml/data/brokers.csv` | 5,353 | 50 | 15 | 0 | 0 | Synthetic (`generate_historical_dataset.py`) |
| `ml/data/drivers.csv` | 24,667 | 250 | 12 | 0 | 0 | Synthetic (`generate_historical_dataset.py`) |
| `ml/data/requests.csv` | 109,216 | 1,000 | 12 | 0 | 0 | Synthetic (`generate_historical_dataset.py`) |
| `ml/data/history.csv` | 406,699 | **4,520** | 14 | 0 | 0 | Synthetic candidate pairs (`requests` $\times$ 3–6 sampled brokers) |

### Detailed Breakdown of Each CSV
1. **`brokers.csv` (50 rows, 15 columns):**
   - Columns: `broker_id` (`object`), `broker_name` (`object`), `city` (`object`), `rating` (`float64`, range `3.11`–`5.0`, mean `4.11`), `total_requests` (`int64`), `accepted_requests` (`int64`), `completed_requests` (`int64`), `cancelled_requests` (`int64`), `acceptance_rate` (`float64`, range `50.8`–`94.9`), `completion_rate` (`float64`, range `65.2`–`97.9`), `cancellation_rate` (`float64`), `latitude` (`float64`), `longitude` (`float64`), `is_verified` (`bool`), `status` (`object`).
   - Cities (`LOGISTICS_HUBS` in Pakistan): Lahore (`12`), Rawalpindi (`10`), Karachi (`7`), Faisalabad (`6`), Peshawar (`5`), Multan (`5`), Islamabad (`3`), Gujranwala (`2`).

2. **`drivers.csv` (250 rows, 12 columns):**
   - Columns: `driver_id`, `driver_name`, `broker_id`, `vehicle_type`, `vehicle_number`, `is_available`, `availability_status`, `driver_latitude`, `driver_longitude`, `driver_rating`, `total_trips`, `status`.
   - Availability: `True` = `204` (`81.6%`), `False` = `46` (`18.4%`).
   - Vehicle Distribution: `Truck` (`37`), `PickUp Truck` (`34`), `Loader Rickshaw` (`34`), `Container` (`33`), `Other` (`29`), `Van` (`28`), `Trailer` (`28`), `Shahzore` (`27`).

3. **`requests.csv` (1,000 rows, 12 columns):**
   - Columns: `request_id`, `created_at`, `pickup_city`, `drop_city`, `pickup_latitude`, `pickup_longitude`, `drop_latitude`, `drop_longitude`, `vehicle_type`, `cargo_type`, `weight`, `quantity`.
   - Vehicle Distribution: `Loader Rickshaw` (`135`), `Shahzore` (`133`), `Van` (`131`), `Trailer` (`130`), `Other` (`128`), `PickUp Truck` (`123`), `Truck` (`112`), `Container` (`108`).
   - Cargo Distribution: `Other` (`180`), `Iron` (`179`), `Machinery` (`175`), `Glass` (`163`), `Plastic` (`160`), `Furniture` (`143`).

4. **`history.csv` (4,520 rows, 14 columns — Direct ML Training Input):**
   - Columns: `request_id`, `broker_id`, `required_vehicle_type`, `cargo_type`, `pickup_latitude`, `pickup_longitude`, `nearest_driver_distance_km`, `active_drivers_count`, `broker_rating`, `broker_acceptance_rate`, `broker_completion_rate`, `broker_cancellation_rate`, `total_requests`, `is_successful`.
   - Covers all `1,000` unique requests and `50` unique brokers (3–6 candidate brokers sampled per request).
   - **Target Class Balance (`is_successful`):**
     - Class `0` (Unsuccessful): **`4,304` rows (`95.22%`)**
     - Class `1` (Successful): **`216` rows (`4.78%`)**
   - **Distance & Availability Sparsity in `history.csv`:**
     - `nearest_driver_distance_km`: min `1.89 km`, 25th percentile `285.58 km`, median `999.0 km`, max `1,204.58 km`, mean `713.94 km`, std `392.29 km`.
     - **2,375 rows (52.54%)** have placeholder distance `999.0` (broker had zero drivers with the required vehicle type).
     - **2,604 rows (57.61%)** have `active_drivers_count == 0` (no matching driver, or all matching drivers offline).
     - Why? Because candidates are sampled randomly across 8 Pakistani cities and 8 vehicle types, most random `(request, broker)` pairs are either missing the requested vehicle type or located in a different city!

---

## 4. Input Features & Target Variable

### Exact 17 Model Features (`MODEL_FEATURE_NAMES` in `ml/training/feature_engineering.py` & `ml/models/feature_schema.json`)

#### A. Raw Numeric Features (7 features)
1. `nearest_driver_distance_km`: Haversine distance in km from pickup coordinates to the broker's closest available matching-vehicle driver.
2. `active_drivers_count`: Count of currently online, available drivers belonging to that broker who drive the required vehicle type.
3. `broker_rating`: Broker rating (`1.0`–`5.0`). During live inference, newly registered brokers with `0.0` / `null` rating receive a cold-start neutral baseline of `4.0` (`ml/inference/feature_builder.py:189`).
4. `broker_acceptance_rate`: Percentage (`0.0`–`100.0`). Cold-start fallback in live inference when `0.0`/`null`: `85.0` (`feature_builder.py:193`).
5. `broker_completion_rate`: Percentage (`0.0`–`100.0`). Cold-start fallback in live inference when `0.0`/`null`: `90.0` (`feature_builder.py:196`).
6. `broker_cancellation_rate`: Percentage (`0.0`–`100.0`). Fallback when `null`: `5.0` (`feature_builder.py:199`).
7. `total_requests`: Total historical requests handled by broker. Cold-start fallback when `0`: `10` (`feature_builder.py:213`).

#### B. Engineered Domain Features (2 features, computed in `compute_engineered_features()`)
8. `distance_decay_score`:
   $$\text{distance\_decay\_score} = \exp\left(-\frac{\text{clip}(\text{nearest\_driver\_distance\_km}, 0.0, 999.0)}{25.0}\right)$$
   > **Important Code Audit Finding:** A comment on line 49 of `ml/training/feature_engineering.py` says `exp(-dist / 30.0)`, whereas the actual Python code executed in both training and inference on line 69 uses **`/ 25.0`**.
9. `broker_quality_index`:
   $$\text{broker\_quality\_index} = 0.40 \cdot \frac{\text{clip}(\text{rating}, 1.0, 5.0)}{5.0} + 0.40 \cdot \frac{\text{clip}(\text{completion\_rate}, 0.0, 100.0)}{100.0} + 0.20 \cdot \frac{\text{clip}(\text{acceptance\_rate}, 0.0, 100.0)}{100.0}$$

#### C. One-Hot Encoded Vehicle Features (8 features)
Generated in fixed canonical order from `CANONICAL_VEHICLE_TYPES`:
10. `vehicle_truck` (`"Truck"`)
11. `vehicle_van` (`"Van"`)
12. `vehicle_trailer` (`"Trailer"`)
13. `vehicle_container` (`"Container"`)
14. `vehicle_pickup_truck` (`"PickUp Truck"`)
15. `vehicle_shahzore` (`"Shahzore"`)
16. `vehicle_loader_rickshaw` (`"Loader Rickshaw"`)
17. `vehicle_other` (`"Other"`)

> **Crucial Finding About Unused Fields:** Although `CANONICAL_CARGO_TYPES` (`Furniture`, `Plastic`, `Glass`, `Iron`, `Machinery`, `Other`) is defined in `feature_engineering.py`, and Flutter sends `cargo_type`, `weight`, `quantity`, `drop_lat`, `drop_lng`, and `request_id` to `POST /recommend`, **none of those fields are included in the 17 model features or used in filtering/scoring**. Only `pickup_lat`, `pickup_lng`, and `required_vehicle_type` affect recommendations.

### Actual Learned Feature Importances Inside `broker_recommender.pkl`
Verified directly from `model.feature_importances_` (sum = `1.0000`):
| Rank | Feature Name | Importance | Share |
|---:|---|---:|---:|
| 1 | `nearest_driver_distance_km` | `0.498222` | 49.82% |
| 2 | `distance_decay_score` | `0.319310` | 31.93% |
| 3 | `active_drivers_count` | `0.147064` | 14.71% |
| 4 | `broker_acceptance_rate` | `0.008357` | 0.84% |
| 5 | `broker_rating` | `0.006903` | 0.69% |
| 6 | `broker_cancellation_rate` | `0.004730` | 0.47% |
| 7 | `broker_completion_rate` | `0.004458` | 0.45% |
| 8 | `broker_quality_index` | `0.003230` | 0.32% |
| 9 | `total_requests` | `0.002904` | 0.29% |
| 10–17 | 8 Vehicle One-Hot Columns (`vehicle_*`) combined | `0.004821` | 0.48% |

> **Key Insight for Viva:** Notice that the top 3 spatial/fleet-availability features (`nearest_driver_distance_km`, `distance_decay_score`, `active_drivers_count`) drive **96.46%** of the trained Random Forest's decisions, while all 6 broker reliability features contribute **3.06%**, and vehicle-type indicators contribute **0.48%**. Why? Because in `history.csv`, >95% of rows are `0` primarily due to distance >60 km or 0 active drivers, so distance/count dominate Gini splits!

### Target Label Definition (`is_successful`)
In `ml/models/model_metadata.json`:
> `"1 if broker accepted and completed shipment with eligible active driver nearby; 0 otherwise."`

In `ml/training/generate_historical_dataset.py` (lines 267–279), labels are assigned by:
```python
is_successful = 0
if has_matching_vehicle and active_drivers_count > 0:
    dist_score = max(0.0, 1.0 - (nearest_driver_dist / 75.0))
    perf_score = (
        (rating / 5.0) * 0.35 +
        (completion_rate / 100.0) * 0.35 +
        (acceptance_rate / 100.0) * 0.30
    )
    combined_prob = 0.55 * dist_score + 0.45 * perf_score
    if nearest_driver_dist <= 60.0 and combined_prob >= 0.45:
        is_successful = 1 if random.random() < combined_prob else 0
```

---

## 5. Training Methodology

From `ml/training/train_model.py`:
1. **Data Loading:** Reads all `4,520` rows across `1,000` unique `request_id`s from `ml/data/history.csv`.
2. **Leakage-Free Grouped Split:** Uses `GroupShuffleSplit(n_splits=1, test_size=0.20, random_state=42)` grouped by `groups=df_raw["request_id"]`.
   - **Why Grouped Splitting Matters:** Each shipment request has 3–6 candidate broker rows. Splitting randomly by row could put some candidate rows of the same `request_id` in train and others in test (data leakage). `GroupShuffleSplit` ensures all candidates for any given request stay together in either Train (`800` requests, `3,608` rows, `169` positives / `3,439` negatives) or Test (`200` requests, `912` rows, `47` positives / `865` negatives).
3. **Feature Transformation:** Calls `build_feature_matrix(df_train)` and `build_feature_matrix(df_test)` (filling any missing values with `0.0`, no feature scaling needed for Random Forest).
4. **Model Fitting:** Calls `model.fit(X_train, y_train)` using `RandomForestClassifier` with `class_weight="balanced"`.
5. **No Hyperparameter Grid Search & No K-Fold Cross-Validation:** The codebase uses a single fixed 80/20 grouped holdout split and fixed hyperparameters (`n_estimators=120`, `max_depth=7`, etc.).
6. **Artifact Persistence:** Saves `broker_recommender.pkl`, `feature_schema.json`, and `model_metadata.json` into `ml/models/`.

---

## 6. Actual Performance Metrics (Verified vs. Unmeasured)

### A. Official Metrics Saved by `train_model.py` (`ml/models/model_metadata.json`, Test Split = 912 rows / 200 requests)
Classification threshold used: `y_pred_test = (y_prob_test >= 0.50).astype(int)`.

| Metric | Saved Value | Meaning |
|---|---:|---|
| **ROC-AUC** | **`0.9962`** | Near-perfect separation between positive and negative candidate rows across probability thresholds |
| **Average Precision (PR-AUC)** | **`0.9102`** | Strong precision-recall area under extreme class imbalance (`4.78%` positives) |
| **Precision (Class 1)** | **`0.7966`** | Out of predicted positives (`59`), `47` (`79.66%`) were actually `1` (12 false positives) |
| **Recall (Class 1)** | **`1.0000`** | Out of `47` actual positives in the test set, all `47` (`100%`) were recalled |
| **F1 Score (Class 1)** | **`0.8868`** | Harmonic mean of Precision (`0.7966`) and Recall (`1.0`) |
| **Precision@3** | **`0.3481`** | Average fraction of Top-3 recommendations that are positive, across test requests having $\ge 1$ positive (note: when only 1 of 3 candidates is positive, max possible Precision@3 is `1/3 = 0.3333`) |
| **NDCG@3** | **`1.0000`** | Every true positive broker in eligible test groups was ranked ahead of negatives within Top 3 |

### B. Metrics NOT Measured by `train_model.py` vs. Read-Only Post-Hoc Verification
The following metrics were **NOT MEASURED OR SAVED IN `ml/training/train_model.py` OR `model_metadata.json`**:
- **Training Accuracy** — NOT MEASURED IN THE EXISTING IMPLEMENTATION
- **Validation Accuracy** (no separate validation split exists; only 80/20 Train/Test) — NOT MEASURED IN THE EXISTING IMPLEMENTATION
- **Testing Accuracy** — NOT MEASURED IN THE EXISTING IMPLEMENTATION
- **Confusion Matrix** — NOT MEASURED IN THE EXISTING IMPLEMENTATION
- **Cross-Validation Score / Mean $\pm$ SD** (only a single `n_splits=1` split is used) — NOT MEASURED IN THE EXISTING IMPLEMENTATION
- **Recall@3** — NOT MEASURED IN THE EXISTING IMPLEMENTATION

> **Read-Only Post-Hoc Verification Note:** Without retraining or modifying any file, we loaded the saved `broker_recommender.pkl` and evaluated it in memory on the identical `GroupShuffleSplit(n_splits=1, test_size=0.20, random_state=42)` split of `ml/data/history.csv`. It reproduced the exact saved `Test ROC AUC = 0.9962`, `AP = 0.9102`, `Precision = 0.7966`, `Recall = 1.0`, `F1 = 0.8868`, and additionally revealed:
> - **Test Accuracy (post-hoc read-only check):** `0.9868` (`98.68%`), Test Confusion Matrix `[[TN=853, FP=12], [FN=0, TP=47]]`
> - **Train Accuracy / ROC-AUC / F1 (post-hoc read-only check):** `0.9770` (`97.70%`) / `0.9971` / `0.8029`, Train Confusion Matrix `[[TN=3356, FP=83], [FN=0, TP=169]]`
> - **Test Recall@3 (post-hoc check across 45 test requests with $\ge 1$ positive):** `1.0000`
> *(Note: `ml/training/evaluate_model.py` is a separate quick check on a 500-row sample of `history.csv` that prints sample ROC-AUC and F1 without saving anything to disk.)*

---

## 7. Complete Broker Recommendation Logic (Step-by-Step)

```
User opens BrokerSelectionPage (with required_vehicle_type + pickup_lat/pickup_lng)
   │
   ▼
[Flutter Step 1] GetBrokerCubit.listenToEligibleBrokers() streams /Broker + drivers
   ├── Separates Online Eligible Brokers (broker online AND >=1 online matching-vehicle driver)
   └── Offline / Ineligible Brokers (shown under collapsible "Show Offline Brokers")
   │
   ▼
[Flutter Step 2] If online eligible brokers == 0:
   └── Calls skipDueToNoEligibleBrokers() -> NO HTTP / AI call made! Shows orange notice.
   │
   ▼
[Flutter Step 3] If >= 1 online eligible brokers exist:
   └── RecommendationApiService.getRecommendations() -> POST /recommend (with Firebase Bearer token, 45s timeout)
         │
         ▼
   [FastAPI Step 4] verify_firebase_token() + Pydantic validates RecommendationRequest
         │
         ▼
   [FastAPI Step 5] FirestoreRepository.fetch_active_brokers()
         └── Reads /Broker, drops status in {blocked, suspended, inactive, offline}
             or availability_status == "offline" or is_online/isOnline == False
         │
         ▼
   [FastAPI Step 6] FirestoreRepository.fetch_broker_drivers(broker_id)
         └── Merges /Broker/{id}/DriverNetwork + authoritative root /Driver docs
             (root /Driver overwrites mirror so live GPS & availability are fresh)
         │
         ▼
   [FastAPI Step 7] BrokerRecommender.recommend_brokers_with_meta() — Hard Pre-Filtering
         For each broker:
           ├── 7a. is_broker_eligible_status(broker) must be True
           ├── 7b. For each driver of broker:
           │       - normalize_vehicle_string(driver.vehicle_type) == normalized required_vehicle_type
           │       - is_driver_active_and_available(driver) is True
           │         (status not blocked/suspended/inactive/offline/pending;
           │          availability_status not offline/on_ride/on-ride/on_trip/on-trip/busy/unavailable;
           │          vehicle_available != False and is_available != False;
           │          at least one of availability_status == "online" or vehicle_available/is_available == True)
           │       - Has non-null, non-(0.0, 0.0) valid GPS coordinates
           │       - Computes Haversine distance (km) from pickup_lat/lng to driver GPS
           ├── 7c. Must have active_count >= 1 AND nearest_dist <= 150.0 km
           └── 7d. NEVER uses broker office coordinates as fallback!
         │
         ├── If 0 candidates remain -> SKIP ML MODEL (`ai_executed = False`), return `[]`
         │
         ▼
   [FastAPI Step 8] ML Scoring & Post-Processing
         ├── build_candidate_row() applies safe defaults for cold-start brokers (rating 4.0, acc 85%, comp 90%, reqs 10)
         ├── build_feature_matrix() constructs exact 17-column DataFrame
         ├── scores = model.predict_proba(X)[:, 1]
         ├── generate_reason_codes() attaches human-readable tags:
         │     - dist <= 20 km -> DRIVER_CLOSE_PROXIMITY (else <= 50 km -> NEARBY_ACTIVE_DRIVER)
         │     - comp >= 90% -> HIGH_COMPLETION_RATE
         │     - rating >= 4.5 -> TOP_RATED_BROKER
         │     - active_drivers >= 2 -> MULTIPLE_VEHICLES_AVAILABLE
         │     - acc >= 85% -> HIGH_ACCEPTANCE_RATE
         │     - fallback -> VERIFIED_VEHICLE_COMPATIBILITY
         ├── Sort descending by: (recommendation_score, -nearest_driver_distance_km, broker_rating)
         └── Slice [:3] (TOP_K_RECOMMENDATIONS=3, never padded with fake brokers)
   │
   ▼
[Flutter Step 9] BrokerSelectionPage displays:
   1. "Top AI Broker Matches" (up to 3 AiRecommendationCards)
   2. "Eligible Brokers" (remaining online brokers, deduplicated from AI picks)
   3. Collapsible "Show Offline Brokers" (manual fallback list)
   (If API fails/times out: shows "Retry AI" banner while remaining online brokers stay selectable!)
```

---

## 8. Complete System Architecture

```
+-------------------------------------------------------------------------+
|                   CLIENT LAYER (Flutter Mobile App)                     |
|  BrokerSelectionPage -> GetBrokerCubit (Firestore streams)              |
|                      -> BrokerRecommendationCubit                       |
|                      -> RecommendationApiService (HTTPS POST + IDToken) |
+-----------------------------------+-------------------------------------+
                                    | HTTPS (Bearer Firebase ID Token)
                                    v
+-------------------------------------------------------------------------+
|               API & SECURITY LAYER (FastAPI + Uvicorn)                  |
|  ml/api/main.py  -- GET /health, GET /ready, POST /recommend            |
|  ml/api/auth.py  -- verify_firebase_token(), verify_admin_token()       |
|  ml/api/schemas.py -- Pydantic v2 Validation & Canonical Vehicle Check  |
|  ml/api/admin_routes.py -- /admin/* Account CRUD (Non-ML Admin API)     |
+------------------+----------------------------------+-------------------+
                   |                                  |
                   v                                  v
+----------------------------------+  +-----------------------------------+
|      INFERENCE ENGINE            |  |   LIVE DATA REPOSITORY            |
|  ml/inference/recommender.py     |  | ml/api/firestore_repository.py    |
|  ml/inference/feature_builder.py |  | Reads /Broker, /Driver, and       |
|  ml/training/feature_engineering |  | /Broker/{id}/DriverNetwork        |
|  Loads: broker_recommender.pkl   |  +-----------------+-----------------+
+----------------------------------+                    |
                                                        v
                                      +-----------------------------------+
                                      |   GOOGLE CLOUD FIRESTORE + AUTH   |
                                      | Live brokers, driver GPS, stats   |
                                      +-----------------------------------+
```

---

## 9. API & Flutter Integration Details

- **Production Base URL (`recommendationApiService.dart:17-18` & `adminApiService.ts:3`):** `https://trucklink-ai-recommendations.onrender.com`
- **Local Development URL (`recommendationApiService.dart:60-67`):** `http://10.0.2.2:8000` (Android emulator) or `http://127.0.0.1:8000` (Desktop/Web) when `useProduction = false` and not a release build (`dart.vm.product`), overridable via `--dart-define=REC_API_URL=...`.
- **Auth Header (`recommendationApiService.dart:82-91`):** Sends `Authorization: Bearer <Firebase ID Token>`.
  - Server check (`ml/api/auth.py:31-62`): In `ENVIRONMENT=production` (set in `render.yaml`), missing/invalid Firebase ID tokens return **HTTP 401 Unauthorized**. In `development`, missing auth or `test_*` tokens bypass Firebase token checks for local testing.
- **FastAPI Endpoints (`ml/api/main.py` & `ml/api/admin_routes.py`):**
  - `GET /health` -> Returns `{status, model_loaded, model_version, firestore_connected, canonical_vehicle_types}`
  - `GET /ready` -> Returns `200 OK` if ML model is loaded (else `503 Service Unavailable`)
  - `POST /recommend` -> Main AI recommendation endpoint
  - `/admin/*` (10 routes in `admin_routes.py`) -> Admin panel endpoints sharing the same FastAPI server (require `admin: true` custom claim + `Admins/{uid}` doc)
- **Timeout & Cold-Start Resilience:** Flutter uses a **45-second timeout** (`Duration(seconds: 45)`) specifically for Render Free Tier wake-up delays (~30–45s after 15 min inactivity). On timeout or network failure, `BrokerRecommendationCubit` emits `BrokerRecommendationErrorState(canRetry: true)` showing a **"Retry AI"** button without blocking the shipper from selecting from the live Firestore **Eligible Brokers** list below.
- **Cold-Start Feature Protection (`ml/inference/feature_builder.py:187-214`):** Note a subtle nuance — while `feature_builder.py` substitutes neutral defaults (`4.0` rating, `85.0%` acceptance, `90.0%` completion, `10` total requests) into the ML feature vector `X` for newly registered brokers with `0.0` values, the API response fields (`recommender.py:199-219`) return the **actual raw Firestore statistics** (`0.0` rating, `0` completed requests) so the UI never displays fake stats!

---

## 10. Deployment & Hosting Architecture

Verified from `render.yaml`, `Dockerfile`, `requirements.txt`, and `DEPLOYMENT_RENDER.md`:
- **Target Cloud Host:** Render Web Service (`name: trucklink-ai-recommendations`, `plan: free`, `region: oregon`, `runtime: python`, `PYTHON_VERSION: 3.11.9`).
- **Build Command:** `pip install --upgrade pip && pip install -r requirements.txt`
- **Start Command:** `python -m uvicorn ml.api.main:app --host 0.0.0.0 --port $PORT`
- **Health Check Path:** `/health` (`autoDeploy: true`)
- **Required Environment Variables (`render.yaml`):**
  - `PYTHONPATH=.`
  - `ENVIRONMENT=production`
  - `MAX_ACCEPTABLE_DRIVER_DISTANCE_KM=150.0`
  - `TOP_K_RECOMMENDATIONS=3`
  - `FIREBASE_CREDENTIALS_JSON` (`sync: false`, pasted securely in Render dashboard; `firestore_repository.py` also supports `FIREBASE_CREDENTIALS_BASE64`, `GOOGLE_APPLICATION_CREDENTIALS`, or ADC).
- **Container Option:** `Dockerfile` uses `python:3.11-slim`, non-root user `appuser` (UID `1001`), copies `ml/` and `requirements.txt`, exposes port `8000`, and runs Uvicorn.
- **Model Packaging:** `broker_recommender.pkl` (~475 KB) is committed inside `ml/models/` and loaded into memory once on FastAPI startup via `lifespan` / `init_services()`.

> **Runtime Verification Status:** Deployment configs and Flutter endpoint URL are verified in code, while whether `https://trucklink-ai-recommendations.onrender.com` is currently active/reachable online and has `FIREBASE_CREDENTIALS_JSON` configured on Render is **NOT VERIFIED AT RUNTIME** in this read-only local investigation.

---

## 11. Firebase Integration

- **Read-Only Recommendation Access:** `FirestoreRepository` **never writes CSV or synthetic data to Firestore** and only reads production documents for recommendations.
- **Collections Read (`ml/api/firestore_repository.py`):**
  1. `/Broker` — Streams all broker docs, filters out inactive/offline/blocked brokers.
  2. `/Broker/{broker_id}/DriverNetwork` — Baseline fleet mirror per broker.
  3. `/Driver` — Queried by `broker_id == id` OR `brokerId == id`.
- **Conflict Resolution / Source of Truth:** Root `/Driver` fields merge over `DriverNetwork` mirror fields (`merged = {**drivers_by_id[doc.id], **d}`) so real-time GPS (`driver_latitude`/`driver_longitude` or camelCase/generic equivalents), `availability_status`, `is_available`/`vehicle_available`, and `status` are always fresh. Also filters out stale mirror entries whose root `/Driver` doc points to a different broker (`firestore_repository.py:167-175`).
- **How Live Stats Stay Accurate:** The Flutter app maintains broker counters and rates (`total_requests`, `accepted_requests`, `cancelled_requests`, `completed_requests`, `acceptance_rate`, `completion_rate`, `cancellation_rate`) in Firestore via idempotent guards in `TruckLinkAiOrignal/lib/Core/Services/brokerStatsService.dart`.

---

## 12. Real-Time & Edge-Case Handling

| Scenario / Edge Case | Exact System Behavior |
|---|---|
| **Zero matching online brokers / drivers** | Flutter skips `/recommend` (`skipDueToNoEligibleBrokers`). Even if called directly, backend skips `model.predict_proba` (`ai_executed = False`) and returns `[]` with an informative message. |
| **Fewer than 3 eligible brokers (e.g., 1 or 2)** | Returns only the 1 or 2 genuine brokers (`len(recommendations) <= 3`). Never pads with dummy or ineligible brokers. |
| **Driver missing GPS or at `(0.0, 0.0)`** | Rejected in `find_nearest_driver_distance()` (`abs(d_lat) < 0.001 and abs(d_lng) < 0.001`). Broker office address is **never** substituted. |
| **Driver `on_ride`, `on_trip`, `busy`, `offline`, `blocked`** | Rejected in `is_driver_active_and_available()`. |
| **Nearest eligible driver $> 150.0\text{ km}$ away** | Rejected (`nearest_dist > self.max_driver_distance_km`). |
| **Unsupported vehicle type (e.g. `"Spaceship"`)** | Pydantic validator raises HTTP `422 Unprocessable Entity` listing the 8 canonical types. |
| **Invalid coordinates ($\text{lat} \notin [-90,90]$, $\text{lng} \notin [-180,180]$)** | Pydantic returns HTTP `422`; `haversine_km()` also raises `ValueError`. |
| **Vehicle string formatting variance** | `normalize_vehicle_string()` handles lowercase, spaces, hyphens, underscores (e.g. `"pickup-truck"` $\rightarrow$ `"PickUp Truck"`, `"loader_rickshaw"` $\rightarrow$ `"Loader Rickshaw"`). |
| **Firestore not connected / local mock dev mode** | `fetch_active_brokers()` returns `[]`, API degrades safely with `ai_executed = False` and HTTP `200 OK` (`firestore_connected = False` on `/health`). |
| **Render Free Tier cold-start timeout / API down** | Flutter waits 45s, then shows *"AI engine is waking up..."* / *"AI recommendation service is unavailable"* + **"Retry AI"** button, while keeping the live Firestore **Eligible Brokers** list functional below. |

---

## 13. Model Quality & Critical Engineering Assessment

- **Is It Genuine ML?** Yes — a real 120-tree `RandomForestClassifier` trained offline (`train_model.py`), persisted (`broker_recommender.pkl`), and executed live (`predict_proba`) on real-time Firestore features.
- **Why Metrics Look So High (`ROC-AUC = 0.9962`, `NDCG@3 = 1.0`):** Because the training target (`is_successful`) in `history.csv` was generated from a clean synthetic rule (`generate_historical_dataset.py`), and over 95% of negative rows are far away or lack drivers (`nearest_driver_distance_km == 999.0` or `> 60 km`). Real-world human behavior and traffic noise will be messier than synthetic ground truth!
- **Why the Hybrid Pre-Filter Is Essential:** Without Stage 1 hard filtering, the model sees `nearest_driver_distance_km`, which heavily favors close drivers — Stage 1 guarantees 100% business-rule compliance (correct vehicle, active non-blocked driver, valid GPS within 150 km) before the ML model ranks quality vs proximity.
- **Discrepancy Spotted:**
  - `ml/training/feature_engineering.py` line 49 comment says `exp(-dist / 30.0)`, actual code line 69 uses `np.exp(-dist / 25.0)`.
  - Flutter sends `cargo_type`, `weight`, `quantity`, `drop_lat`, `drop_lng`, and `request_id` in the payload, which Pydantic validates, **but the recommender and ML model currently ignore them**.
  - Local `pytest` suite (`ml/tests/`: 19 unit & API integration tests) was verified read-only in this session (`19 passed in 8.42s`, running on Python `3.13.5` / `scikit-learn 1.6.1`). Note `render.yaml` deploys on `PYTHON_VERSION: 3.11.9` with `scikit-learn>=1.5.0,<1.7.0`.

---

## 14. Current Limitations

1. **Trained on Synthetic Data (`history.csv`):** Trained on `4,520` simulated records across 8 Pakistani cities rather than actual completed TruckLink AI production transactions.
2. **Severe Class Imbalance in Training Data:** `95.22%` negatives vs `4.78%` positives (`216` positives), causing 3 spatial/count features to hold `96.46%` of Gini importance and broker performance features (`rating`, `completion_rate`, `acceptance_rate`) to hold only `~3.06%`.
3. **Training/Inference Distribution Shift:** Training included `52.54%` rows with `distance == 999.0` and `57.61%` with `0` active drivers, whereas live inference pre-filters those out and only passes eligible drivers $\le 150\text{ km}$ (`active_drivers_count >= 1`).
4. **Unused Request Context:** `cargo_type`, `weight`, `quantity`, `drop_lat`, `drop_lng` (trip length), and time-of-day are accepted by the API schema but not used by the 17 model features.
5. **Straight-Line Haversine vs. Road Distance:** Computes great-circle air distance (`6371.0 km` Earth radius) rather than road-network driving distance/ETA.
6. **Static Model Artifact (No Online Retraining Loop):** `broker_recommender.pkl` was trained on `2026-10-30`; completed live orders in Firestore do not automatically retrain the model yet.
7. **Sequential Firestore Driver Reads (`N+1` queries):** `ml/api/main.py:173-177` calls `repository.fetch_broker_drivers(b_id)` in a loop for each active broker.
8. **Probability Calibration & `Precision@3` Ceiling:** `class_weight="balanced"` pushes predicted probabilities higher (notice `recall=1.0`, `precision=0.7966`, 12 false positives out of 865 negatives on test split), and `Precision@3 = 0.3481` looks numerically small only because test requests typically have 1–2 positive brokers among 3–6 candidates.

---

## 15. Future Improvements

1. **Retrain on Real Completed Firestore Orders:** Export real anonymized request-broker-outcome logs from Firestore to replace synthetic `history.csv` (and calibrate probabilities on eligible-only pairs where `active_drivers_count >= 1`).
2. **Add Cargo, Weight, Route Distance & Price Features:** Incorporate `drop_lat`/`drop_lng` trip length, cargo type (`Glass`, `Machinery`, etc.), truck load capacity vs `weight`, and broker quoted pricing competitiveness.
3. **Schedule Automated MLOps Retraining:** Periodically retrain, compare against baseline metrics (`NDCG@3`, `PR-AUC`), and redeploy versioned artifacts automatically.
4. **Batch / Cache Firestore Reads:** Use batched `where("broker_id", "in", ...)` or TTL caching in FastAPI to eliminate `N+1` broker-driver queries and lower `/recommend` latency.
5. **Road-Distance API / OSRM Integration:** Upgrade final Top-3 ETA calculations using open-source OSRM routing instead of straight-line Haversine alone.
6. **Feedback Loop Tracking:** Log which ranked broker (`#1`, `#2`, `#3`) the shipper clicked/selected to train Learning-to-Rank (e.g., LightGBM LambdaRank) or contextual bandits later.

---

## 16. 35 Viva Questions & Grounded Answers

### Core Architecture & ML Model
1. **Q: Which exact machine learning algorithm does TruckLink AI use?**
   **A:** A `RandomForestClassifier` from `scikit-learn` (`broker_recommender.pkl`), configured with `120` trees, `max_depth=7`, `min_samples_split=6`, `min_samples_leaf=3`, and `class_weight="balanced"`.
2. **Q: Why did you choose Random Forest instead of a Neural Network / Deep Learning?**
   **A:** Our input is structured tabular data (`17` numeric and one-hot columns) with `4,520` rows. Random Forests handle non-linear thresholds without feature scaling, resist overfitting on small-to-medium datasets, train deterministically in seconds, run fast on CPU-only free-tier hosting, and provide interpretable `feature_importances_`.
3. **Q: Why didn't you use Collaborative Filtering (matrix factorization)?**
   **A:** Collaborative filtering fails for new shippers (cold start) and ignores real-time logistics physics—such as whether a broker actually has an online `Trailer` driver within 150 km right now. Our feature-based supervised model evaluates live operational state directly.
4. **Q: Is your system pure ML or hybrid? Explain.**
   **A:** Hybrid (Rule-Based Eligibility Pre-Filter + Supervised ML Ranking). Stage 1 strictly enforces business rules (online broker, matching vehicle driver, active/available driver, valid GPS, $\le 150\text{ km}$); Stage 2 runs `RandomForestClassifier.predict_proba` only on eligible candidates.
5. **Q: What happens if `0` brokers pass the eligibility check?**
   **A:** The ML model is **not executed at all** (`ai_executed = False`). Flutter even pre-checks eligibility via `GetBrokerCubit` and skips the API call via `skipDueToNoEligibleBrokers()`. Both layers guarantee we never fabricate recommendations.
6. **Q: Why does `RandomForestClassifier` perform binary classification (`0`/`1`) when you need a ranking?**
   **A:** We formulate Pointwise Learning-to-Rank: `model.predict_proba(X)[:, 1]` outputs a continuous probability `[0.0, 1.0]` representing predicted match suitability/success likelihood, which we sort descending to produce Rank #1, #2, and #3.

### Dataset, Features & Preprocessing
7. **Q: Where did your training data come from, and how large is it?**
   **A:** Reproducible synthetic historical logistics data generated by `ml/training/generate_historical_dataset.py` (`SEED = 42`) across 8 Pakistani hubs (`Karachi`, `Lahore`, `Islamabad`, `Rawalpindi`, `Faisalabad`, `Multan`, `Peshawar`, `Gujranwala`): `50` brokers, `250` drivers, `1,000` requests, and `4,520` `(request, broker)` candidate evaluation rows in `history.csv` (`0` nulls, `0` duplicates).
8. **Q: Why are 95.22% of rows in `history.csv` labeled `0`?**
   **A:** Candidate brokers (3–6 per request) are sampled randomly across 8 cities and 8 vehicle types. In `2,375` rows (`52.54%`) the broker lacks that vehicle type (`distance=999.0`), and in `2,604` rows (`57.61%`) there are `0` active matching drivers; plus positives require `nearest_driver_dist <= 60.0` km.
9. **Q: How did you handle that severe 95:5 class imbalance?**
   **A:** By passing `class_weight="balanced"` to `RandomForestClassifier`, which scales the loss weight of the minority class (`1`) inversely proportional to its frequency so the trees don't trivially predict all `0`s.
10. **Q: How many input features does the model take? List their groups.**
    **A:** `17` features total: `7` raw numeric (`nearest_driver_distance_km`, `active_drivers_count`, `broker_rating`, `broker_acceptance_rate`, `broker_completion_rate`, `broker_cancellation_rate`, `total_requests`), `2` engineered (`distance_decay_score`, `broker_quality_index`), and `8` one-hot encoded `vehicle_*` columns.
11. **Q: Explain the two engineered features mathematically.**
    **A:** `distance_decay_score = exp(-clip(dist, 0, 999) / 25.0)`, which gives close drivers exponentially higher values toward `1.0` and decays toward `0` beyond ~100 km; and `broker_quality_index = 0.40*(rating/5) + 0.40*(completion_rate/100) + 0.20*(acceptance_rate/100)`, combining rating, completion, and acceptance into `[0, 1]`.
12. **Q: Which features actually mattered most to your trained model?**
    **A:** From `broker_recommender.pkl`, the top 3 features are `nearest_driver_distance_km` (`0.4982`), `distance_decay_score` (`0.3193`), and `active_drivers_count` (`0.1471`), accounting for `96.46%` of total feature importance.
13. **Q: Does Random Forest require StandardScaler / MinMaxScaler?**
    **A:** No. Decision tree splits are invariant to monotonic scaling of individual features, so raw numeric ranges (`km` vs `%` vs `1–5` rating) work directly, while `broker_quality_index` still explicitly normalizes sub-terms to `[0, 1]`.
14. **Q: Notice a bug/discrepancy in `feature_engineering.py`? (Bonus examiner question!)**
    **A:** Yes: line 49's comment states `exp(-dist / 30.0)`, while actual execution on line 69 divides by `25.0`. Because both training and inference import the same `build_feature_matrix()`, training and serving remain 100% consistent without training-serving skew.
15. **Q: Why does Flutter send `cargo_type` and `weight` if the 17 features don't include them?**
    **A:** The FastAPI request schema (`RecommendationRequest`) was designed to accept rich shipment context (`cargo_type`, `weight`, `quantity`, `drop_lat`, `drop_lng`) for validation and future model upgrades, while the `v1.0.0` model intentionally relies on the 17 verified fleet/performance features.
16. **Q: What happens when a newly registered genuine broker has `0` reviews or `0.0` completion rate?**
    **A:** In `build_candidate_row()` (`feature_builder.py`), `0.0`/`null` metrics get safe neutral scoring baselines (`rating=4.0`, `acceptance_rate=85.0`, `completion_rate=90.0`, `total_requests=10`) so new brokers aren't unfairly penalized to `0%`, while the API response still returns their real `0` stats to the UI.

### Training, Splitting & Evaluation Metrics
17. **Q: Why did you use `GroupShuffleSplit` instead of standard `train_test_split`?**
    **A:** Because `history.csv` has 3–6 rows sharing the same `request_id`. Standard random splitting would leak the same shipment request across train and test sets. Grouping by `request_id` (`800` train / `200` test requests; `3,608` / `912` rows) prevents cross-request leakage.
18. **Q: What evaluation metrics were measured, and what were the scores?**
    **A:** On the 912-row test split in `model_metadata.json`: `ROC-AUC = 0.9962`, `Average Precision = 0.9102`, `Precision = 0.7966`, `Recall = 1.0`, `F1 = 0.8868`, `Precision@3 = 0.3481`, and `NDCG@3 = 1.0`.
19. **Q: Why is `NDCG@3 = 1.0` while `Precision@3 = 0.3481`?**
    **A:** Most test requests with positives only have `1` positive candidate out of the 3–6 sampled brokers (`45` eligible requests, `47` positive rows total). Putting that single positive at Rank #1 gives `Precision@3 = 1/3 = 0.3333` (average `0.3481`), whereas `NDCG@3` rewards placing all relevant items at the top of the ranking — hence `1.0`.
20. **Q: Did your training script record Accuracy, Confusion Matrix, or K-Fold CV?**
    **A:** No, `train_model.py` did not compute or save Accuracy, Confusion Matrix, Recall@3, or Cross-Validation scores (`GroupShuffleSplit` uses `n_splits=1`). However, inspecting the saved `.pkl` read-only on the same split shows Test Accuracy `0.9868` (`[[853, 12], [0, 47]]`) and Train Accuracy `0.9770`.
21. **Q: How do you know the model isn't just memorizing noise (overfitting)?**
    **A:** First, `max_depth=7`, `min_samples_split=6`, and `min_samples_leaf=3` constrain tree complexity. Second, test performance (`ROC-AUC 0.9962`, `F1 0.8868`) closely tracks train performance (`ROC-AUC 0.9971`, `F1 0.8029`). Third, the high score comes from cleanly separable synthetic rules in `history.csv` rather than overfitting.

### Geospatial, Firestore & Real-Time Engineering
22. **Q: How is distance calculated, and what coordinates do you use?**
    **A:** Using the **Haversine great-circle formula** (`R = 6371.0 km`) between the shipper's pickup coordinates and each **online, matching-vehicle driver's live GPS coordinates**. We explicitly reject `(0.0, 0.0)` placeholders and **never** use broker office addresses as a fallback.
23. **Q: How does the backend ensure driver GPS and online status are up to date?**
    **A:** `FirestoreRepository.fetch_broker_drivers()` reads `/Broker/{id}/DriverNetwork` first and then merges authoritative documents from root `/Driver` over them (`{**mirror, **root}`), while dropping stale mirror records whose root doc no longer points to that broker.
24. **Q: How do you handle naming variations like `"pickup-truck"` vs `"PickUp Truck"`?**
    **A:** `normalize_vehicle_string()` strips whitespace, hyphens, underscores, and case before matching exact and prefix/suffix compound strings against the 8 `CANONICAL_VEHICLE_TYPES` (`feature_builder.py:44-83`).
25. **Q: What happens if a broker has multiple matching drivers?**
    **A:** `find_nearest_driver_distance()` computes distance to every eligible online matching driver, picks `min(dist)` for `nearest_driver_distance_km`, and passes `active_drivers_count` as the count of all eligible online matching drivers.
26. **Q: What if two brokers get the exact same AI `recommendation_score`?**
    **A:** `recommender.py:222-229` breaks ties deterministically by shorter `-nearest_driver_distance_km` first, then higher `broker_rating`.
27. **Q: How are reason tags (`Nearest Driver`, `High Completion`, etc.) generated?**
    **A:** Deterministic threshold rules in `generate_reason_codes()` (`recommender.py:79-108`) emit machine codes (`DRIVER_CLOSE_PROXIMITY` if $\le 20\text{ km}$, `HIGH_COMPLETION_RATE` if $\ge 90\%$, `TOP_RATED_BROKER` if $\ge 4.5$, `MULTIPLE_VEHICLES_AVAILABLE` if $\ge 2$, `HIGH_ACCEPTANCE_RATE` if $\ge 85\%$), which `AiRecommendationCard` maps to UI chips.

### API, Security, Flutter & Deployment
28. **Q: How is the `/recommend` endpoint secured against unauthorized callers?**
    **A:** Flutter retrieves `FirebaseAuth.instance.currentUser?.getIdToken()` and sends `Authorization: Bearer <token>`. In production (`ENVIRONMENT=production`), `verify_firebase_token()` validates the signature via Firebase Admin SDK and returns `401 Unauthorized` if missing or invalid.
29. **Q: Why didn't you run Python ML directly on the user's phone via TensorFlow Lite?**
    **A:** To keep recommendation logic centralized, fetch all brokers and drivers securely server-side via Admin SDK (avoiding exposing every driver's GPS across client queries unnecessarily), update the model independently without re-publishing APKs, and keep Flutter's app size lightweight.
30. **Q: How is the AI service hosted and deployed for free?**
    **A:** Configured via `render.yaml` (`Dockerfile` also provided) as a FastAPI + Uvicorn Python 3.11.9 web service on **Render Free Tier** (`https://trucklink-ai-recommendations.onrender.com`), using `FIREBASE_CREDENTIALS_JSON` environment variable for Firestore Admin access.
31. **Q: How does Flutter handle Render Free Tier cold starts (sleep after 15 min idle)?**
    **A:** `RecommendationApiService` uses a **45-second HTTP timeout**. If it times out waking up, `BrokerRecommendationCubit` catches `TimeoutException`, shows a non-blocking **Retry AI** banner, and keeps the real-time Firestore **Eligible Brokers** list available right underneath so the user is never stuck.
32. **Q: How do you test the ML and API pipeline without touching production Firestore?**
    **A:** `ml/tests/` contains **19 automated `pytest` tests** (all verified passing in `8.42s`) covering Haversine math, vehicle normalization, hard filtering scenarios (Scenario A skip vs Scenario D Top-3 of 5), FastAPI `/health`/`/ready`/`/recommend` validation, and admin route behavior with mocked/offline dependencies.

---

## 17. Ready-to-Speak FYP Presentation Script (2–3 Minutes)

> *"Respected panel, in **TruckLink AI**, the shipper often faces a critical decision when booking cargo transport: out of dozens of registered logistics brokers, which broker can actually fulfill this specific vehicle request reliably and fast?*
>
> *To solve this, we designed and integrated a **hybrid AI Broker Recommendation Microservice** built with **Python, scikit-learn, FastAPI, and Cloud Firestore**, deployed as an independent backend service alongside our Flutter app.*
>
> *Instead of relying purely on black-box ML or hardcoded sorting, our engine runs a **two-stage pipeline**:*
> *First, when a shipper selects a vehicle type and pickup location, **Stage 1 applies strict operational pre-filtering** against live Firestore `/Broker` and `/Driver` records. It verifies that the broker is online and not blocked, that they have at least one active, available driver matching the exact canonical vehicle type—such as Shahzore, Trailer, or PickUp Truck—with valid live GPS coordinates within `150 km`. Using the Haversine formula against real driver GPS—never broker office coordinates—if zero brokers are eligible, we completely skip AI inference (`ai_executed = false`) and never fabricate results.*
>
> *Second, for eligible candidates, **Stage 2 executes our trained supervised Random Forest Classifier** (`120` decision trees, `max_depth=7`, `class_weight="balanced"`). We construct `17` features in real time—including nearest driver distance, exponential distance decay, active driver count, broker rating, acceptance/completion/cancellation rates, a weighted broker quality index, and one-hot vehicle encoding. The model was trained on `4,520` historical shipment-broker evaluation records across 8 Pakistani logistics hubs using grouped splitting (`GroupShuffleSplit` by `request_id`) to prevent data leakage, achieving `0.9962` ROC-AUC, `0.8868` F1, and `1.0` NDCG@3 on the held-out 912-row test split.*
>
> *Finally, the API ranks the top 3 matches by predicted probability—breaking ties by closer driver distance and higher rating—attaches transparent explainability chips like 'Nearest Driver' or 'High Completion', and returns them to our Flutter `BrokerSelectionPage`. Even if the free-tier cloud server is waking from cold start, our 45-second timeout and retry banner degrade gracefully so the user can always proceed with live eligible brokers. Thank you—I am happy to answer any technical questions."*

---

## 18. Verified Facts vs. Unverified Information

### Verified Directly from Source Files, Artifacts & Read-Only Commands
- Exact ML model class (`RandomForestClassifier`), hyperparameters (`n_estimators=120`, `max_depth=7`, `min_samples_split=6`, `min_samples_leaf=3`, `class_weight="balanced"`, `random_state=42`), `n_features_in_=17`, and all 17 exact feature importances from `ml/models/broker_recommender.pkl`.
- Exact runtime library versions in workspace (`fastapi 0.119.1`, `uvicorn 0.34.3`, `pydantic 2.13.4`, `scikit-learn 1.6.1`, `pandas 2.2.3`, `numpy 2.2.6`, `joblib 1.4.2`, `firebase_admin 7.5.0`, `pytest 8.4.2`).
- Exact dataset row counts, columns, data types, zero nulls/duplicates, class counts (`4,304` zeros / `216` ones), and synthetic generation logic (`SEED=42`) in `ml/data/*.csv` and `ml/training/generate_historical_dataset.py`.
- Exact metrics recorded in `ml/models/model_metadata.json` (`roc_auc: 0.9962`, `average_precision: 0.9102`, `precision: 0.7966`, `recall: 1.0`, `f1: 0.8868`, `precision@3: 0.3481`, `ndcg@3: 1.0`, `train_samples: 3608`, `test_samples: 912`).
- Exact feature formulas in `ml/training/feature_engineering.py` (including the `30.0` comment vs `25.0` code discrepancy).
- Complete end-to-end Flutter $\leftrightarrow$ FastAPI $\leftrightarrow$ Firestore logic (`recommendationApiService.dart`, `brokerRecommendationCubit.dart`, `brokerselectionpage.dart`, `getBrokerCubit.dart`, `main.py`, `recommender.py`, `feature_builder.py`, `firestore_repository.py`, `auth.py`, `schemas.py`).
- All `19` tests in `ml/tests/` pass under read-only `pytest -p no:cacheprovider -v` (`8.42s`).
- Render and container configs (`render.yaml`, `Dockerfile`, `DEPLOYMENT_RENDER.md`, `requirements.txt`).

### NOT Measured in Existing Training Implementation (Marked Explicitly)
- `train_model.py` / `model_metadata.json` did **NOT** record: **Training Accuracy**, **Validation Accuracy**, **Testing Accuracy**, **Confusion Matrix**, **K-Fold Cross-Validation Mean $\pm$ SD**, or **Recall@3** (post-hoc read-only values on the saved `.pkl` are separately labeled in Section 6B).

### Unverified at Runtime in This Read-Only Session
- Whether `https://trucklink-ai-recommendations.onrender.com` is currently deployed, awake, or connected to live Firebase credentials (`FIREBASE_CREDENTIALS_JSON` in Render dashboard).
- Actual live document contents, broker counts, and driver counts currently stored inside the remote production Cloud Firestore database (not queried or modified in this investigation).
