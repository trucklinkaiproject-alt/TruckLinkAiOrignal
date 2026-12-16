# TruckLink AI — Machine Learning Model Test & Verification Report

**Execution Timestamp (UTC):** `2026-12-16T17:02:19.971839+00:00`  
**Active Registered Model:** `TruckLink AI Broker Recommender v2` (`HistGradientBoostingClassifier`, Version `2.0.0`, Registry Slot `v001`)  
**Artifact File:** `ml/models/broker_recommender.pkl` (`282923` bytes, `44` engineered features)

## 1. Runtime & Behavioral ML QA Results

- **QA Suite (`ml/tests/test_qa_ai_fastapi.py`):** Verified model artifact loading (`ModelArtifactStore`), feature count (`44`), hard pre-ML eligibility gates (offline broker exclusion, vehicle-type exact match, on-ride driver exclusion, valid GPS & heartbeat checks), single Top-1 broker output, and RBAC-protected `/admin/ml/status`.
- **Full ML Regression Suite (`ml/tests/`):** **104 passed, 0 failed, 0 skipped**

## 2. Dataset Provenance & Leakage Prevention

- **Dataset Source:** `synthetic_simulation` (`is_synthetic_training_data: True`)
- **Total Synthetic Scope:** `12500` unique shipment requests (`81126` candidate broker rows)
- **Split Strategy:** `GroupShuffleSplit grouped by request_id (zero cross-request leakage)`
  - Train Split: `8125` requests / `52641` rows
  - Validation Split: `1875` requests / `12179` rows
  - Held-Out Test Split: `2500` requests / `16306` rows
- **Real-World Held-Out Evaluation:** **`N/A`** (Genuine mature outcome threshold for real retraining/evaluation not yet reached; live synthetic metrics are strictly segregated and never labeled as real-world performance).

## 3. Verified Held-Out Synthetic Evaluation Metrics (from `ml/models/model_metadata.json`)

**Evaluated At (UTC):** `2026-12-14T22:06:09.456298+00:00` | **Classification Threshold:** `0.5`

| Metric Category | Metric | Measured Value (`v001`) |
|---|---|---|
| Classification (Test, `n=16306`) | ROC-AUC | `0.9678` |
| Classification (Test) | PR-AUC (Average Precision) | `0.8549` |
| Classification (Test) | Accuracy | `0.9265` |
| Classification (Test) | Precision | `0.7868` |
| Classification (Test) | Recall | `0.9689` |
| Classification (Test) | F1 Score | `0.8684` |
| Ranking (Eligible Groups `n=1634`) | Precision@1 | `0.8678` |
| Ranking (Eligible Groups) | NDCG@3 | `0.9258` |
| Ranking (Eligible Groups) | Mean Reciprocal Rank (MRR) | `0.9316` |
| Ranking (Eligible Groups) | Mean Average Precision (MAP) | `0.9216` |

### 5-Fold Grouped Cross-Validation Summary (Dev Split: `10000` requests)

- **ROC-AUC:** `0.9656 +/- 0.0013`
- **PR-AUC:** `0.8503 +/- 0.0042`
- **F1 Score:** `0.8654 +/- 0.0049`
- **Eligible Precision@1:** `0.8659 +/- 0.0057`
- **Eligible NDCG@3:** `0.9231 +/- 0.0034`
