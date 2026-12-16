# Test Execution Results Log Summary

**Execution Timestamp (UTC):** `2026-12-16T17:02:19.971839+00:00`  
**Master Orchestrator:** `run_full_qa.bat` -> `qa/run_qa_suite.py`  
**Full Raw Log:** `testing_reports/qa_execution.log`

## 1. Suite Commands & Regression Totals

- **Flutter Static Analysis:** `cd TruckLinkAiOrignal && flutter analyze --no-pub` -> **PASSED** (No issues found (0 errors/warnings/info))
- **Flutter Complete Test Run:** `cd TruckLinkAiOrignal && flutter test --no-pub` -> **PASSED** (159 passed, 0 failed, 0 skipped)
- **Admin Panel QA + Lint + Build:** `cd admin_panel && node --test tests/admin_qa.test.mjs` -> **PASSED** (4/4 Admin QA passed (driverStatus.ts + oxlint + tsc -b + vite build))
- **Python ML & FastAPI Complete Pytest Run:** `cd ml && python -m pytest tests -v` -> **PASSED** (104 passed, 0 failed, 0 skipped)
- **Firestore Emulator + E2E Pytest Run:** `python -m pytest qa/test_firebase_emulator.py qa/test_e2e_workflow.py -v` -> **PASSED** (8 passed, 0 failed, 0 skipped (Emulator 127.0.0.1:8080))

## 2. Detailed 35 Test Case Execution Table

| Test ID | Type | Execution Mode | Scenario | Duration | Status |
|---|---|---|---|---|---|
| `TC-USR-01` | Positive/Negative | Flutter Unit (Dart) | Validate shipment coordinates & readable addresses and reject invalid/placeholder coordinates | 90 ms | **PASSED** |
| `TC-USR-02` | Positive | Flutter Unit (Dart) | Serialize non-PII shipment request payload cleanly for FastAPI /recommend | 17 ms | **PASSED** |
| `TC-USR-03` | Positive | Flutter Unit (Mock API) | BrokerRecommendationCubit parses Top-1 AI recommendation & handles empty state cleanly | 17 ms | **PASSED** |
| `TC-USR-04` | Negative | Flutter Unit (Mock API) | BrokerRecommendationCubit emits ErrorState cleanly when recommendation API fails | 14 ms | **PASSED** |
| `TC-USR-05` | Positive | Flutter Unit (FakeFirestore) | Shipper cancels pre-assignment order across all 3 Firestore mirrors with reversal bookkeeping | 38 ms | **PASSED** |
| `TC-USR-06` | Negative | Flutter Unit (Dart) | Shipper cancellation is blocked once a driver is assigned or shipment is in transit | 7 ms | **PASSED** |
| `TC-USR-07` | Positive | Flutter Unit (Dart) | User module Dark Theme isolation does not mutate Broker or Driver theme states | 26 ms | **PASSED** |
| `TC-USR-08` | Negative | Flutter Unit (Dart) | User offer-response guard enforces shipper ownership and rejects duplicate offer responses | 8 ms | **PASSED** |
| `TC-BRK-01` | Positive/Negative | Flutter Unit (Dart) | Enforce strict Broker online status & exact Driver vehicle eligibility matching | 58 ms | **PASSED** |
| `TC-BRK-02` | Positive | Flutter Unit (Dart) | Resolve live Broker active orders accurately using onRideDriverCount | 11 ms | **PASSED** |
| `TC-BRK-03` | Positive | Flutter Unit (Dart) | Compute Broker completion, acceptance, and cancellation rates safely | 10 ms | **PASSED** |
| `TC-BRK-04` | Negative | Flutter Unit (Dart) | Normalize negative distance and handle NaN/missing GPS coordinates safely | 7 ms | **PASSED** |
| `TC-BRK-05` | Positive | Flutter Unit (Dart) | Isolate Broker Dark Theme state from User and Driver theme cubits | 22 ms | **PASSED** |
| `TC-BRK-06` | Positive/Negative | Flutter Unit (Retry Logic) | Retry pending order sync cleanly after transient failure without duplicating orders | 41 ms | **PASSED** |
| `TC-DRV-01` | Positive/Negative | Flutter Unit (Dart) | Validate strict online + fresh heartbeat + valid GPS separation from stale/offline drivers | 65 ms | **PASSED** |
| `TC-DRV-02` | Positive | Flutter Unit (Fake GPS) | DriverLocationCubit handles background tracking start, duplicate guard, and manual pause cleanly | 164 ms | **PASSED** |
| `TC-DRV-03` | Positive | Flutter Unit (Dart) | DriverAnalyticsCalculator deduplicates mirrored records and sums only completed payouts | 52 ms | **PASSED** |
| `TC-DRV-04` | Positive | Flutter Widget Test | Driver Dashboard ID and GPS layout wraps cleanly without horizontal overflow or overlap | 1484 ms | **PASSED** |
| `TC-DRV-05` | Positive | Flutter Unit (Dart) | DriverThemeCubit retains green brand accent and isolates Dark Mode from User & Broker | 18 ms | **PASSED** |
| `TC-DRV-06` | Negative | Flutter Unit (Dart) | Driver presence evaluator rejects stale heartbeats and blocked/suspended accounts | 15 ms | **PASSED** |
| `TC-FB-01` | Positive/Negative | Real Firestore Emulator (firestore.rules) | Authenticated Shipper creates & reads own order; unauthenticated read/write denied (HTTP 403) | 4053 ms | **PASSED** |
| `TC-FB-02` | Negative | Real Firestore Emulator (firestore.rules) | Cross-user isolation blocks foreign reads and prevents client writes to ML governance collections | 276 ms | **PASSED** |
| `TC-FB-03` | Positive/Negative | Real Firestore Emulator (firestore.rules) | Firestore rules permit pending Shipper cancellation (200) but block post-assignment cancellation (403) | 366 ms | **PASSED** |
| `TC-FB-04` | Positive/Negative | Real Firestore Emulator (firestore.rules) | Deterministic review succeeds once on completed order; duplicate & foreign-UID reviews denied | 184 ms | **PASSED** |
| `TC-ADM-01` | Positive/Negative | Node Test + Compiled driverStatus.ts | evaluateAdminDriverStatus enforces On Ride > Online > Offline priority and excludes stale heartbeats | 6 ms | **PASSED** |
| `TC-ADM-02` | Positive | Node Test + Compiled driverStatus.ts | evaluateBrokerNetworkStatus isolates Broker Online/Offline/Active state accurately | 0 ms | **PASSED** |
| `TC-ADM-03` | Positive | Real oxlint + tsc -b + vite build | Admin Panel lint (oxlint) & production build (tsc -b && vite build) succeed without Section C | 15208 ms | **PASSED** |
| `TC-ADM-04` | Positive | Node Source/Integration Check | Admin Panel MlPipeline dynamically resolves v001 synthetic metrics & isolates Real Held-Out Evaluation N/A | 2 ms | **PASSED** |
| `TC-AI-01` | Positive | Real ML Artifact + FastAPI TestClient | ModelArtifactStore & /health + /ready verify v001 HistGradientBoostingClassifier (44 features, SHA-256) | 14 ms | **PASSED** |
| `TC-AI-02` | Positive/Negative | Real v001 Model + FastAPI + Mock Repo | /recommend excludes offline/wrong-vehicle/on-ride drivers, returns Top-1 eligible broker or empty gate | 149 ms | **PASSED** |
| `TC-AI-03` | Positive/Negative | FastAPI TestClient + RBAC | /admin/ml/status blocks unauthorized access (401) and exposes genuine v001 synthetic metrics + Real N/A | 40 ms | **PASSED** |
| `TC-E2E-01` | Positive | Real Full-Stack (Firestore Emulator + FastAPI + v001 ML) | Full workflow: Shipper creates request -> AI Top-1 -> Broker assigns Driver -> On Ride -> Complete -> Review -> ML outcome | 1078 ms | **PASSED** |
| `TC-E2E-02` | Negative | Real Full-Stack (Firestore Emulator + FastAPI) | End-to-end no-eligible-broker scenario yields empty recommendations and ai_executed=False | 87 ms | **PASSED** |
| `TC-E2E-03` | Negative | Real Full-Stack (Firestore Emulator + firestore.rules + ML Collector) | Shipper cancellation blocks subsequent broker driver assignment (403) and excludes order from ML training outcomes | 234 ms | **PASSED** |
| `TC-E2E-04` | Negative | Real Full-Stack (Firestore Emulator + FastAPI RBAC) | Unauthorized requests are rejected across both FastAPI secured endpoints and Firestore Emulator rules | 151 ms | **PASSED** |
