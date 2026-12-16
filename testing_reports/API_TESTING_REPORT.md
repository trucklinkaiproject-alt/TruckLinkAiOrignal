# FastAPI Backend & REST API Testing Report

**Execution Timestamp (UTC):** `2026-12-16T17:02:19.971839+00:00`  
**Service Root:** `ml/api/main.py` (FastAPI Application with Admin, ML Governance, and Recommendation Routers)

## 1. Key Verified Endpoints

| Endpoint | Method | Auth Requirement | Verified Behavior |
|---|---|---|---|
| `/health` | `GET` | Public | Returns HTTP `200`, `model_loaded: true`, `artifact_version: "v001"`, and supported vehicle list. |
| `/ready` | `GET` | Public | Confirms readiness & loaded recommender model state (`200`). |
| `/recommend` | `POST` | Firebase Bearer JWT (`verify_firebase_token`) | Rejects unauthenticated (`401`) and invalid vehicle/coords (`422`); filters ineligible candidates & returns Top-1 broker + writes `MLRecommendationEvents`. |
| `/admin/ml/status` | `GET` | Admin Custom Claim / `Admins` Doc (`verify_admin_token`) | Enforces `401` RBAC block on unauthenticated callers; returns active `v001` synthetic metrics & real-data separation. |
| `/admin/ml/runs`, `/admin/ml/versions`, `/admin/ml/rollback`, `/admin/ml/sync-outcomes` | `GET/POST` | Admin Auth | Tested within `ml/tests/test_ml_pipeline_evaluation_status.py` and `ml/tests/test_continuous_learning_pipeline.py`. |

## 2. QA Test Case Results (AI & FastAPI)

| Test ID | Type | Execution Mode | Scenario | Duration | Status |
|---|---|---|---|---|---|
| `TC-AI-01` | Positive | Real ML Artifact + FastAPI TestClient | ModelArtifactStore & /health + /ready verify v001 HistGradientBoostingClassifier (44 features, SHA-256) | 14 ms | **PASSED** |
| `TC-AI-02` | Positive/Negative | Real v001 Model + FastAPI + Mock Repo | /recommend excludes offline/wrong-vehicle/on-ride drivers, returns Top-1 eligible broker or empty gate | 149 ms | **PASSED** |
| `TC-AI-03` | Positive/Negative | FastAPI TestClient + RBAC | /admin/ml/status blocks unauthorized access (401) and exposes genuine v001 synthetic metrics + Real N/A | 40 ms | **PASSED** |
