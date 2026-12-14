# TruckLink AI — Complete Application Audit (Report 1 of 2)

**Audit date:** 10 December 2026
**Scope:** the whole repository at commit `db860bd` (`main`):
- Flutter app (`TruckLinkAiOrignal/`)
- React Admin Panel (`admin_panel/`)
- FastAPI/ML service (`ml/`)
- Firestore rules
- deployment configs (`render.yaml`, `Dockerfile`, `vercel.json`, `.github/workflows/`)

**Mode:** read-only.
- No source, configuration, rules, model or data were changed.
- Nothing was deployed or pushed.
- The only new files are this report and Report 2.

---

## How findings were verified

| Evidence label | Meaning |
|---|---|
| **VERIFIED (emulator)** | Reproduced against the **current** `firestore.rules`, in a local Firestore emulator (offline demo project, no real data). |
| **VERIFIED (code)** | Confirmed by reading the exact code path cited. |
| **VERIFIED (run)** | Confirmed by running a tool or test. |
| **RISK** | Plausible from the code, but not reproduced end to end. |
| **UNVERIFIED** | Depends on something I could not inspect, such as the Firebase console, the billing plan or production data. |

### Checks that were run

| Check | Result |
|---|---|
| `flutter analyze --no-pub` | **No issues found** |
| `flutter test --no-pub` (all tests) | **87 passed, 1 failed**. The failure is `test/offerAndDriverPresence_test.dart:195` (on-ride presence with a stale heartbeat). It already failed before this audit. |
| `pytest` in `ml/` | **53 passed** |
| Admin Panel `tsc -b --noEmit` | **Passed** |
| Admin Panel `oxlint` | 4 warnings: 3 × `exhaustive-deps` in `Messages.tsx`, 1 unused variable in `Requests.tsx` |
| Admin Panel `npm audit --omit=dev` | **8 advisories: 1 critical, 6 high, 1 moderate.** All are in transitive dependencies (see §10). |
| Rules probe script (emulator) | **19 of 19 attack scenarios allowed.** Both control cases (changing your own role, writing the ML registry) were correctly denied. |
| `firebase functions:list` | **No Cloud Functions deployed** in `trucklink-ai-orignal` |
| GitHub Actions run history (public API) | **10 of 10 recent runs of `ml_retraining.yml` failed** |
| Live `GET /health` on Render | HTTP 200 |
| Model artifact SHA-256 before and after testing | Unchanged (`f02a5d41…`), matching `active_model.json` |

---

## 1. Executive Summary

TruckLink AI is a **functionally complete and generally well-built** project:
- The Flutter code is clean under static analysis, and almost all tests pass.
- The core multi-step workflows (cancellation, driver assignment, order numbering) use real Firestore transactions.
- Admin authorization is genuinely enforced on the server, not just hidden in the UI.
- The ML service has careful eligibility filtering and a well-engineered versioned model registry.
- No secrets are committed to Git.

The **main weakness is the Firestore security model**. Most rules check *who* is writing, but not *which fields* they write or *what values* they use. The emulator proved that a normal signed-in user can:

1. **Read any private chat.** Chat IDs are derived from two user IDs, and user IDs can be listed. A user adds themselves to the chat's participant list and then reads every message. → **CRITICAL**
2. **Rewrite any Broker's or Driver's rating and statistics.** These fields are also **input features for the AI recommender**, so this falsifies ratings shown to users and lets anyone steer recommendations. → **HIGH**
3. **Undo an admin block, as a blocked Broker or Driver**, by setting their own `status` back. A Broker can also mark itself verified. → **HIGH**
4. **Change financial and status fields on an order they take part in:**
   - a Shipper can lower `customer_fare` after acceptance
   - a Driver can raise their own `driver_fare`
   - anyone on the order can set `completed`

   → **HIGH**
5. **Create fake orders, broker inbox requests and driver offers addressed to anyone.** These pollute statistics and the "genuine outcome" data the AI will later train on. → **HIGH**
6. **Read every user's profile (phone, email) and every driver's live GPS position.** → **HIGH** (privacy)

The second major theme is **cost and scale on the free (Spark) plan**:
- Each online driver writes to Firestore about every **2 seconds**, touching 2–3 documents per write.
- On Spark's **20,000 writes/day** allowance, roughly **5 driver-online hours per day** use up the whole daily write quota for the project. Every broker screen listening to those drivers burns through the **50,000 reads/day** allowance just as fast.

Other important findings:
- **No Cloud Functions are deployed.** Admin Panel features built on `httpsCallable` cannot work. Cloud Functions require the paid Blaze plan.
- **Firebase Storage now requires Blaze** (from 3 February 2026). The Shipper profile-photo upload will fail if the project is on Spark (plan **UNVERIFIED**).
- **The ML retraining GitHub workflow is invalid** and has never run successfully.
- **The recommendation service is hard-coded to return 1 broker**, not 3.

**Overall verdict:** the features are finished, but **the project is not production-safe until the Priority-1 rule fixes in §11 are done.** None of these fixes needs paid infrastructure.

---

## 2. Architecture Overview

### 2.1 Components

```
┌──────────────────────────┐        ┌──────────────────────────────┐
│ Flutter app (3 roles)    │        │ React Admin Panel (Vercel)   │
│ Shipper / Broker / Driver│        │ Firebase JS SDK + Admin API  │
└───────┬───────────┬──────┘        └───────┬──────────────┬───────┘
        │Firestore  │HTTPS POST /recommend   │Firestore     │HTTPS /admin/*
        │Auth, FCM  │(Firebase ID token)     │(isAdmin rules)│(claim + Admins doc)
        ▼           ▼                        ▼              ▼
┌──────────────────────────┐        ┌──────────────────────────────┐
│ Firebase project         │◄───────│ FastAPI on Render (free)     │
│ trucklink-ai-orignal     │ Admin  │ ml/api/main.py               │
│ Auth · Firestore · FCM   │ SDK    │ /recommend /health /admin/*  │
│ (Storage: needs Blaze)   │        │ /internal/ml/* + background  │
│ No Cloud Functions       │        │ retraining thread            │
└──────────────────────────┘        └──────────────┬───────────────┘
                                                   │ model registry in Firestore
                                    ┌──────────────▼───────────────┐
                                    │ GitHub Actions (scheduled)   │
                                    │ ml_retraining.yml — INVALID  │
                                    └──────────────────────────────┘
```

### 2.2 Flutter structure

- `lib/Features/{Auth, User Module, Broker Module, Driver Module}` each contain `Pages`, `bloc` (flutter_bloc Cubits), `Services`, `Widgets` and `Models`.
- Shared code lives in `lib/Core`:
  - `orderService.dart` (status transition map)
  - `notificationService.dart`
  - `recommendationApiService.dart`
  - `brokerStatsService.dart`
  - `reverseGeocodingService.dart`
  - theme and widgets
- After login, `AuthCubit` reads the role and the account's `status`, then routes to `ShipperBottomNavBar`, the Broker nav bar or `TransporterHomePage` (Driver).
- Blocked or suspended accounts are refused **in the client** (`authCubit.dart:206`, `splashScreenPage.dart:121`).

### 2.3 Order data flow and source of truth

1. **Request created** (`createReqcubit.dart`):
   - The order ID is `millisecondsSinceEpoch`.
   - The order number comes from a transaction on `AppData/appVariables.orderNo`.
   - One batch writes the same map to `User/{uid}/Requests/{id}`, `Broker/{b}/IncomingRequests/{id}` and the root `Orders/{id}`.
2. **Quote and accept or reject:** the Broker and the Shipper update all three mirror copies with batched writes.
3. **Driver assignment** (`brokerAssignDriverCubit.dart`):
   - a transaction claims `Orders/{id}`
   - then `Orders/{id}/DriverOffers` and `Driver/{d}/ReceivedOffers` are written
4. **Driver accepts** (a transaction in `driverOffersCubit.acceptOffer`), then the journey statuses follow, then `completed`.
5. **Shipper cancellation** (`shipperOrderCancellationService.dart`): a transaction updates all three copies. This is now also enforced by the rules (`db860bd`).

**Canonical source of truth:**

| Entity | Canonical location | Copies |
|---|---|---|
| Order | `Orders/{id}` | The other two are copies for per-role inbox queries. |
| Driver identity, live presence | `Driver/{uid}` | `Broker/{b}/DriverNetwork/{d}`, which is refreshed by the driver's own GPS batch |
| Broker profile and statistics | `Broker/{uid}` | — |
| Chat | `chats/{chatId}`, `messages` | — |

### 2.4 AI flow (details in Report 2)

1. The Shipper's create-request screen calls `POST /recommend` with a Firebase ID token.
2. FastAPI verifies the token, then reads every broker, each broker's drivers and the active orders from Firestore.
3. It drops ineligible brokers using hard rules: online, vehicle match, live GPS, heartbeat no older than 120 s, distance no more than 150 km.
4. It scores the remaining brokers as 40% ML probability + 60% weighted priority score, and returns the **top 1**.
5. Flutter (`brokerRecommendationCubit.dart:83`) also keeps only `.first`.

### 2.5 External services

| Service | Used for | Credit card needed |
|---|---|---|
| Firebase (Auth, Firestore, FCM; Storage needs Blaze) | App data | Spark: no. Blaze: yes |
| Render free web service | FastAPI recommender | No (Render docs) |
| Vercel | Admin Panel and Flutter web | No (Hobby) |
| GitHub Actions | Scheduled retraining | No (public repo) |
| OpenStreetMap Nominatim | Place search (`mapscreenpage.dart:388`) | No (usage policy applies) |

### 2.6 Security boundaries

| Boundary | Enforced by | Strength |
|---|---|---|
| Admin actions | `isAdmin()` rule (custom claim OR active `Admins` doc), plus FastAPI `verify_admin_token` (claim AND doc) | **Strong** |
| ML collections | `allow write: if false`; Admin SDK only | **Strong** |
| Role change on `User` | `status` and `role` blocked in the owner's update | Good, but `User` only |
| Order participation | `isOrderParticipant()` | Identity only, **no field or value validation** |
| Shipper cancellation and cancelled-order lock | Rules added in `db860bd` | **Strong** |
| Broker/Driver profile fields | Owner may write **any** field; anyone may write the rating/statistics fields | **Weak** |
| Chats | Participant check that the caller can satisfy themselves | **Broken** |

---

## 3. Critical Findings

### APP-01 — Any signed-in user can join and read any private chat
- **Severity:** CRITICAL · **Module:** Notifications & Chat / Firestore rules · **Essential:** Yes
- **Where:**
  - `TruckLinkAiOrignal/firestore.rules`: `match /chats/{chatId}`, `allow update` (around line 518); messages `allow read` (around line 525)
  - chat IDs: `getDeterministicChatId(a, b)` in `orderDetailPage.dart:506` and `brokerDriverDetailsPage.dart:320`
- **What is wrong:** the chat `update` rule passes when `request.auth.uid in request.resource.data.participants`. That is the **new** value, which the attacker controls. So anyone can add themselves to an existing chat. Message reads only check membership in `participants`.
- **Evidence:** VERIFIED (emulator). "Outsider adds self to an existing chat participants" was **ALLOWED**. "Outsider then reads that chat messages" was **ALLOWED**.
- **Why it matters:**
  - Chat IDs are built from two user IDs.
  - Every `User`, `Broker` and `Driver` document can be listed by any signed-in user (APP-06), so every chat ID can be computed.
  - Anyone who registers a free Shipper account can read every conversation: phone numbers, addresses, prices.
- **Fix:** let only existing participants update a chat, and keep `participants` fixed after creation. For example, `request.auth.uid in resource.data.participants && !request.resource.data.diff(resource.data).affectedKeys().hasAny(['participants'])`. On create, require `participants.size() == 2` and that the caller is one of them. Remove the `isChatIdParticipant()` regex fallback on reads, or replace it with an exact split of the ID into two UIDs.

---

## 4. High-Priority Findings

### APP-02 — Anyone can rewrite any Broker's or Driver's rating and statistics (which are also AI features)
- **Severity:** HIGH · **Module:** Broker, Driver, AI / Firestore rules · **Essential:** Yes
- **Where:** `firestore.rules`:
  - `Broker/{brokerId}` `allow update`, the second branch: an `affectedKeys().hasOnly([... 'rating', 'total_reviews', 'completed_requests', 'acceptance_rate', ...])` allow-list with **no ownership condition**
  - `Driver/{driverId}`, the third branch
  - `DriverNetwork/{driverId}`
- **Evidence:** VERIFIED (emulator). Both probes were **ALLOWED**:
  - "any user rewrites another Broker rating/completed_requests"
  - "any user rewrites another Driver rating"
- **Why it matters:**
  - A competitor can drop a broker's rating to 1 or inflate their own.
  - `broker_rating`, `total_reviews`, `completed_requests`, `broker_acceptance_rate` and the other statistics are **direct model features**, and they feed the 60% priority score. So anyone can manipulate who gets recommended.
  - The values also flow into future training rows.
- **Why it exists:** the client recalculates aggregates after a review or order (`brokerStatsService.dart`, `reviewService.dart`), so the rule was opened to every user.
- **Fix:**
  - **Best:** compute aggregates on a trusted server. Cloud Functions need Blaze, but the existing FastAPI service (Admin SDK) on Render can do it for free.
  - **Minimum (rules only):** allow these fields to change only in the same write as a new `Reviews` document, checked with `existsAfter`/`getAfter`. Limit `total_reviews` to `+1`, keep `rating` between 1 and 5, and require the caller to be a participant in a completed order with that broker.

### APP-03 — A blocked Broker or Driver can unblock themselves; a Broker can verify itself
- **Severity:** HIGH · **Module:** Broker, Driver, Admin · **Essential:** Yes
- **Where:**
  - `firestore.rules`: `Broker` `allow update: if isOwner(brokerId) || ...`, where the owner may write any field
  - `Driver` owner branch (only `email_verified`, `verification_status` and `broker_id` are restricted; `status` is not)
  - The admin blocks by writing `status: 'blocked'` (`admin_panel/src/services/firestoreService.ts:215`, `:378`) or `isVerified` (`:227`)
- **Evidence:** VERIFIED (emulator). Both probes were **ALLOWED**:
  - "blocked Broker un-blocks itself (status) and self-verifies"
  - "blocked Driver un-blocks itself (status)"
- **Why it matters:** admin moderation can be undone from any modified client or a short script. The app's block checks run only in the client (`authCubit.dart:206`).
- **Fix:** add `!request.resource.data.diff(resource.data).affectedKeys().hasAny(['status','isVerified','is_verified','verification_status','role','account_status'])` to the owner branches of `Broker` and `Driver`, as is already done for `User`. Also consider an `isNotBlocked()` helper (it currently `return true;`) that checks the caller's own `status` before order writes.

### APP-04 — Order financial and status fields can be changed by any participant
- **Severity:** HIGH · **Module:** Shipper, Broker, Driver, Financials · **Essential:** Yes
- **Where:** `firestore.rules` `Orders` `allow update` (around line 482), plus the `Requests` and `IncomingRequests` mirrors. Only cancellation is validated (added in `db860bd`).
- **Evidence:** VERIFIED (emulator). All four probes were **ALLOWED**:
  - Shipper sets `customer_fare: 1` after acceptance
  - Shipper sets their own order `completed`
  - assigned Driver sets `driver_fare: 99999`
  - Broker sets `completed` with no driver
- **Why it matters:**
  - The Broker Financials screen (`orderDetailPage.dart`) and Driver Analytics (`driverAnalyticsCalculator.dart`) display these fields, so they can show false money.
  - Fake completions also inflate `completed_requests` and create false "successful" ML training labels.
- **Fix:**
  - **(a)** Freeze money fields once they are set:
    - `customer_fare`, `customerFare`, `accepted_fare` after `shipper_decision == 'accepted'`
    - `driver_fare` after `driver_offer_sent`
  - **(b)** Validate status transitions in the rules with a small `allowedNext(status)` map that mirrors `OrderService` (`orderService.dart:24`), plus a check on who may make each transition:
    - Broker: quote, assign
    - Shipper: accept, reject, cancel
    - assigned Driver: journey statuses, `completed`
  - **(c)** Require `completed` to be written only by `assigned_driver_id`.

### APP-05 — Anyone can create fake orders, broker inbox requests and driver offers
- **Severity:** HIGH · **Module:** Firebase/Database, AI data quality · **Essential:** Yes
- **Where:** `firestore.rules`:
  - `Orders` `allow create: if isAuthenticated();`
  - `IncomingRequests` `allow create: if isAuthenticated();`
  - `ReceivedOffers` `allow create: if isAuthenticated();`
  - `DriverOffers` `allow create: if isAuthenticated();`
- **Evidence:** VERIFIED (emulator). All three probes were **ALLOWED**:
  - create `Orders/fake1` naming another broker with `status: 'completed'`
  - create an `IncomingRequest` in another broker's inbox
  - create a `ReceivedOffer` for any driver
- **Why it matters:**
  - spam and phishing offers to drivers
  - fake "completed" orders counted by the stats code and by `ml/training/real_data_collector.py` (which turns completed orders into **positive training labels**)
  - inbox flooding
- **Fix:**
  - `Orders` create: require `request.resource.data.user_uid == request.auth.uid` (or `userUid`), `status == 'pending'`, no `assigned_driver_id`, and no money fields.
  - `IncomingRequests` create: require the same, plus `getAfter(Orders/{id})` existing with the same `broker_id`.
  - `ReceivedOffers`/`DriverOffers` create: require `broker_id == request.auth.uid` and that the caller is the broker on `Orders/{orderId}`.

### APP-06 — Personal data and live driver locations are readable by every signed-in user
- **Severity:** HIGH (privacy) · **Module:** Firebase/Database · **Essential:** Yes
- **Where:** `firestore.rules`:
  - `User/{userId}` `allow read: if isAuthenticated();`
  - `Broker` read
  - `Driver` read (includes `current_lat`/`current_lng`)
  - `DriverNetwork` read: `isOwner(brokerId) || isAuthenticated()`
- **Evidence:** VERIFIED (emulator). Both probes were **ALLOWED**:
  - read another user's profile (phone and email)
  - read a Driver document with live GPS

  `read` also allows `list`, so whole collections can be downloaded.
- **Why it matters:** this exposes PII and the real-time location of drivers. It is a privacy and safety risk and it enables APP-01.
- **Fix:**
  - Restrict `User` reads to the owner, admin, or a counterparty on a shared order (checked through an order document).
  - Split public broker information (name, rating, city) from private fields. Easiest: a `BrokerPublic/{id}` document, or keep public fields on `Broker` and move contact details into a private subcollection.
  - Restrict `Driver` reads to the owner, their own broker (`resource.data.broker_id == request.auth.uid`) and admins. The recommender reads drivers through the Admin SDK, so it is not affected.

### APP-07 — Driver GPS writes every 2 seconds use up the free Firestore quota
- **Severity:** HIGH (cost/availability on Spark) · **Module:** Driver / Performance · **Essential:** Yes, if you stay on the free plan
- **Where:**
  - `lib/Features/Driver Module/Services/driverLocationService.dart`:
    - `minFirebaseUpdateInterval = 2 s` and `heartbeatInterval = 2 s` (lines 105–107)
    - `distanceFilter: 0` (lines 418, 440, 449)
    - a batch writing `Driver/{id}` + `Broker/{b}/DriverNetwork/{id}` (+ `Orders/{activeOrder}` during a ride), around line 900
  - listeners: `brokerDriverNetworkCubit.dart:295/315/334`
- **Evidence:** VERIFIED (code). Rates below are estimated from the code.
  - About 1,800 ticks/hour × 2–3 document writes ≈ **3,600–5,400 writes per online driver per hour**.
  - Spark allows **20,000 writes/day and 50,000 reads/day** ([Firebase pricing plans](https://firebase.google.com/docs/projects/billing/firebase-pricing-plans)).
  - So about **4–5 driver-online hours a day** can use the whole project's write allowance.
  - Every client listening to those drivers is charged a read for each change. One broker screen watching 5 online drivers ≈ 9,000 reads/hour.
  - When the quota is exceeded, Spark **blocks the product** instead of charging, so the whole app would stop writing (orders, chat) until the quota resets.
- **Fix (free):**
  - Write to Firestore only when the driver moves more than about 50–100 m, or every 30–60 s otherwise. The local `distanceFilter` and on-device UI can stay at 2 s.
  - Send the heartbeat every 60 s, not 2 s, and raise the recommender's freshness window (`MAX_DRIVER_HEARTBEAT_AGE_SECONDS = 120`) to about 180 s to match.
  - Stop mirroring live GPS into `DriverNetwork`. Brokers can listen to `Driver` documents filtered by `broker_id`.

  **Scale effect:**

  | Online drivers | Effect |
  |---|---|
  | 100 | Exceeds Spark within the first hour of the day |
  | 1,000 | Needs Blaze plus throttling anyway |
  | 10,000+ | Needs a dedicated presence channel (for example, Realtime Database, which is billed by bandwidth, not per write) |

---

## 5. Medium-Priority Findings

| ID | Finding | Evidence | Where | Fix |
|---|---|---|---|---|
| **APP-08** | **The ML retraining workflow is invalid and never runs.** It uses `secrets.ML_CRON_SECRET` in a step `if:`. GitHub docs say secrets "cannot be directly referenced in `if:` conditionals" ([workflow syntax](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax)). All 10 recent runs failed on the `push` event, which is the usual sign of a workflow-file validation error. The workflow has no `push` trigger. | VERIFIED (run history + docs) | `.github/workflows/ml_retraining.yml`, last step | Move the secret to a job-level `env:` and test `env.CRON_SECRET != ''`. Also, the step only calls `/health`. Replace that with the protected `POST /internal/ml/scheduled-check`. |
| **APP-09** | **No Cloud Functions are deployed.** The Admin Panel calls `httpsCallable` for setting admin claims (`pages/Settings.tsx:62`), deleting users (`firestoreService.ts:142`) and broadcasts (`:1334`). These calls fail. Cloud Functions require Blaze ([Functions quotas](https://firebase.google.com/docs/functions/quotas)). | VERIFIED (`firebase functions:list` → none) | `admin_panel/functions/index.js`, `TruckLinkAiOrignal/functions/index.js` | Move these three operations to the FastAPI `/admin/*` routes, which are already admin-protected with the Admin SDK and work on Render's free tier. Remove the dead callable code. |
| **APP-10** | **Firebase Storage now requires Blaze.** Spark projects lost bucket access on **3 February 2026** ([Storage FAQ](https://firebase.google.com/docs/storage/faqs-storage-changes-announced-sept-2024)). The Shipper photo upload uses `FirebaseStorage.instance` (`shipperPersonalInfoPage.dart:96`). There is no `storage.rules` in the repo or in `firebase.json`. | VERIFIED (code + docs); billing plan UNVERIFIED | `shipperPersonalInfoPage.dart:96`, `firebase.json` | If staying on Spark, store a small compressed avatar (under 100 KB, base64) in the profile document, or use initials. If on Blaze, add `storage.rules` to the repo (owner-only write, size and content-type limits). |
| **APP-11** | **FastAPI auth falls back to "development mode".** If `ENVIRONMENT` is unset (its default is `development`), a missing header returns `dev_user` and **any token string is accepted as a UID**. `render.yaml` sets `production`, but the **`Dockerfile` does not**. | VERIFIED (code) | `ml/api/auth.py` `verify_firebase_token`; `Dockerfile` | Default to `production`. Fail closed when the Admin SDK is missing. Set `ENV ENVIRONMENT=production` in the Dockerfile. |
| **APP-12** | **API hardening gaps:** `allow_origins=["*"]` with `allow_credentials=True`; raw exception text returned to clients (`detail=str(e)` in `main.py` and `auth.py`); no rate limiting on `/recommend`; no request size limit. | VERIFIED (code) | `ml/api/main.py:238–245, ~398`; `ml/api/auth.py` | List the Vercel and web origins explicitly. Return generic errors and log the details. Add a per-UID in-memory limit (for example, 10/min) or `slowapi`. |
| **APP-13** | **Each `/recommend` call reads the database N+1 times:** all `Broker` documents, then per broker its `DriverNetwork` and a `Driver` query, plus `Orders` queries per status. That is about 2 + 2×brokers + statuses, multiplied by the documents returned. | VERIFIED (code) | `ml/api/main.py:297–377`; `ml/api/firestore_repository.py:93–285` | Cache broker and driver snapshots in the API for 15–30 s. Query `Driver` once with `where('availability_status','==','online')` and group by broker. |
| **APP-14** | **The global order counter is writable by any user**, so order numbers can be reset or duplicated. The client falls back to a random 6-digit number if the transaction fails (`createReqcubit.dart`, around line 70), which can also duplicate. | VERIFIED (emulator: "any user resets the global order counter" **ALLOWED**) | `firestore.rules` `AppData`; `createReqcubit.dart` | Allow only `orderNo == resource.data.orderNo + 1`. On failure, show an error instead of a random number. |
| **APP-15** | **Notification spoofing.** Any user can create a notification in anyone's inbox, provided they put their own `sender_id`. | VERIFIED (emulator **ALLOWED**) | `firestore.rules` `.../Notifications` create | Require the sender to share an order or chat with the recipient, or create notifications on the server. |
| **APP-16** | **Review integrity:** the same participant can post unlimited reviews on one order, and reviews are allowed **before** completion. | VERIFIED (emulator: both **ALLOWED**) | `firestore.rules` `Reviews` (root and subcollections) | Use a deterministic document ID `{orderId}_{reviewerId}` with `!exists(...)`. Require `getOrder(orderId).status == 'completed'` and that the reviewer is the shipper (or the driver, as designed). |
| **APP-17** | **Order ID collisions and request reuse.** `orderId = DateTime.now().millisecondsSinceEpoch` can collide between users. `currentRequest` is never cleared after `createRequestToBroker` succeeds, so a later send can reuse the same ID and overwrite `Orders/{id}`, leaving the first broker's mirror orphaned. | RISK (code; UI path not reproduced) | `createReqcubit.dart:47`, `:128–170` | Use `_firestore.collection('Orders').doc().id`. Set `currentRequest = null` after success. Use `create` semantics (fail if the document exists). |
| **APP-18** | **Retraining can run inside the live inference server.** `/recommend` launches `_schedule_auto_outcome_check_in_background()`, which can run the full training pipeline in a thread on the Render free instance (shared CPU and RAM; the instance may spin down mid-run). | VERIFIED (code) | `ml/api/main.py:131–190` | Set `ML_AUTO_RETRAIN_ENABLED=false` on Render and train only in GitHub Actions or locally (Report 2). |
| **APP-19** | **Render cold starts.** Free services spin down after 15 minutes idle; restart takes about a minute ([Render free tier](https://render.com/articles/platforms-with-a-real-free-tier-for-developers-in-2026)). Flutter waits 45 s and then times out. | VERIFIED (code + docs) | `recommendationApiService.dart:75` | Call `/health` in the background when the create-request screen opens. Show a "waking up the AI service…" state. Make sure the manual broker list remains usable as a fallback. |
| **APP-20** | **Copies of an order can drift apart.** Most flows batch all three copies, but some writers only update `Orders` (for example, ride GPS in `driverLocationService.dart`). Screens that read the copies may show older data. | RISK (code) | Writers listed in §2.3 | Treat `Orders/{id}` as canonical for detail screens. Keep the copies only for list queries, holding summary fields. |
| **APP-21** | **Vulnerable transitive npm dependencies** (Admin Panel). See §10. | VERIFIED (`npm audit`) | `admin_panel/package-lock.json` | Run `npm audit fix` (non-breaking) and re-test the build. |

---

## 6. Low-Priority Improvements

| ID | Item | Where |
|---|---|---|
| APP-22 | A failing unit test that already failed before this work: on-ride presence with a stale heartbeat returns `false`. Either the test or `evaluatePresence` is out of date. | `test/offerAndDriverPresence_test.dart:195`; `brokerDriverNetworkCubit.dart` |
| APP-23 | Admin authorization differs between layers: rules accept the claim **or** the `Admins` document; the API requires **both**. Making both require both is safer. | `firestore.rules` `isAdmin()`; `ml/api/auth.py` |
| APP-24 | Lint warnings: `react-hooks/exhaustive-deps` (`Messages.tsx:226,241,274`), unused `createdOrderBanner` (`Requests.tsx:85`). | Admin Panel |
| APP-25 | Dead helpers: `isNotBlocked()` always returns `true`; `isSuperAdmin()` is unused (deploy warnings). | `firestore.rules:22–31` |
| APP-26 | No `firestore.indexes.json` in the repo, so composite indexes exist only in the console. Export them (`firebase firestore:indexes > firestore.indexes.json`) so they are reproducible. | `TruckLinkAiOrignal/firebase.json` |
| APP-27 | The repository is **public** (the GitHub API answers without auth). No secrets are committed, but the business logic, rules and synthetic data are public. This is fine for an FYP; make it private if needed (private repos get about 2,000 free Actions minutes/month). | — |
| APP-28 | The Nominatim usage policy limits clients to 1 request/second. Search runs on submit (fine); avoid search-as-you-type. | `mapscreenpage.dart:388` |

---

## 7. Module-by-Module Audit

### 7.1 Shipper
**Correct:**
- profile persistence (no "Unknown" flicker)
- transactional cancellation before driver assignment, now enforced server-side
- validated weight and quantity on request creation (rules and client)
- transactional order counter
- loading, empty and error states on the main screens

**Problems:**

| Problem | Findings |
|---|---|
| Can tamper with `customer_fare` and status | APP-04 |
| Order ID collisions and reused request | APP-17 |
| Photo upload depends on Blaze | APP-10 |
| Reviews can be duplicated or posted early | APP-16 |
| The recommendation shows only one broker | Report 2, ML-04 |

### 7.2 Broker
**Correct:**
- the assignment claim transaction blocks cancelled, rejected and already-assigned orders
- "Cancelled by Shipper" label and reversal display
- data is scoped per broker through `IncomingRequests/{brokerId}` and the participant rules

**Financials:**
- There is **no ledger, wallet or transaction collection**. "Financials" are values derived from order fields (agreed fare, reversal).
- So duplicate financial transactions cannot happen, but those values can be tampered with (APP-04).
- Real money movement would need a server-written, append-only ledger.

**Problems:**

| Problem | Findings |
|---|---|
| Statistics and ratings writable by anyone | APP-02 |
| Self-unblock | APP-03 |
| Inbox spam | APP-05 |
| GPS listener read cost | APP-07 |

The check that a driver's vehicle type matches the order is enforced **in the UI and the recommender**, not in the rules. This is acceptable once APP-04 restricts who may assign a driver.

### 7.3 Driver
**Correct:**
- the accept transaction
- analytics use real driver payout fields only, never the customer fare
- on the recommender side, a heartbeat older than 120 s means the driver is treated as offline
- read receipts are limited to the `isRead` fields

**Problems:**

| Problem | Findings |
|---|---|
| Can inflate `driver_fare` | APP-04 |
| Self-unblock | APP-03 |
| Live location readable by everyone | APP-06 |
| 2-second write rate | APP-07 |
| Fake offers can be injected | APP-05 |

`DriverAnalyticsPage` listens to `Orders where assigned_driver_id == uid`. The rules only allow this because every result passes `isOrderParticipant`. That is fine, but each result costs an extra `get()` in the rule evaluation.

### 7.4 Admin Panel
**Correct:**
- the login guard checks the custom claim and the `Admins` document (`context/AuthContext.tsx:41–53`)
- all privileged Firestore writes are protected by `isAdmin()` **on the server**, not only hidden in the UI
- the FastAPI admin routes require claim + document + a non-revoked token
- `.env.local` is git-ignored; `vercel.json` is a plain SPA rewrite
- typecheck passes

**Problems:**

| Problem | Findings |
|---|---|
| Callable functions not deployed | APP-09 |
| Dependency advisories | APP-21 |
| Lint warnings | APP-24 |

When the admin API is unreachable, `updateBrokerStatus` falls back to writing `status: 'online'` when *unblocking*. That marks the broker online even if they are not. It should only remove the block.

### 7.5 Firebase / Database
**Correct:**
- ML collections are locked
- cancellation and assignment guards are in place
- `User` role and status are protected
- the audit log is append-only

**Problems:** APP-01 through APP-06, APP-14, APP-15, APP-16 and APP-26.

**Field naming:** snake_case and camelCase duplicates are everywhere (`user_uid`/`userUid`, `broker_id`/`brokerId`). The rules and readers handle both. The risk is a rule that checks only one spelling: for example, `IncomingRequests` ownership through `isOrderParticipant` checks both, which is good. The longer-term fix is to standardize on snake_case for new writes.

### 7.6 Backend / API
- Good: token verification, admin dependency, constant-time cron secret, atomic model hot-swap, hard eligibility rules.
- Gaps: APP-11, APP-12, APP-13 and APP-18.

### 7.7 Notifications and Chat
- APP-01 (critical) and APP-15.
- FCM tokens are stored owner-only, which is good.
- Unread counters use `FieldValue.increment`, which is good.

---

## 8. Security Audit Summary

| ID | Severity | Status | Rule or file | One-line fix |
|---|---|---|---|---|
| APP-01 | CRITICAL | Verified (emulator) | `chats` update/read | Only existing participants; `participants` fixed after create |
| APP-02 | HIGH | Verified (emulator) | `Broker`/`Driver`/`DriverNetwork` stats allow-list | Server-side aggregation, or review-bound validation |
| APP-03 | HIGH | Verified (emulator) | `Broker`/`Driver` owner update | Deny `status`, `isVerified`, `verification_status` to owners |
| APP-04 | HIGH | Verified (emulator) | `Orders` + mirrors update | Freeze money fields; transition map; role per transition |
| APP-05 | HIGH | Verified (emulator) | `Orders`/`IncomingRequests`/`ReceivedOffers`/`DriverOffers` create | Require caller identity and pending state |
| APP-06 | HIGH | Verified (emulator) | `User`/`Driver`/`Broker`/`DriverNetwork` read | Owner, counterparty or admin; split public profile |
| APP-11 | MEDIUM | Verified (code) | `ml/api/auth.py`, `Dockerfile` | Default to production; fail closed |
| APP-12 | MEDIUM | Verified (code) | `ml/api/main.py` | Restrict CORS, generic errors, rate limit |
| APP-14 | MEDIUM | Verified (emulator) | `AppData` | Increment-by-one only |
| APP-15 | MEDIUM | Verified (emulator) | `Notifications` create | Counterparty check |
| APP-16 | MEDIUM | Verified (emulator) | `Reviews` create | One per order per reviewer; completed only |
| APP-10 | MEDIUM | Code + docs | Storage | Blaze, or avoid Storage |
| — | INFO | Verified | Secrets | See below |
| — | INFO | Verified (emulator) | Controls | A user cannot change their own `role`; nobody can write the ML registry |

**Secrets** (values not printed):
- No service-account keys, `.env` files or private keys are tracked or present in Git history (`git log --all` checked).
- `TruckLinkAiOrignal/android/app/google-services.json` and the Firebase web config are **public client configuration by design**, not secrets.
- `admin_panel/.env.local` and `TruckLinkAiOrignal/.env.local` exist locally, are git-ignored, and contain Firebase web config plus a short-lived `VERCEL_OIDC_TOKEN`.
- Server credentials (`FIREBASE_CREDENTIALS_JSON`, `ML_CRON_SECRET`) are expected as Render and GitHub secrets (`sync: false`). That is correct.

**Was the AI service manipulable?**
- **Directly: no.** `/recommend` takes only shipment parameters. Broker IDs and features are read on the server from Firestore. The client cannot submit fabricated broker features.
- **Indirectly: yes**, through APP-02 and APP-05: forged Firestore statistics and fake completed orders flow into both inference and future training.

---

## 9. Performance and Scalability

| Area | Now | 100 users | 1,000 | 10,000 | 100,000 |
|---|---|---|---|---|---|
| Driver GPS writes (APP-07) | 2-s writes to 2–3 docs | **Exceeds Spark daily writes** with a handful of online drivers | Blaze cost dominated by GPS | Needs a presence redesign | Same |
| GPS listener reads | One read per change per listener | Exceeds 50k reads/day quickly | High read cost | — | — |
| `/recommend` reads (APP-13) | Full scan of brokers and drivers per call | Fine | Slow (seconds); read-heavy | Needs caching or indexing | Needs a precomputed candidate index |
| Rule `get()` calls | `isOrderParticipant` costs 1 extra read per evaluation | Fine | Adds up on list queries | — | — |
| Admin dashboard | Collection scans with client-side aggregation (`firestoreService.ts`) | Fine | Slow | Needs stored aggregates | — |
| Render free (APP-19) | Spin-down, 750 h/month | Cold starts | One instance at most; queueing | Needs a paid or always-on host | — |

**Free improvements:**
- GPS throttling (APP-07)
- recommender caching (APP-13)
- stored aggregate documents for admin statistics
- `limit()` + pagination on history lists (Shipper orders, Broker orders, chat inbox)
- Flutter: keep `IndexedStack` for tabs (the Shipper nav still rebuilds pages and re-runs `initState`). This is mitigated by the profile cache added in Task 5.

---

## 10. Dependency and Configuration Audit

| Item | Evidence | Risk | Action |
|---|---|---|---|
| `npm audit` (Admin Panel, production deps): **1 critical** (`websocket-driver` DoS), **6 high** (`@grpc/grpc-js` via `@firebase/firestore`; `re2js` quadratic DoS; `react-router` open redirect; plus the parent packages), **1 moderate** | Run output | The Admin Panel is a browser SPA, so the DoS advisories in Node-side packages have limited impact. The `react-router` open redirect is the most relevant. | `npm audit fix`; check that `react-router-dom` is on the patched 6.x release; rebuild |
| `functions/package.json` (two copies): `firebase-functions` 5 vs 6 | Files | Inconsistent; nothing deployed | Delete them or consolidate (APP-09) |
| `requirements.txt` (root, used by Render) vs `ml/requirements.txt` | Both present | Can drift apart | Keep one source of truth |
| Model trained with Python 3.13 / sklearn 1.6.1; Render runs Python 3.11.9 with `scikit-learn>=1.5,<1.7` | `model_metadata.json`, `render.yaml` | A sklearn minor-version difference can break unpickling | Pin `scikit-learn==1.6.1` exactly |
| `render.yaml` `TOP_K_RECOMMENDATIONS: "1"`, and the code clamps `min(1, …)` | Files | Conflicts with the top-3 requirement | Report 2, ML-04 |
| `Dockerfile` has no `ENVIRONMENT` | File | Auth bypass if used (APP-11) | Add `ENV ENVIRONMENT=production` |
| `.gitignore` | Covers `.env*`, service accounts, `backups/`, model versions | Good | — |
| Flutter `firebase_storage: ^12.4.10` | `pubspec.yaml:58` | Needs Blaze (APP-10) | Decide on the plan |

---

## 11. Recommended Fix Plan

**Phase 1: security rules (no paid services, about 1–2 days, test with the emulator).** Fixes APP-01, APP-03, APP-05, APP-06, APP-02 (rules-only minimum), APP-04, APP-14, APP-15 and APP-16.
- Extend the emulator suite already created for `db860bd`, with one test per attack above.
- Deploy only with `firebase deploy --only firestore:rules`, after the app's normal flows pass.

**Phase 2: cost and reliability.**
- APP-07: GPS throttling.
- APP-08: fix the workflow.
- APP-11 and APP-12: API hardening.
- APP-18: turn off retraining on Render.
- APP-13: caching.
- APP-17: order IDs.
- APP-19: cold start.
- APP-21: `npm audit fix`.

**Phase 3: platform decisions.**
- APP-09: move callables to FastAPI.
- APP-10: Storage on Blaze, or no Storage.
- APP-02 full fix: server-side aggregates through FastAPI.

**Phase 4: hygiene.** APP-20, APP-22 through APP-28.

**Keep as they are:**
- the transaction-based cancellation and assignment
- `db860bd`'s rules
- admin authorization design
- the ML collection lockdown
- the eligibility filter
- the versioned model registry
- the theme and layout work

---

*Combined priority table and P1/P2/P3 lists: see the end of Report 2 (`audit/REPORT_2_AI_RECOMMENDATION_AUDIT.md`).*
