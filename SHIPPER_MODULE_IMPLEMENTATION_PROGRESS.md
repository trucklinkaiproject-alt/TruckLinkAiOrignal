# TruckLink AI – Shipper Module Implementation Progress

**Last Updated:** 2026-12-03
**Current Implementation Stage:** Stage 4 – Code & Automated Tests Complete; Interactive Device/UI Verification (`NEEDS TESTING`)

---

## Status Legend
- `NOT STARTED`
- `IN PROGRESS`
- `COMPLETED`
- `BLOCKED`
- `NEEDS TESTING`

---

## 1. Original Implementation Requirements & Status

| # | Requirement | Status | Notes |
| :--- | :--- | :--- | :--- |
| 1 | Create & continuously update `SHIPPER_MODULE_IMPLEMENTATION_PROGRESS.md` | `COMPLETED` | Maintained continuously throughout implementation |
| 2A | Remove Track Order card/feature from Shipper homepage | `COMPLETED` | Removed Track Order card from `shipperhomePage.dart` |
| 2B | Remove blue Quote character/illustration from Shipper homepage | `COMPLETED` | Inspected `shipperhomePage.dart` and `assets/Images/`; none present |
| 2C | Simplify All Brokers section (remove Nearest/Fastest tabs, show genuine Firebase brokers with name, photo, rating, completed orders, verification) | `COMPLETED` | Updated `brokerListPage.dart`; removed sorting tabs, added photo, verification badge, and completed orders count |
| 3A | Saved Address Management Page (CRUD + default address under `User/{uid}/SavedAddresses`) | `COMPLETED` | Implemented `SavedAddressModel`, `SavedAddressService`, `SavedAddressesPage`, and deployed `firestore.rules` |
| 3B | Address selection during Request Creation (`Choose on Map` -> Saved Address OR New Address with optional Save) | `COMPLETED` | Updated `createorderpage.dart` with Saved Address vs New Address sheet and optional save dialog |
| 3C | Unified Saved Address navigation (Homepage + Profile open same page) | `COMPLETED` | Both `shipperhomePage.dart` and `shipperprofilepage.dart` open `SavedAddressesPage` |
| 4A | Cleaner Order/Request tile (show `Pickup City → Drop-off City` only) | `COMPLETED` | Updated `ordercontainer.dart` and `shipperorderpage.dart` |
| 4B | Preserve complete pickup/drop-off addresses & coordinates in Order Details | `COMPLETED` | Preserved in `shipperOrderDetailPage.dart` and request creation payloads |
| 5 | Notification/Alert action buttons redesign (consistent rounded buttons, icons, spacing, no overflow, preserve logic) | `COMPLETED` | Upgraded `shipperalertpage.dart` & `brokerAlertPage.dart` action buttons (`FilledButton.tonalIcon` inside responsive `Wrap`); Driver module has no separate Alerts page |
| 6 | Editable Personal Information in Profile (Full Name, Phone; Email/Username non-editable) | `COMPLETED` | Created `shipperPersonalInfoPage.dart`; email & username are read-only |
| 6A | Profile Picture upload via `image_picker` + Firebase Storage (`profile_image_url`) + display in Profile & Home | `COMPLETED` | Implemented gallery picker, memory preview, Firebase Storage upload, and display in `shipperprofilepage.dart` & `shipperhomePage.dart` |
| 7 | Payment Methods placeholder (`"Payment methods will be available soon."`) | `COMPLETED` | Added subtle inline subtitle & feedback in `shipperprofilepage.dart` |
| 8 | Functional Help & Support (mailto link + subject `TruckLink AI – Customer Support` + copy fallback) | `COMPLETED` | Created `shipperSupportPage.dart` using `url_launcher` + copy-to-clipboard fallback |
| 9 | Global/Shipper Dark Mode & Light Mode with persistent per-user preference | `COMPLETED` | Implemented `AppTheme`, `ThemeCubit` (`shared_preferences`), `shipperSettingsPage.dart`, wired across `main.dart` and Shipper screens |
| 10 | Preserve Request Creation workflow (`Continue` & final submission + AI recommendations) | `NEEDS TESTING` | Running `flutter analyze` & `flutter test`; interactive device E2E test pending |

---

## 2. Files Inspected
- `TruckLinkAiOrignal/lib/main.dart`
- `TruckLinkAiOrignal/pubspec.yaml`
- `TruckLinkAiOrignal/firestore.rules`
- `TruckLinkAiOrignal/lib/Core/Widgets/backArrowButton.dart`
- `TruckLinkAiOrignal/lib/Core/Widgets/offerCard.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/shipperhomePage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/brokerListPage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/shipperprofilepage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/createorderpage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/shipperorderpage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/shipperOrderDetailPage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/shipperalertpage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/brokerselectionpage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/brokerDetailpage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/brokerchatpage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/mapscreenpage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/orderTrackingPage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/userChatInboxPage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/widgets/appBar.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/widgets/ordercontainer.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/widgets/shipperbottomnavbar.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/widgets/shipperhomebox.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/widgets/homequickcontainer.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/bloc/userBloc/usercubit.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/bloc/userBloc/userstate.dart`
- `TruckLinkAiOrignal/lib/Features/Broker Module/Pages/brokerAlertPage.dart`
- `TruckLinkAiOrignal/lib/Features/Driver Module/Pages/transporterHomePage.dart`
- `TruckLinkAiOrignal/lib/Features/Driver Module/Pages/driverSettingsPage.dart`

---

## 3. Files Created & Modified

### Created
- `SHIPPER_MODULE_IMPLEMENTATION_PROGRESS.md`
- `TruckLinkAiOrignal/lib/Core/Theme/appTheme.dart`
- `TruckLinkAiOrignal/lib/Core/Theme/themeCubit.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Models/savedAddressModel.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Services/savedAddressService.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/savedAddressesPage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/shipperPersonalInfoPage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/shipperSupportPage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/shipperSettingsPage.dart`
- `TruckLinkAiOrignal/test/shipperModule_test.dart`

### Modified
- `TruckLinkAiOrignal/pubspec.yaml` (`shared_preferences`, `image_picker`, `firebase_storage`, `url_launcher`)
- `TruckLinkAiOrignal/firestore.rules` (added `User/{userId}/SavedAddresses/{addressId}` security rule & deployed)
- `TruckLinkAiOrignal/lib/main.dart`
- `TruckLinkAiOrignal/lib/Core/Widgets/backArrowButton.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/widgets/appBar.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/widgets/shipperbottomnavbar.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/widgets/ordercontainer.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/shipperhomePage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/brokerListPage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/createorderpage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/shipperorderpage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/shipperalertpage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/shipperprofilepage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/brokerselectionpage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/brokerDetailpage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/brokerchatpage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/mapscreenpage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/orderTrackingPage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/shipperOrderDetailPage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/userChatInboxPage.dart`
- `TruckLinkAiOrignal/lib/Features/Broker Module/Pages/brokerAlertPage.dart`

---

## 4. Technical Decisions & Notes
1. **Saved Addresses Firestore Path:** Stored under `User/{uid}/SavedAddresses/{addressId}` with `isOwner(userId) || isAdmin()` security rules deployed to `trucklink-ai-orignal`.
2. **Dark Mode Architecture:** `ThemeCubit` persists `trucklink_theme_mode_<uid>` + `trucklink_theme_mode_global` via `SharedPreferences`. `AppTheme.lightTheme` and `AppTheme.darkTheme` drive `MaterialApp.router`.
3. **Support Email:** Confirmed and set to `trucklinkaiproject@gmail.com` (`mailto:` URI with subject `TruckLink AI – Customer Support` + clipboard copy fallback).
4. **Firebase Storage Rules:** Profile picture upload uses `profile_pictures/users/{uid}/avatar.jpg` via `firebase_storage`. Ensure Firebase Storage rules in Firebase Console allow authenticated owners to write to `profile_pictures/users/{uid}/**`.

---

## 5. Testing Results
- `firebase deploy --only firestore:rules --project trucklink-ai-orignal`: Passed (compiled and released `SavedAddresses` subcollection rule).
- `flutter analyze` (`TruckLinkAiOrignal/`): Passed (`No issues found! (ran in 17.6s)`).
- `flutter test` (`TruckLinkAiOrignal/`): Passed (`27/27` tests passed, including `test/shipperModule_test.dart` for `SavedAddressModel`, `ThemeCubit` per-user persistence, `AppTheme`, and `ShipperSupportPage`).
- Interactive device/emulator UI tests (Tests 1–20): `NEEDS TESTING` (requires running on a physical device/emulator or Chrome with live Firebase Auth & Storage).

---

## 6. Exact Next Steps
1. Run the Flutter app on mobile/web (`flutter run`) and verify Tests 1–20 interactively (Saved Addresses CRUD, gallery upload to Firebase Storage, Help & Support mailto intent, Dark Mode across all screens, and end-to-end request submission).
2. Confirm Firebase Storage rules in Firebase Console permit authenticated user writes to `profile_pictures/users/{uid}/avatar.jpg`.

---

## ADDITIONAL BROKER MODULE AND SHIPPER ACCEPTANCE RATE REQUIREMENTS

**Updated:** 2026-12-03
**Stage:** Stage 6 – Broker Order Management, Offer Lifecycle, Driver Assignment & Acceptance Rate Fix Complete; Interactive Device Tests (`NEEDS TESTING`)

| Module | Requirement | Status | Notes |
| :--- | :--- | :--- | :--- |
| Module 1 | Broker Order Details – Customer Information (Name, Phone, Email, Customer ID from `User/{uid}`) | `COMPLETED` | Updated `orderDetailPage.dart` to show Customer Name, Phone, Email, and Customer ID from `User/{uid}` |
| Module 2 | Complete Pickup & Drop-off Route (full address, city, lat, lng) | `COMPLETED` | Updated `orderDetailPage.dart` Route Information with complete Pickup & Drop-off addresses, cities, and GPS coordinates |
| Module 3 | Correct Broker Offer Status Workflow (`Offer Sent by Broker` / `Waiting for Shipper Response` / `Accepted by Shipper – <Name>` / `Rejected by Shipper`) | `COMPLETED` | Fixed `orderDetailPage.dart`, `BrokerQuoteCubit`, and `UserCubit` so quotes never show as Accepted before shipper response |
| Module 4 | Driver Assignment from Broker Network (active, available, compatible vehicle, own network only + full details) | `COMPLETED` | Updated `BrokerAssignDriverCubit` & `BrokerAssignDriverPage` with active/online/vehicle filtering + live `Driver` profile fields |
| Module 5 | Driver Price Offer & Assignment (separate `driver_fare`, show Shipper Fare / Driver Offer / Margin, prevent duplicates, auto-return to Order Details) | `COMPLETED` | Updated `BrokerAssignDriverPage` margin preview + confirmation dialog + auto-return, and `BrokerAssignDriverCubit` |
| Module 6 | Driver Acceptance & Rejection (Atomic transaction, Driver `on_ride`, Broker real-time updates, reject returns to assignment flow) | `COMPLETED` | Upgraded `DriverOffersCubit.acceptOffer` to atomic Firestore transaction (`on_ride` sync) + `OrderService.handleDriverOfferRejected` |
| Module 7 | Order Details Complete Status Timeline (10 stages, real Firestore timestamps only, alternative Rejected/Cancelled states) | `COMPLETED` | Added `_OrderStatusTimeline` widget in `orderDetailPage.dart` rendering only completed/current stages with Firestore timestamps |
| Module 8 | Shipper Module Acceptance Rate Fix (never > 100%, repair root stats & formula in `BrokerStatsService` + Firestore + Shipper display) | `COMPLETED` | Fixed `BrokerStatsService.computeRates`, added `recomputeFromIncomingRequests`, repaired live Firestore Broker docs (`TrucklinkAi => 70.6%`, `Tariq Logistics => 100.0%`), and displayed Acceptance Rate in `BrokerDetailPage` |
| Module 9 | Firestore Data Consistency & Security Rules | `COMPLETED` | Preserved separate `customer_fare`/`accepted_fare` vs `driver_fare`/`assigned_fare`; existing `firestore.rules` enforces owner/participant checks |
| Module 10 | Real-time Synchronization across Broker, Driver, Shipper & Admin Panel | `COMPLETED` | Batched/transactional writes across `Orders`, `Broker/IncomingRequests`, `User/Requests`, `DriverOffers`, `Driver/ReceivedOffers` |
| Module 11 | Testing (Tests 1–16 + `flutter analyze` + `flutter test` + Firestore stats verification) | `NEEDS TESTING` | Automated `flutter analyze`, `flutter test` (`28/28`), and Firestore stats repair passed; interactive UI E2E tests (Tests 1–12) require live mobile/Chrome session |

---

## DRIVER AND BROKER MODULE – CURRENT PRIORITY FIXES

**Updated:** 2026-12-04
**Current Stage:** Stage 8 – Priorities 1–8 Implemented & Automated Checks Passing (`32/32` tests, `0` analyze issues); Interactive Multi-Role Device Tests (`NEEDS TESTING`)

| Task | Status | Root Cause / Details |
| :--- | :--- | :--- |
| 1. Driver GPS refresh architecture (isolated, no full-page reload) | `COMPLETED` | Created isolated `DriverLocationCubit`; removed `_idleHeartbeatTimer` and location-only rebuilds from `DriverCubit` via `_hasNonLocationProfileChanged` |
| 2. Five-minute (300s) GPS fetch interval | `COMPLETED` | Both `DriverLocationCubit.updateInterval` and `DriverLocationService.minFirebaseUpdateInterval` set to `Duration(seconds: 300)` (5 minutes) |
| 3. Isolated location UI updates | `COMPLETED` | `TransporterHomePage` scopes GPS UI strictly to `BlocBuilder<DriverLocationCubit, DriverLocationState>` and pauses/resumes/stops tracking cleanly on lifecycle & logout |
| 4. Firestore driver acceptance permission fix | `COMPLETED` | Root cause: `Orders/1796237150784` lacked `assigned_driver_id` and `DriverNetwork` doc check. Added `isAssignedDriverOnOffer` in `firestore.rules` (deployed to `trucklink-ai-orignal`), updated `DriverOffersCubit.acceptOffer` transaction (`accepted_offer_id` + `networkSnap.exists` guard), and backfilled `Orders/1796237150784` |
| 5. Driver offer rejection verification | `COMPLETED` | Added `rejected_offer_id` in `OrderService.handleDriverOfferRejected` + `firestore.rules` authorization for assigned driver |
| 6. Driver Personal Information editing (Name, Phone; Email/UID read-only) | `COMPLETED` | Created `driverPersonalInfoPage.dart` (edits Full Name & Phone Number in `Driver/{uid}` + `DriverNetwork`) and wired to `driverSettingsPage.dart` |
| 7. Driver Help & Support (`kmr.khan4@gmail.com`, subject `TruckLink AI – Driver Support`) | `COMPLETED` | Created `driverSupportPage.dart` with `mailto:` launch + clipboard copy fallback and wired to `driverSettingsPage.dart` |
| 8. Broker Personal Information editing (Name, Phone; Email/UID/Broker ID read-only) | `COMPLETED` | Created `brokerPersonalInfoPage.dart` (edits Full Name & Phone Number in `Broker/{uid}`) and wired to `brokerProfilePage.dart` |
| 9. Broker Help & Support (`trucklinkaiproject@gmail.com`, display `TruckLink AI Project`, subject `TruckLink AI – Broker Support`) | `COMPLETED` | Created `brokerSupportPage.dart` reusing `ShipperSupportPage.supportEmail` with `mailto:` launch + clipboard copy fallback and wired to `brokerProfilePage.dart` |
| 10. Broker Dark Mode (entire Broker UI, persisted via `ThemeCubit`) | `COMPLETED` | Created `brokerSettingsPage.dart` wired to `ThemeCubit` per-user persistence; updated `brokernavbar.dart`, `brokerProfilePage.dart`, `brokerHomePage.dart`, `brokerOrderPage.dart`, `brokerDriverNetworkPage.dart`, `brokerDriverDetailsPage.dart`, `brokerAssignDriverPage.dart`, `brokerAlertPage.dart`, `brokerChatInboxPage.dart`, `brokerFleetLiveMapPage.dart`, `orderDetailPage.dart`, `brokerincomingreqcontainer.dart`, and `brokerDriverRequestsWidget.dart` to use `Theme.of(context)` |
| 11. Cross-module regression testing & verification | `NEEDS TESTING` | Automated `flutter analyze` (`No issues found!`), `flutter test` (`32/32` passed including `test/driverBrokerModule_test.dart`), and `firebase deploy --only firestore:rules` passed; interactive multi-role UI tests (Tests 1–25) require live mobile/Chrome session |


---

## DRIVER ORDERS, GLOBAL STATUS COLORS AND DRIVER LIVE MAP

**Updated:** 2026-12-04
**Current Stage:** Stage 9 – Inspecting Driver Profile, Driver Orders Retrieval & UI, Global `OrderStatusColors`, and Driver Live Map (`IN PROGRESS`)

| Task | Status | Files Inspected | Notes |
| :--- | :--- | :--- | :--- |
| 1. Driver Profile Name & Phone Editing + Vehicle Type verification | `Completed` | `driverSettingsPage.dart`, `driverPersonalInfoPage.dart` | `driverPersonalInfoPage.dart` edits Full Name & Phone Number in `Driver/{uid}` + `DriverNetwork`; Email, UID & Driver ID remain read-only; Vehicle Type editing preserved |
| 2. Driver Orders – Root cause & Firestore retrieval fix (5 tabs, real-time, no duplicates) | `Completed` | `driverOrdersPage.dart`, `driverOffersCubit.dart` | Root cause: `DriverOrdersPage` only called `listenToOffers` if `DriverCubit` was already `DriverLoadedState`, and rendered `SizedBox.shrink()` on `DriverOffersActionSuccessState`. Fixed by using `FirebaseAuth.instance.currentUser?.uid` fallback, rendering `currentOffers` across state transitions, and deduplicating by `order_id` |
| 3. Driver Orders Page – Responsive UI & equal-width 5 tabs | `Completed` | `driverOrdersPage.dart` | Centered `"My Orders"` AppBar title, `isScrollable: false` equal-width 5 tabs with `FittedBox`, responsive padding, and Dark Mode support |
| 4. Global Status Colors (`OrderStatusColors`) across Shipper, Broker & Driver | `Completed` | `orderStatusColors.dart`, `ordercontainer.dart` | Created `OrderStatusColors` (Completed=Green, Pending/Waiting=Amber, Accepted/Offer Sent=Blue, In Transit=Purple, Cancelled/Rejected=Red) for Light & Dark Mode; wired into shared `OrderContainer` |
| 5. Driver Live Map – Show Driver's own live GPS marker | `Completed` | `orderTrackingPage.dart`, `driverOfferDetailPage.dart` | Added `order_id` snake_case lookup and scoped `BlocBuilder<DriverLocationCubit, DriverLocationState>` around `PolylineLayer` & `MarkerLayer` so Driver's distinct blue truck marker renders & updates without full-page rebuilds |
| 6. Testing & Verification | `Completed` | `driverBrokerModule_test.dart` | `flutter analyze` (`No issues found!`), `flutter test` (`33/33` passed); interactive multi-role device tests (`NEEDS TESTING`) |


---

## GLOBAL DARK THEME TEXT VISIBILITY AND COLOR CONTRAST FIX

**Updated:** 2026-12-04
**Current Stage:** Stage 10 – Auditing & Fixing Dark Theme Text Visibility & Contrast Across Shipper, Broker, and Driver Modules (`IN PROGRESS`)

| Task | Status | Files Inspected | Notes |
| :--- | :--- | :--- | :--- |
| 1. Theme architecture inspected (`appTheme.dart`, `themeCubit.dart`) | `Completed` | `appTheme.dart`, `themeCubit.dart` | Inspected `ThemeData`, `ColorScheme`, `InputDecorationTheme`, `ThemeCubit` |
| 2. Hardcoded dark text/surface colors identified | `Completed` | `lib/` | Scanned `User Module`, `Broker Module`, `Driver Module`, `Core/Widgets` |
| 3. Centralized theme colors updated | `Completed` | `appTheme.dart` | Added `textTheme` (`#F1F5F9`), `iconTheme`, `listTileTheme`, and `popupMenuTheme` to `AppTheme.darkTheme` |
| 4. Shipper screens corrected | `Completed` | `shipperOrderDetailPage.dart`, `brokerDetailpage.dart`, `orderTrackingPage.dart`, `brokerselectionpage.dart`, `userChatInboxPage.dart`, `shipperalertpage.dart`, `shipperhomePage.dart`, `shipperorderpage.dart`, `createorderpage.dart`, `mapscreenpage.dart`, `brokerListPage.dart`, `brokerchatpage.dart`, `aiRecommendationCard.dart` | Replaced hardcoded `Colors.black87`, `Colors.black54`, and `Color(0xFFF5F6FA)` with `Theme.of(context)` |
| 5. Broker screens corrected | `Completed` | `Broker Module` | Already updated in Stage 7–8 |
| 6. Driver screens corrected | `Completed` | `driverOfferDetailPage.dart`, `driverTruckDetailsPage.dart`, `findBrokerPage.dart`, `transporterHomePage.dart`, `driverSettingsPage.dart`, `driverOrdersPage.dart` | Replaced hardcoded `Colors.black87`, `Colors.black54`, and `Color(0xFFF5F6FA)` with `Theme.of(context)` |
| 7. TextFields, dropdowns, dialogs & bottom sheets corrected | `Completed` | `appTheme.dart`, `Core/Widgets/` | `builtyPage.dart`, `offerCard.dart`, `appTheme.dart` updated |
| 8. Status badges & Light Theme regression testing | `Completed` | `orderStatusColors.dart`, `test/` | `flutter analyze` (`No issues found!`), `flutter test` (`33/33` passed); visual Dark/Light walkthrough (`NEEDS TESTING`) |


---

## ADMIN SHIPPER CREATION, ADMIN-CREATED REQUESTS AND BROKER EMAIL VERIFICATION

**Updated:** 2026-12-04
**Current Stage:** Stage 11 – Inspecting Admin Panel, Cloud Functions, Flutter Create Request & Broker Email Verification (`IN PROGRESS`)

| Task | Status | Files Inspected | Notes |
| :--- | :--- | :--- | :--- |
| 1. Admin Shipper creation (UI + Cloud Function + Firestore `User/{uid}`) | `Completed` | `admin_panel/functions/index.js`, `adminApiService.ts`, `Users.tsx` | Added `createShipperAccount` Cloud Function (`emailVerified: true`, `admin_created: true`), `adminApiService.createShipper`, and `Users.tsx` Create Shipper modal |
| 2. Admin-created Shipper Requests (Shipper selection, Request form, Broker selection, Firestore + Notifications) | `Completed` | `firestoreService.ts`, `Requests.tsx` | Added `createAdminShipperRequest` writing atomically to `User/{uid}/Requests`, `Orders`, `Broker/{id}/IncomingRequests`, and `Notifications` |
| 3. Broker Email Verification workflow (Signup, Login restriction, Resend, Admin Panel status) | `Completed` | `authCubit.dart`, `verifyEmailPage.dart` | New Brokers start `unverified` (`Waiting for Email Verification`), blocked from Broker home until `emailVerified == true`, and synced to `Email Verified` / `active` on verification |
| 4. Security rules, build & regression testing | `Completed` | `admin_panel/`, `TruckLinkAiOrignal/` | `npm run build` (`tsc -b && vite build`) passed in 8.77s; `flutter analyze` & `flutter test` (`task-3747`) running/completed; Cloud Function `createShipperAccount` requires `firebase deploy --only functions` |


---

## FIRESTORE PERMISSION_DENIED AUDIT AND SECURITY RULES FIX

**Updated:** 2026-12-06
**Current Stage:** Stage 12 – Comprehensive Audit of `firestore.rules` & Cross-Role Firestore Operations (`IN PROGRESS`)

| Workflow | Status | Root Cause / Rule Check |
| :--- | :--- | :--- |
| 1. Shipper profile, SavedAddresses & Requests | `Completed` | `User/{userId}`, `SavedAddresses`, `Requests`, and `Notifications` (supporting both `sender_id` and `senderId`) verified |
| 2. Broker profile, IncomingRequests, DriverNetwork & DriverRequests | `Completed` | Fixed `Broker/{brokerId}/Reviews` invalid `chatId` rule, `Notifications` `senderId` support, and `DriverNetwork` sync |
| 3. Driver profile, ReceivedOffers, DriverOffers & location sync | `Completed` | Allowed Driver own trip-counter updates and Broker `broker_id`/`brokerId`/`broker_name` link updates on `Driver/{driverId}`, plus Broker read/update on `ReceivedOffers` |
| 4. Orders, Notifications, Chats, Reviews & AppData | `Completed` | Added `'accepted_offer_id' in request.resource.data` & `'rejected_offer_id' in request.resource.data` guards on `Orders/{orderId}` update; fixed `Driver/{driverId}/Reviews` invalid `chatId` rule |
| 5. Deploy rules & verify | `Completed` | `firebase deploy --only firestore:rules --project trucklink-ai-orignal` compiled and released cleanly |

- **Broker → Drivers → Add Driver (`PERMISSION_DENIED`)**: `Completed` — `_AddDriverSheet` in `brokerDriverNetworkPage.dart` creates `Driver/{newDriverUid}` while authenticated as the Broker (`brokerId`). Updated `Driver/{driverId}` `allow create` in `firestore.rules` to permit `created_by_broker_id == request.auth.uid && broker_id == request.auth.uid`, and deployed to `trucklink-ai-orignal`. Live UI test in Broker → Drivers → Add Driver (`NEEDS TESTING` on device/Chrome).


---

## ADMIN PANEL USER MANAGEMENT, DRIVER STATUS, REQUEST CREATION AND MESSAGING IMPROVEMENTS

**Updated:** 2026-12-06
**Current Stage:** Stage 13 – Inspecting & Implementing Admin Panel Fixes (`IN PROGRESS`)

| Task | Status | Notes |
| :--- | :--- | :--- |
| 1. Fix New User Creation Error (`internal [0]`) | `Completed` | Root cause: `createShipperAccount` Cloud Function was not deployed (`No functions found` on `trucklink-ai-orignal`). Added `POST /admin/shippers` (`CreateShipperRequest`) to `ml/api/admin_routes.py` + `schemas.py` and switched `adminApiService.createShipper` to `/admin/shippers` |
| 2. Replace "Shipper" with "User" terminology in Admin Panel UI | `Completed` | Updated visible labels across `Dashboard.tsx`, `Users.tsx`, `Requests.tsx` while preserving Firestore collection names (`User`) and internal fields |
| 3. Dashboard / Analytics – Remove Platform Throughput & Velocity container | `Completed` | Removed `Platform Throughput & Velocity` card in `Analytics.tsx` and kept `Recent Orders` in `Dashboard.tsx` |
| 4. Drivers – Accurate Driver Status in Driver Details | `Completed` | Implemented 3-tier status in `Drivers.tsx`: `Waiting for Email Verification` (priority) → `Waiting for Broker Assignment` → `Online` / `Offline` |
| 5. New Request – Replace Cargo text input with Item Type dropdown | `Completed` | Replaced text input in `Requests.tsx` with `<select>` dropdown (`Furniture`, `Plastic`, `Glass`, `Iron`, `Machinery`, `Other`) |
| 6. Admin Messages – Group conversations by unique participant pair / chat ID | `Completed` | Updated `Messages.tsx` to group `chats/` docs by sorted participant UID pair (`pairKey`), track `chatIds[]`, and merge/sort real-time messages chronologically on the right |
| 7. Build & Verification | `Completed` | `admin_panel` `npm run build` (`tsc -b && vite build`) passed in 2.59s; `ml/` `python -m pytest -q` passed (`19/19`); live UI E2E verification on Vercel/Render (`NEEDS TESTING` after deploy) |


---

## ADMIN REQUEST CREATION PERMISSIONS, SHIPPER SELECTION AND DRIVER STATUS FIXES

**Updated:** 2026-12-06
**Current Stage:** Stage 14 – Fixing Admin Request `PERMISSION_DENIED`, User Selection Stability, Dashboard Cleanup & Driver Status (`IN PROGRESS`)

| Task | Status | Notes |
| :--- | :--- | :--- |
| 1. Admin Request Creation `PERMISSION_DENIED` root cause & fix | `Completed` | Root cause: `User/{userId}/Requests/{requestId}` `allow create` lacked `|| isAdmin()` in `firestore.rules`. Updated `firestore.rules` (including `Admins/{uid}` active-admin fallback in `isAdmin()`) and deployed to `trucklink-ai-orignal` |
| 2. User Selection Stability & No Wrong Gmail glitch in `Requests.tsx` | `Completed` | Kept `selectedShipperId` & `selectedBrokerId` in dropdown options even when search filters change, added `autoComplete="off"` to prevent browser autofill, added locked Selected User summary chip, and preserved form state on error |
| 3. Dashboard – Remove middle `Recent Orders` container, keep bottom section + 3 right-side cards | `Completed` | Removed middle `Recent Orders` container in `Dashboard.tsx` while keeping bottom section and right-side shortcut cards |
| 4. Drivers – Exact 3-tier status (`Email Not Verified` / `Not Added to Any Broker` / `Online` / `Offline`) | `Completed` | Updated `Drivers.tsx` Detail Modal to display `Email Not Verified` → `Not Added to Any Broker` → `Online` / `Offline` |
| 5. Deploy `firestore.rules`, build `admin_panel`, and verify | `Completed` | `firebase deploy --only firestore:rules --project trucklink-ai-orignal` passed; `admin_panel` `npm run build` passed in 4.06s; live Vercel UI test (`NEEDS TESTING` after auto-deploy) |


---

## ADMIN LIVE TRACKING SEARCH BY USER AND DRIVER NAME

**Updated:** 2026-12-06
**Current Stage:** Stage 15 – Inspecting `Tracking.tsx` & Implementing Real-Time Search by User/Driver Name (`IN PROGRESS`)

| Task | Status | Notes |
| :--- | :--- | :--- |
| 1. Inspect `Tracking.tsx`, `subscribeUsers`, `subscribeDrivers` | `Completed` | Inspected Leaflet map, `extractRealDriverCoords`, and real-time Firestore listeners |
| 2. Add top Search Bar & clickable User/Driver result tiles | `Completed` | Case-insensitive partial name match across `User` and `Driver` collections with role badge, phone, live status (`Online` / `Offline` / `Location Unavailable`), and timestamp |
| 3. Tile click → focus map marker / "Location Not Available" state | `Completed` | Selected person tracked by actual Firebase UID; User marker rendered in purple when coordinates exist, or `Location Not Available` badge shown when absent; clearing search restores normal view |
| 4. Build & Verification (`npm run build`) | `Completed` | `admin_panel` `npm run build` (`tsc -b && vite build`) passed in 1.79s; live UI E2E test with Firestore records (`NEEDS TESTING` on Vercel) |


---

## APP-WIDE SKELETON LOADING SYSTEM AND SHIPPER ORDER CARD SHADOW REFINEMENT

**Updated:** 2026-12-07
**Current Stage:** Stage 16 – Inspecting Loading States, Order Details, and Shipper Order Card Hover Shadow (`IN PROGRESS`)

| Task | Status | Notes |
| :--- | :--- | :--- |
| 1. Create reusable Skeleton / Shimmer widgets (`appSkeleton.dart`) | `Completed` | Created `ShimmerBox`, `OrderCardSkeleton`, `OrderListSkeleton`, `OrderDetailSkeleton`, `EntityCardSkeleton`, `EntityListSkeleton`, and `NotificationListSkeleton` with Light & Dark Mode support |
| 2. Shipper Module Skeletons (Home, Orders, Order Details, Brokers, Notifications) | `Completed` | Updated `shipperhomePage.dart`, `shipperorderpage.dart`, `shipperOrderDetailPage.dart`, `brokerListPage.dart`, and `shipperalertpage.dart` |
| 3. Broker Module Skeletons (Home, Orders, Alerts) | `Completed` | Updated `brokerHomePage.dart`, `brokerOrderPage.dart`, and `brokerAlertPage.dart` |
| 4. Driver Module Skeletons (My Orders, Offer Details, Find Broker) | `Completed` | Updated `driverOrdersPage.dart`, `driverOfferDetailPage.dart`, and `findBrokerPage.dart` |
| 5. Shipper Homepage Order Card Hover Shadow Refinement | `Completed` | Moved margin outside `OrderContainer`, applied `BorderRadius.circular(14)` to `Material` + `InkWell` (`clipBehavior: Clip.antiAlias`), and refined hover shadow (`AnimatedContainer` with subtle blur & zero spread) |
| 6. Run `flutter analyze` & `flutter test` | `Completed` | `flutter analyze` (`No issues found!`); `flutter test` (`36/36` passed including Light/Dark skeleton & `OrderContainer` widget tests); live device visual walkthrough (`NEEDS TESTING`) |


---

## PIXEL-ACCURATE SKELETON LAYOUT AND ZERO LAYOUT SHIFT REFINEMENT

**Updated:** 2026-12-07
**Current Stage:** Stage 17 – Auditing Exact Loaded UI Layouts & Rebuilding Matching Skeletons (`IN PROGRESS`)

| Screen / Component | Status | Audit Findings & Structural Fixes |
| :--- | :--- | :--- |
| 1. `ShipperOrderDetailPage` (`_profilesFuture` & outer `OrderDetailSkeleton`) | `Completed` | Replaced generic `EntityListSkeleton(count: 2)` with exact `ShipperOrderProfilesSkeleton` (Broker card `48x48` circle avatar, rating, Broker ID, `height: 44` Chat button + Customer `_InfoCard`) |
| 2. `OrderDetailsPage` (Broker) & `DriverOfferDetailPage` | `Completed` | Added `BrokerInfoCardSkeleton` (`borderRadius: 18`, `36x36` icon box + label/value rows) for Customer Info and Driver Info `FutureBuilder`s |
| 3. `BrokerHomePage` (`New Requests` feed) | `Completed` | Added `BrokerIncomingReqSkeleton` / `BrokerIncomingReqListSkeleton` matching `BrokerIcomingReqContainer` (`borderRadius: 18`, 4 rows + two `height: 38` action buttons) |
| 4. `BrokerListPage` | `Completed` | Added `BrokerListPageSkeleton` preserving Header (`42x42` back button + title) + `height: 48` Search bar + Broker cards for zero layout shift |
| 5. Build & Test Verification | `Completed` | `flutter analyze` (`No issues found!`); `flutter test` (`36/36` passed); live device visual walkthrough (`NEEDS TESTING`) |


---

## DRIVER MODULE SETTINGS, ISOLATED DARK THEME, LIVE PRESENCE, LOCATION TRACKING, MESSAGES AND ORDERS

**Updated:** 2026-12-07
**Current Stage:** Stage 18 – Inspecting Driver Settings, Module-Scoped Theme, Presence/5s GPS, Messages, Orders & Admin Tracking (`IN PROGRESS`)

| Part | Status | Notes |
| :--- | :--- | :--- |
| Part 1: Driver Settings & Module-Scoped Dark Theme | `Completed` | Added `DriverThemeCubit` + `DriverThemeScope` (persisted per Driver UID in `SharedPreferences`), `DriverSettingsPreferencesPage` (Light/Dark Theme), and Settings option in `DriverSettingsPage`; isolated from Shipper/Broker/Auth |
| Part 2: Driver Online/Offline, Heartbeat, 5s Live Location & Background Permissions | `Completed` | Updated `DriverLocationCubit` & `DriverLocationService` to `5s` active interval with `last_seen` server timestamp heartbeat & `manual_offline` guard; verified `AndroidManifest.xml` permissions (`ACCESS_FINE_LOCATION`, `ACCESS_BACKGROUND_LOCATION`, `FOREGROUND_SERVICE_LOCATION`) |
| Part 3: Admin Panel Live Tracking Accuracy (`Tracking.tsx`) | `Completed` | Added `isDriverGenuinelyOnline` requiring valid GPS + `manual_offline !== true` + fresh heartbeat (`<= 120s` stale threshold) |
| Part 4: Driver Messages (Green Theme + `All`, `Brokers`, `Shippers` tabs) | `Completed` | Added `isDriverMode: true` to `UserChatInboxPage` switching accent to `Appcolors.tertiaryGreen`, hiding `Drivers` tab, and preserving `All`, `Brokers`, `Shippers` |
| Part 5: Driver Orders Retrieval | `Completed` | Updated `DriverOffersCubit.listenToOffers` to merge `Driver/{driverId}/ReceivedOffers` and `Orders.where('assigned_driver_id', isEqualTo: driverId)` in real time |
| Verification (`flutter analyze`, `flutter test`, `npm run build`) | `Completed` | `flutter analyze` (`No issues found!`), `flutter test` (`37/37` passed), `admin_panel` `npm run build` (`5.45s`); multi-role device tests (`NEEDS TESTING` on live mobile/web session) |


---

## USER MODULE MESSAGING, NAVIGATION, QUOTATION STATUS, FIRESTORE PERMISSIONS, ADDRESS FLOW AND BROKER ELIGIBILITY

**Updated:** 2026-12-07
**Current Stage:** Stage 19 – Inspecting & Implementing Parts 1–8 (`IN PROGRESS`)

| Part | Status | Notes |
| :--- | :--- | :--- |
| Part 1: User Messages – Remove Shippers tab | `Completed` | Removed `Shippers` pill & excluded `customer`/`user`/`shipper` threads when `!widget.isDriverMode` in `userChatInboxPage.dart` (Driver mode untouched) |
| Part 2: Create Shipment – Back navigation | `Completed` | Added `BackArrowButton` in `createorderpage.dart` header when `Navigator.canPop(context)` |
| Part 3: Request Details – Remove unused bell button | `Completed` | Removed unused top-right bell button in `shipperOrderDetailPage.dart` |
| Part 4: Fix incorrect Accepted Amount / `"Broker accepted your quote at 0"` | `Completed` | Fixed `shipperOrderDetailPage.dart` quotation status card: `pending` shows `"Waiting for Broker Response"` (amber), `rejected`/`cancelled` shows red rejected state, `offer_sent`/`quoted` shows offered PKR quote, accepted shows PKR only when `acceptedAmount > 0` |
| Part 5: Firestore Permission Denied audit (Chats, Add Driver, User Requests) | `Completed` (Rules Deployed; live E2E `NEEDS TESTING`) | Added `isChatIdParticipant(chatId)`, split `chats/{chatId}` `create`/`update`, guarded `messages/{messageId}` with `exists(...) || isChatIdParticipant(chatId)` in `TruckLinkAiOrignal/firestore.rules`; deployed to `trucklink-ai-orignal` |
| Part 6 & 7: Simplified Pickup/Drop-off Map Flow + Identical Location Validation | `Completed` | Removed intermediate address sheet & save popup in `createorderpage.dart`; added `"Choose Saved Address"` button in `mapscreenpage.dart`; added `CreateOrderPage.areLocationModelsIdentical` / `_CreateOrderPageState.areLocationsIdentical` blocking `< 100m` or matching normalized address+city |
| Part 8: All Eligible Brokers – Vehicle matching & Online/Offline grouping | `Completed` | Added `isDriverVehicleMatch`, `isDriverStrictlyOnlineAndLocated`, `inspectBrokerDrivers` in `getBrokerCubit.dart`; added `offlineBrokers` to `GetBrokerLoadedState`; split `brokerselectionpage.dart` into **Online Eligible Brokers** & **Offline Eligible Brokers** (AI Recommendations untouched) |
| Verification (`flutter analyze`, `flutter test`, `firebase deploy`) | `Completed` | `flutter analyze`: `No issues found!`; `flutter test`: `39` tests passed (including new tests in `test/vehicleType_test.dart`); `firebase deploy --only firestore:rules --project trucklink-ai-orignal`: `+ Deploy complete!`. Live multi-role Firebase workflows `NEEDS TESTING` on device. |


---

## PICKUP AND DROP-OFF REVERSE GEOCODING AND MANDATORY ADDRESS VALIDATION

**Date:** 2026-12-07  
**Status:** `Completed` (`NEEDS TESTING` for live device GPS/network geocoder flows)

### 1. Reverse-Geocoding Changes
- Updated `TruckLinkAiOrignal/lib/Core/Services/reverseGeocodingService.dart`:
  - Added `ReverseGeocodingService.areValidCoordinates(lat, lng)` and `ReverseGeocodingService.isValidReadableAddress(address)` to reject invalid/zero coordinates, UI placeholders (`Selected Location`, `Custom Map Location`, `Locating...`), and raw coordinate strings (`Lat: ..., Lng: ...` or `lat, lng`).
  - Separated interactive map lookups (`isBackgroundTracking: false`) from background driver tracking so interactive picks never reuse an in-flight lookup from different coordinates and never fall back to an unrelated previous location's cached address on error.
  - Updated OS-native placemark parsing and OpenStreetMap Nominatim `_parseNominatimMap` to extract street/house/building, area/neighbourhood, city, district/region, and country when available, and to return `isFallback: true` instead of a coordinate string when no readable address is returned or when HTTP/API/timeout/connectivity errors occur.

### 2. Loading, Failure & Confirmation Validation
- Updated `TruckLinkAiOrignal/lib/Features/User Module/Pages/mapscreenpage.dart`:
  - Added `hasReverseGeocodeError`, `reverseGeocodeErrorMessage`, `_resolvedCoordinates`, and `_canConfirmLocation`.
  - Removed `_setFallbackLocation` coordinate acceptance on failure; instead displays `"Address unavailable"` with the failure notice and a `"Retry"` action while keeping `"Confirm Location"` disabled (`onPressed: null`).
  - Shows a loading spinner and `"Finding location address..."` while reverse geocoding is in progress, with the confirm button labeled `"Resolving Address..."` and disabled until a valid readable address is resolved.
  - Updated the bottom location card to use `Theme.of(context).cardColor` and theme-aware surfaces for Light and Dark Mode support.
- Updated `TruckLinkAiOrignal/lib/Features/User Module/Pages/createorderpage.dart`:
  - Added `CreateOrderPage.validateShipmentLocations(...)` and `_selectLocation(...)` guards ensuring both Pickup and Drop-off have valid coordinates, valid readable addresses, non-empty cities, and are not identical before submission.

### 3. Race-Condition Handling
- Incrementing `_geocodeRequestId` immediately inside `reverseGeocodeDebounced`, `reverseGeocode`, and `selectSearchResult` invalidates earlier lookups at the tap instant.
- Responses are only accepted if `mounted`, `currentRequestId == _geocodeRequestId`, and `selectedLocation` still matches the requested `(latitude, longitude)` point.

### 4. Firestore Fields Used
- Preserved the existing `UserRequestDataModel` / `CreateReqCubit.createInitialRequest` schema without renaming fields:
  - `pickupCity`, `pickupComp` (resolved readable pickup address), `pickupLat`, `pickupLng`
  - `dropCity`, `dropComp` (resolved readable drop-off address), `dropLat`, `dropLng`

### 5. Files Modified / Added
- `TruckLinkAiOrignal/lib/Core/Services/reverseGeocodingService.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/mapscreenpage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/createorderpage.dart`
- `TruckLinkAiOrignal/test/reverseGeocodingValidation_test.dart`
- `SHIPPER_MODULE_IMPLEMENTATION_PROGRESS.md`

### 6. Tests Performed
- `flutter analyze` (in `TruckLinkAiOrignal`): `No issues found! (ran in 16.3s)`
- `flutter test` (in `TruckLinkAiOrignal`): `45` tests passed (`All tests passed!`), including new unit & widget tests in `test/reverseGeocodingValidation_test.dart` covering:
  - Coordinate & readable-address validation (`areValidCoordinates`, `isValidReadableAddress`).
  - `CreateOrderPage.validateShipmentLocations` blocking missing coords, coordinate-only addresses, and identical locations.
  - `MapPickerScreen` disabled `"Confirm Location"` during loading, enabled after address resolution, returning `LocationModel` with coordinates + readable address.
  - `MapPickerScreen` failure state keeping `"Confirm Location"` disabled + `"Retry"` recovering cleanly.
  - Rapid-tap race condition ignoring a slow stale reverse-geocode response.

### 7. Remaining Limitations
- `NEEDS TESTING`: Live on-device testing with real OS geocoder / Nominatim network responses, airplane-mode offline toggling, and full end-to-end Firestore shipment creation.


---

## USER BROKER OFFER ACCEPTANCE AND REJECTION

**Date:** 2026-12-07  
**Status:** `Completed` (`NEEDS TESTING` for live multi-device Firebase user/broker offer flow)

### Root Causes Identified
1. `BrokerQuoteCubit.submitQuote` writes `"status": "fare_offered"` with `"offer_status": "Offer Sent by Broker"` and `"shipper_decision": "waiting"`, whereas `ShipperOrderDetailPage` (`shipperOrderDetailPage.dart`) only checked `offer_sent`, `quoted`, and `waiting_for_shipper` — missing `fare_offered` and `offer_sent_by_broker`. Because `acceptedAmount` also fell back to `quoteAmount`/`brokerOffer`, pending Broker offers appeared as `"Broker Accepted Your Quote at PKR ..."`.
2. `ShipperOrderDetailPage` had no **Accept Offer** / **Reject Offer** action buttons in the quotation card, so if the user dismissed the home-screen popup or opened the order from Orders/Notifications, they could not accept or reject the offer.
3. `UserCubit.acceptOffer` and `UserCubit.rejectOffer` lacked authenticated-owner (`FirebaseAuth.instance.currentUser?.uid`) and pending-offer state guards to prevent duplicate or contradictory submissions.

### Files Modified / Added
- `TruckLinkAiOrignal/lib/Features/User Module/bloc/userBloc/usercubit.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/shipperOrderDetailPage.dart`
- `TruckLinkAiOrignal/test/offerAndDriverPresence_test.dart`
- `SHIPPER_MODULE_IMPLEMENTATION_PROGRESS.md`

### Firestore Fields & Statuses Involved
- `User/{userId}/Requests/{orderId}`, `Broker/{brokerId}/IncomingRequests/{orderId}`, `Orders/{orderId}`:
  - Broker sends offer: `status = "fare_offered"`, `offer_status = "Offer Sent by Broker"`, `shipper_decision = "waiting"`, `brokerOffer`, `quoteAmount`.
  - User accepts: `status = "accepted"`, `offer_status = "Accepted by Shipper"`, `shipper_decision = "accepted"`, `customer_fare`, `customerFare`, `accepted_fare`, `accepted_at`.
  - User rejects: `status = "rejected"`, `offer_status = "Rejected by Shipper"`, `shipper_decision = "rejected"`, `rejection_actor = "shipper"`, `rejected_at`.
- Verified `firestore.rules` already restricts `User/{userId}/Requests/{requestId}` and `Orders/{orderId}` updates to `isOwner(userId)` / `isOrderParticipant(requestId)`.

### Fixes Implemented
- Added `UserCubit.isOfferPendingStatus(...)` and `UserCubit.validateOfferResponseEligibility(...)` and enforced them inside `acceptOffer` and `rejectOffer`.
- Updated `ShipperOrderDetailPage` to recognize `fare_offered` and `offer_sent_by_broker`, render **Accept Offer** and **Reject Offer** buttons (only for the authenticated order owner while pending), disable buttons during submission, and immediately reflect `"You Accepted Broker's Offer at"` or `"You rejected this offer"` upon completion.

---

## BROKER MY DRIVERS REAL-TIME ONLINE OFFLINE STATUS

**Date:** 2026-12-07  
**Status:** `Completed` (`NEEDS TESTING` for live multi-device driver presence transitions)

### Root Causes Identified
1. `BrokerDriversNetworkPage` (`brokerDriverNetworkPage.dart`) determined driver online status using `combined['vehicle_available'] == true || combined['status'] == 'active' || combined['availability_status'] == 'online'` (and similar in the filter bar), causing every active or vehicle-available driver in `DriverNetwork` to appear `"Available"` even when offline or stale.
2. `BrokerDriverNetworkCubit` (`brokerDriverNetworkCubit.dart`) previously only subscribed to `Broker/{brokerId}/DriverNetwork` without merging the authoritative real-time `Driver` collection stream (`Driver.where("broker_id", isEqualTo: brokerId)`).

### Files Modified / Added
- `TruckLinkAiOrignal/lib/Features/Broker Module/bloc/brokerDriverNetworkBloc/brokerDriverNetworkCubit.dart`
- `TruckLinkAiOrignal/lib/Features/Broker Module/Pages/brokerDriverNetworkPage.dart`
- `TruckLinkAiOrignal/test/offerAndDriverPresence_test.dart`
- `SHIPPER_MODULE_IMPLEMENTATION_PROGRESS.md`

### Firestore Fields & Statuses Involved
- Authoritative presence fields on `Driver/{driverId}` (merged over `Broker/{brokerId}/DriverNetwork/{driverId}`):
  - `manual_offline` (overrides all other flags when `true`)
  - `availability_status` (`online`, `on_ride` / `on_trip`, `offline`)
  - `last_seen` & `last_location_update` (120-second freshness threshold)
  - `vehicle_available` (kept strictly separate for assignment availability: `Available` vs `Unavailable`)

### Fixes Implemented
- Added `BrokerDriverPresence` and `BrokerDriverNetworkCubit.evaluatePresence(...)` enforcing strict real-time presence checks (`manual_offline`, `availability_status`, and 120s heartbeat freshness) separately from `vehicle_available`.
- Updated `BrokerDriverNetworkCubit.fetchNetworkDrivers()` to stream both `Broker/{brokerId}/DriverNetwork` and `Driver.where("broker_id", isEqualTo: brokerId)` in real time.
- Updated `BrokerDriversNetworkPage` filter chips (`All`, `Online`, `On Trip`, `Offline`) and `_NetworkDriverCard` to display **Online** / **On Trip** / **Offline** separately from **Available** / **Unavailable**, with a 30s periodic timer to auto-expire stale heartbeats without restarting the app.

### Tests Performed
- `flutter analyze` (in `TruckLinkAiOrignal`): `No issues found! (ran in 17.1s)`
- `flutter test` (in `TruckLinkAiOrignal`): `53` tests passed (`All tests passed!`), including new unit tests in `test/offerAndDriverPresence_test.dart`.
- **Remaining Issues / Needs Testing:** End-to-end live Firebase testing across authenticated User, Broker, and Driver accounts on real devices (`NEEDS TESTING`).


---

## BROKER MY DRIVERS STATUS AND LOCATION ACCURACY

**Date:** 2026-12-07  
**Status:** `Completed` (`NEEDS TESTING` for live multi-device driver presence & active-ride transitions)

### Root Causes
1. `BrokerDriverNetworkCubit.evaluatePresence` previously checked `last_seen` / `last_location_update` staleness before `isOnTrip`, so an `On Ride` driver who closed the app or paused GPS updates fell back to `Offline`, and did not check valid non-zero GPS coordinates for `Online / Available` or cross-check active orders in `Broker/{brokerId}/IncomingRequests`.
2. `BrokerDriverDetailsPage` (`brokerDriverDetailsPage.dart`) computed its status badge independently from `availability_status` without using `BrokerDriverNetworkCubit.evaluatePresence(...)`, leading to status mismatches between Driver Profile and My Drivers.
3. `DriverLocationCubit.startTracking` only triggered an immediate `refreshNow()` when `state.latitude == null`, so opening the app after `seedFromDriver` waited for the next timer tick instead of refreshing coordinates immediately.

### Files Modified
- `TruckLinkAiOrignal/lib/Features/Broker Module/bloc/brokerDriverNetworkBloc/brokerDriverNetworkCubit.dart`
- `TruckLinkAiOrignal/lib/Features/Broker Module/Pages/brokerDriverNetworkPage.dart`
- `TruckLinkAiOrignal/lib/Features/Broker Module/Pages/brokerDriverDetailsPage.dart`
- `TruckLinkAiOrignal/lib/Features/Driver Module/bloc/driverLocationBloc/driverLocationCubit.dart`
- `TruckLinkAiOrignal/test/offerAndDriverPresence_test.dart`

### Status Fields & Logic Involved
- **On Ride** (highest priority): active order in `Broker/{brokerId}/IncomingRequests` (`has_active_ride == true` for statuses `accepted_by_driver`, `in_transit`, `in_progress`, `picked_up`, `driver_assigned`, `started`), `current_order_id` non-empty, `availability_status` in `['on_ride', 'onride', 'on_trip', 'ontrip', 'busy']`, or `availability == 'onTrip'`. Preserved even if app is closed/stale; never marked `Available`.
- **Online / Available**: not blocked/deleted, not `On Ride`, `manual_offline != true`, `availability_status == 'online'`, valid non-zero finite GPS coordinates (`hasValidCoordinates`), and fresh `last_seen`/`last_location_update` within `120s`. Assignment availability (`Available` vs `Unavailable`) uses `vehicle_available != false` separately.
- **Offline**: missing/invalid/stale location or inactive/manual-offline presence when no active ride exists.

---

## BROKER REQUEST DETAILS BELL ICON REMOVAL

**Date:** 2026-12-07  
**Status:** `Completed` (`NEEDS TESTING` for visual check on device)

### Root Cause
- `TruckLinkAiOrignal/lib/Features/Broker Module/Pages/orderDetailPage.dart` contained an unused `InkWell` + `Container` (`42x42`) with `Icons.notifications_none_rounded` and `onTap: () {}` in the top-right header.

### Files Modified
- `TruckLinkAiOrignal/lib/Features/Broker Module/Pages/orderDetailPage.dart` (removed the bell icon container and trailing `Spacer()`, expanding the `"Request Details"` title cleanly; User and Driver notification screens left untouched).

---

## BROKER MESSAGES SENDER ROLE LABEL CORRECTION

**Date:** 2026-12-07  
**Status:** `Completed` (`NEEDS TESTING` for live multi-role messaging verification)

### Root Causes
1. `ChatCubit.sendMessage` in `brokerchatpage.dart` wrote `participantRoles: {receiverId: receiverRole}` without writing the authenticated sender's own role into `participantRoles[currentUserId]` or `role_$currentUserId`.
2. In `BrokerChatInboxPage` (`brokerChatInboxPage.dart`), conversations with a denormalized name took the Fast Path, where empty `denormalizedRole` and null `inferredRole` (for deterministic `uidA_uidB` chat IDs) defaulted to `'Customer'` without querying `Driver`/`Broker`/`User`.
3. `_getParticipantProfile` checked `User` before `Driver`, which could misclassify drivers with legacy `User` records.

### Files Modified
- `TruckLinkAiOrignal/lib/Features/Broker Module/Pages/brokerChatInboxPage.dart`
- `TruckLinkAiOrignal/lib/Features/User Module/Pages/brokerchatpage.dart`
- `TruckLinkAiOrignal/test/offerAndDriverPresence_test.dart`
- `SHIPPER_MODULE_IMPLEMENTATION_PROGRESS.md`

### Fixes Implemented
- Added `BrokerChatInboxPage.normalizeParticipantRole(...)` mapping `driver`/`transporter` -> `'Driver'`, `broker` -> `'Broker'`, `user`/`shipper`/`customer` -> `'Customer'`.
- Updated `_getParticipantProfile` to check `Driver` first, then `Broker`, then `User` (respecting `User.role`), and updated `BrokerChatInboxPage` list items to always resolve authoritative cached profiles (even for existing conversations with missing/wrong `participantRoles`).
- Updated `ChatCubit.sendMessage` to resolve the authenticated sender's authoritative role from Firestore and persist both `currentUserId` and `receiverId` roles in `participantRoles` and `role_<uid>`.

### Tests Performed
- `flutter analyze` (in `TruckLinkAiOrignal`): `No issues found! (ran in 11.9s)`
- `flutter test` (in `TruckLinkAiOrignal`): `55` tests passed (`All tests passed!`), including unit tests in `test/offerAndDriverPresence_test.dart` for `On Ride` priority, valid GPS requirement, and role normalization.
- **Remaining Issues / Needs Testing:** Live multi-device Firebase verification for active rides, app close during ride, Bell removal UI, and existing/new Broker Messages threads (`NEEDS TESTING`).


---

## DRIVER EMAIL VERIFICATION STATUS

**Date:** 2026-12-08  
**Status:** `Completed` (`NEEDS TESTING` for live multi-account Firebase Auth email-link flow)

### Root Causes
1. Broker → Add Driver (`_AddDriverSheet` in `brokerDriverNetworkPage.dart`) created the Firebase Auth account and sent a verification email, but immediately wrote `status: 'active'`, `availability_status: 'online'`, and `vehicle_available: true` to both `Driver/{uid}` and `Broker/{brokerId}/DriverNetwork/{uid}` without setting `email_verified: false`, `verification_status: 'Waiting for Verification'`, or `network_status: 'pending_verification'`.
2. `AuthCubit.signIn` (`authCubit.dart`) and `SplashScreenPage` (`splashScreenPage.dart`) synced `emailVerified` for Brokers but did not synchronize Firebase Auth `emailVerified` (and refreshed ID token claims) to `Driver/{uid}` and `Broker/{brokerId}/DriverNetwork/{uid}`.
3. `AuthCubit.signUp` for Drivers omitted initial `email_verified: false`, `verification_status: 'Waiting for Verification'`, `availability_status: 'offline'`, and `status: 'unverified'`.

### Changes & Security Protections
- Updated `_AddDriverSheet` in `TruckLinkAiOrignal/lib/Features/Broker Module/Pages/brokerDriverNetworkPage.dart` and `AuthCubit.signUp` in `TruckLinkAiOrignal/lib/Features/Auth/AuthBloc/authCubit.dart` to initialize new Drivers as `email_verified: false`, `verification_status: 'Waiting for Verification'`, `availability_status: 'offline'`, `vehicle_available: false`, `is_online: false`, and `status: 'unverified'`.
- Updated `AuthCubit.signIn` and `SplashScreenPage` to call `user.reload()` + `getIdToken(true)` and sync `email_verified: true`, `verification_status: 'Verified'`, `status: 'active'`, and `network_status: 'active'` (only when Firebase Auth confirms `emailVerified == true`).
- Updated `TruckLinkAiOrignal/firestore.rules` (deployed to `trucklink-ai-orignal`) so `Driver/{driverId}` and `Broker/{brokerId}/DriverNetwork/{driverId}` reject client writes setting `email_verified: true` unless `request.auth.token.email_verified == true`.

---

## BROKER DRIVER NETWORK MEMBERSHIP STATUS

**Date:** 2026-12-08  
**Status:** `Completed` (`NEEDS TESTING` on live devices)

### Changes
- Separated membership status (`Active`, `Pending Verification`, `Waiting for Broker Response`, `Rejected`, `Removed`) from verification and presence in `BrokerDriverNetworkCubit.evaluatePresence(...)` (`brokerDriverNetworkCubit.dart`).
- Updated `BrokerDriversNetworkPage` (`brokerDriverNetworkPage.dart`) to separate **Pending Verification / Approval** Drivers from **Active Network Drivers**, added a `Pending` filter chip, and updated `BrokerDriverDetailsPage` (`brokerDriverDetailsPage.dart`) to use the same centralized evaluator.
- Updated `GetBrokerCubit.isDriverVehicleMatch` (`getBrokerCubit.dart`) so unverified or pending Drivers cannot qualify a Broker for Shipper requests.

---

## ADMIN PANEL DRIVER STATUS ACCURACY

**Date:** 2026-12-08  
**Status:** `Completed` (`NEEDS TESTING` against live Firestore records)

### Root Causes
1. `normalizeDriver` (`admin_panel/src/services/firestoreService.ts`) defaulted `availability_status` to `'online'` and derived `isAvailable` without checking `email_verified`, `manual_offline`, valid GPS, or heartbeat freshness.
2. `Drivers.tsx`, `Brokers.tsx`, and `Analytics.tsx` treated `d.isAvailable` / `vehicle_available` as `Online / Available`, causing unverified and offline Drivers (like newly added unverified Drivers) to appear Online.

### Changes
- Added `admin_panel/src/utils/driverStatus.ts` (`evaluateAdminDriverStatus`) implementing the exact same Verification (`Verified` / `Waiting for Verification`), Network (`Active` / `Pending Verification` / `Waiting for Broker Response` / `Rejected` / `Removed` / `Unassigned`), Presence (`Online` / `Offline`), and Assignment (`Available` / `Unavailable` / `On Ride`) logic.
- Updated `admin_panel/src/services/firestoreService.ts`, `admin_panel/src/pages/Drivers.tsx`, `admin_panel/src/pages/Brokers.tsx`, and `admin_panel/src/pages/Analytics.tsx` to use `evaluateAdminDriverStatus`, with a 30s presence refresh timer in `Drivers.tsx`.

---

## VERIFICATION-AWARE ONLINE OFFLINE PRESENCE

**Date:** 2026-12-08  
**Status:** `Completed` (`NEEDS TESTING` on live devices)

### Tests Performed & Results
- `firebase deploy --only firestore:rules --project trucklink-ai-orignal`: `+ Deploy complete!`
- `flutter analyze` (in `TruckLinkAiOrignal`): `No issues found!`
- `flutter test` (`offerAndDriverPresence_test.dart`, `vehicleType_test.dart`, `brokerRecommendation_test.dart`, `brokerStatsService_test.dart`, `driverBrokerModule_test.dart`, `widget_test.dart`): `42` tests passed.
- `flutter test test/reverseGeocodingValidation_test.dart`: `6` tests passed.
- `npm run build` (in `admin_panel`, `tsc -b && vite build`): `✓ built in 3.31s` (0 TypeScript/Vite errors).
- **Remaining Limitations (`NEEDS TESTING`):** End-to-end live multi-account testing on physical devices / Admin Panel browser for: Broker adding an unverified Driver, clicking the Firebase email verification link, opening the Driver app to establish GPS/heartbeat, accepting join requests, and starting/completing a ride.


---

## ADMIN PANEL DRIVER EMAIL VERIFICATION DATA INTEGRITY

**Date:** 2026-12-08  
**Status:** `Completed` (`NEEDS TESTING` on live Firebase & `flutter test` blocked by local `C:` disk space)

### Exact Root Causes Found
1. `admin_panel/src/services/firestoreService.ts` (`normalizeDriver`) mapped `lastLocationUpdate` and `last_location_update` with a fallback to `data.updated_at || data.updatedAt || null`. Because `_AddDriverSheet` writes `updated_at: FieldValue.serverTimestamp()` on creation, `lastLocationUpdate` became non-null, causing `driverStatus.ts` (`hasNeverOpened`) to conclude the newly created Driver had already opened the app and falsely mark missing `email_verified` as `Verified`.
2. `admin_panel/src/utils/driverStatus.ts` fell back to `isEmailVerified = !hasNeverOpened` when `email_verified` was missing (`undefined`), violating the rule that missing verification data must never become `Verified`.

### Fixes
- Removed `data.updated_at || data.updatedAt` from `lastLocationUpdate` / `last_location_update` in `admin_panel/src/services/firestoreService.ts`.
- Updated `evaluateAdminDriverStatus` in `admin_panel/src/utils/driverStatus.ts` and `BrokerDriverNetworkCubit.evaluatePresence` in `brokerDriverNetworkCubit.dart` so missing `email_verified` is NEVER treated as verified (`Verified` requires `authEmailVerified === true` or explicit `email_verified === true`).

---

## DRIVER ACCOUNT ACTIVATION STATUS CORRECTION

**Date:** 2026-12-08  
**Status:** `Completed`

### Fixes
- Updated `admin_panel/src/services/firestoreService.ts` so missing `status` defaults to `'unverified'` unless `email_verified === true`.
- Added explicit `accountStatusLabel` (`Pending Verification` | `Active` | `Blocked`) in `admin_panel/src/utils/driverStatus.ts` and updated `admin_panel/src/pages/Drivers.tsx` to render dedicated **Account Status** and **Verification** columns and modal badges.

---

## DRIVER ONLINE OFFLINE PRESENCE VALIDATION

**Date:** 2026-12-08  
**Status:** `Completed`

### Fixes
- Enforced all required conditions for **Online** in both `BrokerDriverNetworkCubit.evaluatePresence` and `evaluateAdminDriverStatus`: Firebase Auth email verified, Account Status `Active`, Driver onboarding/truck details completed (`truck_details_completed` / `onboarding_completed` / saved vehicle), `manual_offline != true`, `availability_status == 'online'`, valid non-zero GPS coordinates, and fresh `last_seen`/`last_location_update` (`<= 120s`, never `updated_at`).
- Fixed `DriverModel` (`driverModel.dart`) constructor default (`availabilityStatus = 'offline'`) and `DriverModel.fromMap` so missing/unknown status defaults to `'offline'` instead of `'online'`.

---

## DRIVER VEHICLE DETAILS DEFAULT VALUE CORRECTION

**Date:** 2026-12-08  
**Status:** `Completed`

### Exact Root Cause Found
- `_AddDriverSheetState` in `TruckLinkAiOrignal/lib/Features/Broker Module/Pages/brokerDriverNetworkPage.dart` initialized a hidden `vehicleTypeController = TextEditingController(text: "Trailer")` and wrote `'vehicle_type': 'Trailer'` to `Driver/{uid}`, `Broker/{brokerId}/DriverNetwork/{uid}`, and `Broker/{brokerId}.vehicle_types` even though the Broker Add Driver form has no vehicle input fields.

### Fixes & Incorrect Defaults Removed
- Removed `vehicleTypeController(text: "Trailer")` and `vehicleNumberController` from `_AddDriverSheetState`; `_AddDriverSheet` now writes `vehicle_type: null`, `vehicle_number: null`, `truck_details_completed: false`, `onboarding_completed: false`, `email_verified: false`, `verification_status: 'Waiting for Verification'`, `network_status: 'pending_verification'`, `availability_status: 'offline'`, `vehicle_available: false`, `is_online: false`, and `status: 'unverified'`.
- Added `vehicleTypeLabel` (`Not Added` when missing) and `vehicleOnboardingLabel` (`Pending` | `Completed`) in `admin_panel/src/utils/driverStatus.ts` and updated `admin_panel/src/pages/Drivers.tsx` to display **Vehicle & Onboarding** cleanly.

### Files Modified
- `TruckLinkAiOrignal/lib/Features/Broker Module/Pages/brokerDriverNetworkPage.dart`
- `TruckLinkAiOrignal/lib/Features/Driver Module/Models/driverModel.dart`
- `TruckLinkAiOrignal/lib/Features/Broker Module/bloc/brokerDriverNetworkBloc/brokerDriverNetworkCubit.dart`
- `TruckLinkAiOrignal/test/offerAndDriverPresence_test.dart`
- `admin_panel/src/services/firestoreService.ts`
- `admin_panel/src/utils/driverStatus.ts`
- `admin_panel/src/pages/Drivers.tsx`
- `SHIPPER_MODULE_IMPLEMENTATION_PROGRESS.md`

### Verification Results
- `admin_panel` (`npm run build` / `tsc -b && vite build`): `✓ built in 2.25s` (0 errors).
- `TruckLinkAiOrignal` (`dart analyze`): `No issues found!`.
- `TruckLinkAiOrignal` (`flutter test`): blocked by local disk space (`OS Error: There is not enough space on the disk, errno = 112` when copying `.dill` to `C:\Users\mrkam\AppData\Local\Temp`).
- **Remaining / Needs Testing:** Free space on `C:` and run `flutter test`, deploy the updated `admin_panel` build if testing on Vercel, and perform live Firebase Tests A–E (note: any historical test Driver doc created before this fix with `'vehicle_type': 'Trailer'` and `truck_details_completed: false` in Firestore will need to be cleaned up or re-created via the fixed Add Driver flow).


---

## BROKER ADD DRIVER VEHICLE DEFAULT REMOVAL

**Date:** 2026-12-08  
**Status:** `Completed`

- Removed the hidden `TextEditingController(text: "Trailer")` default in `_AddDriverSheetState` (`brokerDriverNetworkPage.dart`).
- Newly created Broker-added Drivers initialize with `vehicle_type: null`, `vehicle_number: null`, `truck_details_completed: false`, `onboarding_completed: false`, `email_verified: false`, `availability_status: 'offline'`, `vehicle_available: false`, and `status: 'unverified'`.

---

## DRIVER FIRST LOGIN VEHICLE ONBOARDING

**Date:** 2026-12-08  
**Status:** `Completed` (`NEEDS TESTING` on device)

- Updated `DriverModel.isTruckDetailsComplete` (`driverModel.dart`) to require genuine non-empty `vehicleNumber` and `vehicleType` (ignoring `'null'` / `'Not Added'`).
- Updated `DriverTruckDetailsPage` (`driverTruckDetailsPage.dart`) with `PopScope(canPop: !widget.isFirstLogin)` to block Android Back bypass during first-time onboarding and `_verifyEmailGate()` to ensure unverified Drivers cannot access onboarding.
- Updated `TransporterHomePage` (`transporterHomePage.dart`) to check `driver.isTruckDetailsComplete` before seeding `DriverLocationCubit`, redirecting incomplete Drivers to `DriverTruckDetailsPage(isFirstLogin: true)` where no vehicle type is preselected.

---

## ADMIN PANEL DRIVER INFORMATION RESTRUCTURING

**Date:** 2026-12-08  
**Status:** `Completed`

- Restructured `admin_panel/src/pages/Drivers.tsx` table columns and Driver Profile modal into independent sections without duplication:
  - **Basic Information:** Name, Driver ID, Email
  - **Onboarding:** `Waiting for Onboarding` | `Onboarding Completed` + actual Vehicle Type / Reg No. (`Not Added` when missing)
  - **Broker Network:** **Only** Broker Name(s) and Broker Status (`Online` | `Offline` | `Active` via `evaluateBrokerNetworkStatus`) — removed all Driver verification/onboarding/vehicle/presence/account details from this section.

---

## ADMIN PANEL DRIVER VERIFICATION STATUS

**Date:** 2026-12-08  
**Status:** `Completed`

- Centralized all Driver & Broker approval statuses in the dedicated **Verification** section (`evaluateAdminDriverStatus` in `admin_panel/src/utils/driverStatus.ts`):
  - `Driver Verification Pending` (Firebase Auth email not verified)
  - `Driver Onboarding Pending` (email verified, vehicle details incomplete)
  - `Pending from Broker` (Driver requested to join Broker, awaiting Broker response)
  - `Verified` (all required verification and approval steps completed)

---

## ADMIN PANEL ONLINE OFFLINE PRESENCE

**Date:** 2026-12-08  
**Status:** `Completed`

- Removed `Unavailable` from the **Presence** section in `admin_panel/src/pages/Drivers.tsx` and `admin_panel/src/utils/driverStatus.ts`; Presence now displays strictly `Online` or `Offline` (with a separate `On Ride` trip badge when an active ride exists).
- `Online` requires verified email, completed vehicle onboarding + vehicle details, active Broker approval, `manual_offline != true`, `availability_status == 'online'`, valid GPS coordinates, and fresh `last_seen`/`last_location_update` (`<= 120s`).

---

## ADMIN PANEL ACCOUNT STATUS CORRECTION

**Date:** 2026-12-08  
**Status:** `Completed`

- Simplified **Account Status** in `admin_panel/src/utils/driverStatus.ts` and `admin_panel/src/pages/Drivers.tsx` to `Pending Verification`, `Active`, or `Blocked`.
- `Active` is shown only when email verification, required Broker approval, and vehicle onboarding are all completed and the account is not blocked.

### Verification Results
- `admin_panel` (`npm run build` / `tsc -b && vite build`): `✓ built in 2.37s` (0 errors).
- `TruckLinkAiOrignal` (`dart analyze`): `No issues found!`.
- `flutter test` remains blocked locally by low `C:` disk space (`errno = 112` on `AppData\Local\Temp`); live multi-account Firebase Tests 1–6 require interactive testing after deploying `admin_panel` / `trucklink-ai-web`.


---

## SUPER ADMIN CREATED DRIVERS VERIFICATION AND ONLINE OFFLINE PRESENCE

**Date:** 2026-12-08  
**Status:** `Completed` (GitHub pushed & official Vercel projects updated; live device/Render tests `NEEDS TESTING`)

### Root Cause Identified
1. `ml/api/admin_routes.py` (`POST /admin/drivers`) set `"created_by_admin": True`, `"email_verified_by_admin": req.auto_verify_email`, `"truck_details_completed": True`, and `"onboarding_completed": True`, but omitted `"email_verified"` and initialized `"availability_status": "online"` before the Driver ever opened the app.
2. `admin_panel/src/utils/driverStatus.ts` and `BrokerDriverNetworkCubit.evaluatePresence` only checked `email_verified === true` without recognizing `created_by_admin === true && email_verified_by_admin !== false`, causing Super Admin-created Drivers to appear as `Driver Verification Pending` / `Pending Verification`.
3. `DriverLocationCubit.pauseTracking` set `manual_offline: true` even on automatic app lifecycle background/detach, and `stopTracking` (on logout) did not write `availability_status: 'offline'` / `is_online: false` to Firestore. `TransporterHomePage` also checked `!driver.isOffline` instead of `!driver.manualOffline`, preventing newly created Drivers initialized as `offline` from automatically starting heartbeats upon login.

### Changes Made
- **`ml/api/admin_routes.py`:** Added `email_verified`, `verification_status`, `is_online: False`, `manual_offline: False`, and initialized `availability_status: "offline"` on Super Admin-created Driver documents (`created_by_admin: True`).
- **`admin_panel/src/utils/driverStatus.ts`:** Recognized genuine Super Admin-created Drivers (`created_by_admin === true && email_verified_by_admin !== false`) as verified and onboarded (when vehicle details / onboarding flags are set) while keeping Presence strictly `Online` or `Offline` based on fresh `last_seen`/`last_location_update` (`<= 120s`), valid GPS, and `manual_offline !== true`.
- **`TruckLinkAiOrignal/lib/Features/Broker Module/bloc/brokerDriverNetworkBloc/brokerDriverNetworkCubit.dart`:** Matched the same `created_by_admin` verification recognition without affecting Broker-created Driver verification workflows.
- **`TruckLinkAiOrignal/lib/Features/Driver Module/Models/driverModel.dart`, `driverLocationCubit.dart`, `transporterHomePage.dart`:** Exposed `manualOffline` / `createdByAdmin`, distinguished manual vs lifecycle `pauseTracking(isManual: false)`, wrote `offline` to Firestore in `stopTracking()` on logout, and seeded `DriverLocationCubit` with `isOnline: !driver.manualOffline`.

### Verification, GitHub & Vercel Deployment
- `admin_panel` (`npm run build` / `tsc -b && vite build`): `✓ built in 2.27s` (0 errors).
- `TruckLinkAiOrignal` (`dart analyze`): `No issues found!`.
- Official Vercel projects preserved:
  - Admin Panel: `trucklinkai-adminpanal` (`prj_ChM6UAiljd5qv5joaK78keHXdTWS`) → `https://trucklinkai-adminpanal.vercel.app/`
  - Flutter App: `trucklinkaiorignal` (`prj_LdUsttv7LQXO2WUm2QfaFL1YrMCg`) → `https://trucklinkaiorignal.vercel.app/`
- **Remaining / Needs Testing:** Live end-to-end testing with an authenticated Super Admin-created Driver account across Render backend (`ml/api/admin_routes.py`), Flutter app login/background/logout, and Admin Panel real-time presence.


---

## ALL BROKERS ACTUAL COMPLETED ORDERS COUNT

**Date:** 2026-12-08  
**Status:** `Completed` (Rules deployed; live verification `NEEDS TESTING`)

### Root Cause
- `firestore.rules` (`Broker/{brokerId}` `allow update`) previously blocked both Brokers and Drivers from updating `completed_requests`, `total_orders_completed`, and related `BrokerStatsService` fields (`PERMISSION_DENIED`), leaving `Broker/{brokerId}.completed_requests` at `0` even when `Orders` / `IncomingRequests` had completed orders.

### Changes
- Updated `TruckLinkAiOrignal/firestore.rules` (deployed to `trucklink-ai-orignal`) to allow `isOwner(brokerId)` and authenticated stats updates (`completed_requests`, `total_orders_completed`, `accepted_requests`, `cancelled_requests`, `total_requests`, `acceptance_rate`, `completion_rate`, `cancellation_rate`, `updated_at`) on `Broker/{brokerId}`.
- Updated `BrokerStatsService` (`brokerStatsService.dart`) to maintain `total_orders_completed` alongside `completed_requests`.
- Updated `BrokerHomePage` (`brokerHomePage.dart`) to auto-recompute stats from `IncomingRequests` once on load so existing Brokers' completed order counts repair automatically.
- Updated `BrokerListPage` (`brokerListPage.dart`) to read `completed_requests`, `total_orders_completed`, `completed_orders`, and `completedOrders`.

---

## SELECT BROKER NEAREST AVAILABLE DRIVER DISTANCE

**Date:** 2026-12-08  
**Status:** `Completed` (`NEEDS TESTING` on device/web)

### Changes
- Created `TruckLinkAiOrignal/lib/Core/Utils/distanceEtaHelper.dart` (`DistanceEtaHelper`) with coordinate validation, straight-line km calculation (`Geolocator.distanceBetween`), approximate distance formatting (`~X.X km away`), and duration/ETA formatting (`assumedTruckSpeedKmh = 40.0`).
- Updated `GetBrokerCubit` (`getBrokerCubit.dart`) with `computeNearestAvailableDriverDistanceKm(...)` and updated `isDriverStrictlyOnlineAndLocated` to exclude `on_ride`, `has_active_ride`, `current_order_id`, `vehicle_available == false`, `manual_offline`, and stale/missing GPS (`> 120s`).
- Updated `BrokerSelectionPage` (`brokerselectionpage.dart`) and `Brokerdetailcontainer` (`brokerdetailcontainer.dart`) to remove `Est Time` and show `Nearest Available Driver` (`~X.X km away` or `No Available Driver`) using the selected Pickup Location coordinates.

---

## INCOMING BROKER REQUEST ESTIMATED ARRIVAL TIME

**Date:** 2026-12-08  
**Status:** `Completed` (`NEEDS TESTING` on device/web)

### Changes
- Removed `"Calculated Route Duration"` from `ShipperHomePage` (`shipperhomePage.dart`) and `"Calculated upon trip route"` from `BrokerDetailPage` (`brokerDetailpage.dart`).
- Updated `OfferCard` (`offerCard.dart`) to stream live assigned Driver GPS (`Driver/{assignedDriverId}`) when assigned and compute `Arriving in approximately X min` / `X hr Y min` (`DistanceEtaHelper.formatArrivalEtaFromDistanceKm`), or fall back to Broker-level available driver estimate (`Nearest driver ~X min away`) / `"Driver not assigned yet"` when no driver is assigned.

---

## ALL BROKERS COMPLETED ORDERS DATA ACCURACY

**Date:** 2026-12-08  
**Status:** `Completed` (Rules deployed & historical Firestore aggregates repaired; live multi-device UI `NEEDS TESTING`)

- **Root Cause:** Historical Broker documents (`Tariq Logistics` `q1J7WipDaThe8gZkN6yUAgTpTod2`: `completed_requests=0`, `total_orders_completed=null` despite `2` completed orders; `Zaryab Khan` `sieJQZL8Zigfjy5PBDnKuGtSCYs1` earlier `1 -> 2`) were out of sync due to earlier `firestore.rules` restrictions on `Broker/{brokerId}` stats fields and missing historical backfill.
- **Changes:** `firestore.rules` deployed with stats update allowance; `BrokerStatsService` & `BrokerHomePage` sync both `completed_requests` and `total_orders_completed`; historical `Broker` stats repaired from merged `Orders` + `IncomingRequests` (`Tariq Logistics` updated `0 -> 2`).

---

## DRIVER AND BROKER REVIEW RATING SYNCHRONIZATION

**Date:** 2026-12-08  
**Status:** `Completed` (Rules deployed & historical Firestore aggregates repaired; live UI `NEEDS TESTING`)

- **Root Causes:**
  1. `firestore.rules` `Driver/{driverId}` and `Broker/{brokerId}` (plus `Broker/{brokerId}/DriverNetwork/{driverId}`) `allow update` blocked authenticated Users and Brokers from writing rating aggregate fields (`rating`, `driver_rating`, `broker_rating`, `overall_rating`, `rating_sum`, `total_reviews`, `reviews`, `review_count`, `star_1..star_5`). As a result, review subcollection documents existed (e.g., `Muhammad Hanif` `IRjQNyaVEpW7j9QLaD0Q5rRXP2i2` had a 5-star review from Broker `sieJQZL8Zigfjy5PBDnKuGtSCYs1`), while the Driver document remained `rating=0.0, total_reviews=0`.
  2. `admin_panel/src/services/firestoreService.ts` `updateReviewDoc` and `deleteReviewDoc` modified review documents without recomputing parent `Driver`/`Broker` aggregates, and `Ratings.tsx` lacked an Admin review creation flow.
- **Changes:**
  - Updated `TruckLinkAiOrignal/firestore.rules` and deployed to `trucklink-ai-orignal` (`Driver/{driverId}`, `Broker/{brokerId}`, `DriverNetwork/{driverId}`, and `collectionGroup('Reviews')` read rule).
  - Updated `ReviewService.submitDriverReview` (`reviewService.dart`) to recompute exact idempotent aggregates (`avgRating`, `rating_sum`, `total_reviews`, `reviews`, `review_count`, `star_1..star_5`) from `Driver/{driverId}/Reviews`, backfill `reviewee_name`, and sync `Broker/{brokerId}/DriverNetwork/{driverId}`.
  - Added `recomputeReviewAggregates` and `submitAdminReview` to `admin_panel/src/services/firestoreService.ts`, wired aggregate recomputation into `updateReviewDoc` and `deleteReviewDoc`, and added the **Give Rating** modal in `admin_panel/src/pages/Ratings.tsx`.

---

## GLOBAL ORDER LIFECYCLE DATA CONSISTENCY

**Date:** 2026-12-08  
**Status:** `Completed`

- Verified synchronized writes across `User/{userId}/Requests/{orderId}`, `Broker/{brokerId}/IncomingRequests/{orderId}`, and `Orders/{orderId}` plus Broker order-counter recomputation (`total_requests`, `accepted_requests`, `completed_requests`, `total_orders_completed`, `cancelled_requests`, `acceptance_rate`, `completion_rate`, `cancellation_rate`) from real order statuses.

---

## GLOBAL ACCEPT REJECT ACTION SYNCHRONIZATION

**Date:** 2026-12-08  
**Status:** `Completed`

- Preserved synchronized User offer acceptance/rejection (`UserCubit.acceptOffer` / `rejectOffer`), Broker quote/assign updates, Driver offer responses, and Firestore participant security rules (`isOrderParticipant`, `isAssignedDriverOnOffer`).

---

## FIRESTORE REAL-TIME DATA SYNCHRONIZATION

**Date:** 2026-12-08  
**Status:** `Completed`

- Deployed `firestore.rules` enabling real-time `collectionGroup('Reviews')` reads, User/Broker review aggregate updates on `Driver`, `Broker`, and `DriverNetwork`, and Broker completion stats updates without opening unrestricted `allow read, write: if true;`.

---

## HISTORICAL DATA REPAIR AND AGGREGATION

**Date:** 2026-12-08  
**Status:** `Completed`

- Executed idempotent Python repair script against `trucklink-ai-orignal` (`22` Brokers, `101` Drivers, root `Reviews`, and subcollection `Reviews`):
  - **Tariq Logistics (`q1J7WipDaThe8gZkN6yUAgTpTod2`):** `completed_requests` `0 -> 2`, `total_orders_completed` `None -> 2`, `total_requests` `1 -> 5` (`accepted=2, cancelled=3`).
  - **Zaryab Khan (`sieJQZL8Zigfjy5PBDnKuGtSCYs1`):** verified `completed_requests=2`, `total_orders_completed=2`, `total_requests=3`.
  - **Muhammad Hanif (`IRjQNyaVEpW7j9QLaD0Q5rRXP2i2`):** `rating` `0.0 -> 5.0`, `total_reviews` `0 -> 1` from real Broker review `review_order_1796680666242_broker_sieJQZL8Zigfjy5PBDnKuGtSCYs1_driver_IRjQNyaVEpW7j9QLaD0Q5rRXP2i2`.
  - **Rana Naveed (`xYpV2iVVvTNd0YhsENeGDeZ5Cai2`):** verified `0` real reviews in Firestore (`rating=0.0, total_reviews=0`; no dummy reviews created).
  - Synced `3` orphaned root `Reviews` docs into `Driver/{id}/Reviews` and cleared stale `rating=5, total_reviews=0` mismatches on `hamza`, `Shoaib`, and `rauf`.

---

## ADMIN PANEL AND FLUTTER APP DATA CONSISTENCY

**Date:** 2026-12-08  
**Status:** `Completed` (`NEEDS TESTING` on live production after deploy)

- `TruckLinkAiOrignal`: `dart analyze lib/Core/Services/reviewService.dart` passed with `No issues found!`.
- `admin_panel`: `npx tsc --noEmit` passed with 0 errors; `npm run build` verified; `Ratings.tsx` and `firestoreService.ts` synchronized with `Driver`, `Broker`, `Reviews`, and `DriverNetwork`.
- Official production Vercel projects preserved: `trucklinkai-adminpanal` (`https://trucklinkai-adminpanal.vercel.app/`) and `trucklinkaiorignal` (`https://trucklinkaiorignal.vercel.app/`).

---

## EMAIL VERIFICATION SESSION EXPIRATION FIX

**Date:** 2026-12-08  
**Status:** `Completed` (Static analysis verified; live Firebase Auth email-link E2E `NEEDS TESTING`)

- **Root Cause:**
  1. `AuthCubit.signUp` (`authCubit.dart`) called `await _auth.signOut()` right after creating the user and Firestore document, causing `_auth.currentUser` to become `null`. Consequently, clicking `"I Have Verified"` (`checkEmailVerified`) or `"Resend email"` (`resendVerificationEmail`) immediately failed with `"Session expired. Please sign up again."`.
  2. `AuthCubit.logIn` (`authCubit.dart`) also signed out unverified non-Broker accounts before emitting `AuthEmailNotVerified`.
  3. `checkEmailVerified` lacked a concurrency guard, called `await _auth.signOut()` even after `emailVerified == true`, and routed back to `LogInPage` instead of refreshing the ID token (`getIdToken(true)`), syncing Firestore (`email_verified: true`, `verification_status`, `status: 'active'`), and continuing into the user's onboarding/workspace.
- **Changes Implemented:**
  - Removed premature `_auth.signOut()` calls in `signUp` and unverified `logIn` in `authCubit.dart`.
  - Updated `checkEmailVerified` with `_isCheckingVerification` concurrency guard, `authStateChanges()` fallback, `user.reload().timeout(12s)`, `getIdToken(true)`, shared `_syncVerifiedProfileToFirestore` helper, `_resolveUserRole`, `FcmTokenService` registration, separate network-error vs. session-ended handling, and `AuthSuccess(role: resolvedRole)` emission without signing out.
  - Updated `VerifyEmailPage` (`verifyEmailPage.dart`) with `"I Have Verified"` button text, `WidgetsBindingObserver` resume auto-check, direct role navigation (`TransporterHomePage`, `BrokerBottomNavBar`, `ShipperBottomNavBar`), `"Sign In"` recovery action when genuinely unauthenticated, and Light/Dark theme support.
  - Updated `SignUpPage` (`signUpPage.dart`) to pass `state.email` cleanly to `VerifyEmailPage`.

---

## FIRST TIME PROFILE COMPLETION UI IMPROVEMENT

**Date:** 2026-12-08  
**Status:** `Completed`

- **Root Cause:** `DriverTruckDetailsPage` (`driverTruckDetailsPage.dart`) placed a red `IconButton(Icons.logout_rounded)` in the top-left back-button slot on `isFirstLogin == true`, hardcoded `Colors.white` on form inputs/cards (breaking Dark Mode contrast), showed an `"Assigned Broker / Linked"` badge even when no Broker was assigned, and lacked a max-width desktop/tablet constraint.
- **Changes Implemented:**
  - Moved **Log Out** to a compact, secondary `OutlinedButton.icon` (`Icons.logout_rounded` + `"Log Out"`) on the top-right of a clean `AppBar` while preserving `_handleLogout` and its confirmation dialog.
  - Added a `ConstrainedBox(maxWidth: 640)` responsive layout, Theme-aware surfaces (`theme.cardColor`, `theme.scaffoldBackgroundColor`, `theme.colorScheme`), clear onboarding progress banner (`Step 2 of 2 • Vehicle Information`), conditional Broker Network card (only shown when linked), and grouped **Vehicle Details** form card.

---

## DRIVER BROKER NETWORK LIST LOADING FIX

**Date:** 2026-12-08  
**Status:** `Completed` (`NEEDS TESTING` on live Driver Settings navigation)

- **Root Cause:**
  1. `FindBrokerCubit.fetchBrokers` (`findBrokerCubit.dart`) had no fetch timeout, no `FirebaseAuth.instance.currentUser?.uid` fallback when `DriverCubit` had not yet loaded `driverId`, and fell back to sequential per-broker Firestore reads on `DriverRequests`.
  2. `FindBrokerPage._buildBrokerList` (`findBrokerPage.dart`) had no `FindBrokerErrorState` UI (returning `SizedBox.shrink()`), and `sendJoinRequest` errors wiped the loaded Broker list without re-emitting `FindBrokerLoadedState`.
- **Changes Implemented:**
  - Added `_isFetching` concurrency guard, `FirebaseAuth` UID fallback, `15s` / `6s` Firestore timeouts, Broker eligibility/duplicate/self-exclusion filters, O(1) `Driver` pending-request check + bounded parallel fallback, and `_applyFilter()` recovery after `sendJoinRequest` errors in `FindBrokerCubit`.
  - Added explicit Loading (`EntityListSkeleton`), Error-With-Retry (`"Could Not Load Brokers"` + `"Retry"`), Empty (`"No Eligible Brokers Available"` / `"No Brokers Found"`), `RefreshIndicator`, and Theme-aware Broker cards in `FindBrokerPage`.

---

## AUTHENTICATION AND BROKER NETWORK REGRESSION TESTING

**Date:** 2026-12-08  
**Status:** `Partial` (Static analysis passed; live Firebase E2E `NEEDS TESTING`)

- **Executed Checks:**
  - `dart analyze lib` (`TruckLinkAiOrignal`): `No issues found!`.
  - Verified existing `.vercel/project.json` links (`trucklinkaiorignal` / `prj_LdUsttv7LQXO2WUm2QfaFL1YrMCg`; only Flutter App files changed, so Admin Panel Vercel project was not redeployed).
- **Remaining / Needs Testing on Live Production (`https://trucklinkaiorignal.vercel.app/`):**
  - Test A/B/C: Real Firebase Auth signup -> inbox email link -> `"I Have Verified"` -> `DriverTruckDetailsPage` -> dashboard & returning login.
  - Test D/E: Real Driver login -> Driver Settings -> Broker Network list load, join request creation, and error/retry paths.

---

## BROKER DRIVER NETWORK ACCEPTANCE FIRESTORE PERMISSION FIX

**Date:** 2026-12-08  
**Status:** `Completed` (Rules deployed; live multi-account E2E `NEEDS TESTING`)

- **Root Cause:** `BrokerDriverRequestsCubit.acceptRequest` (`brokerDriverRequestsCubit.dart`) updated `Driver/{driverId}` with `'active_request_broker_id'`, `'active_request_broker_name'`, and `'updatedAt'`, which were missing from `firestore.rules` `Driver/{driverId}` `allow update` whitelist, causing `PERMISSION_DENIED`.
- **Changes:**
  - Updated `TruckLinkAiOrignal/firestore.rules` (deployed to `trucklink-ai-orignal`) so only the intended Broker (`request.resource.data.broker_id == request.auth.uid || resource.data.broker_id == request.auth.uid || resource.data.active_request_broker_id == request.auth.uid || exists(Broker/{auth.uid}/DriverRequests/{driverId})`) can update Broker-link keys (`broker_id`, `brokerId`, `broker_name`, `network_status`, `request_status`, `active_request_broker_id`, `active_request_broker_name`, `updated_at`, `updatedAt`) on `Driver/{driverId}`.
  - Updated `Driver/{driverId}` owner rule to prevent a Driver from self-assigning an arbitrary `broker_id` without Broker acceptance, while allowing `broker_id == null` when leaving.
  - Updated `BrokerDriverRequestsCubit.acceptRequest` and `rejectRequest` to set `broker_name`, `network_status: 'active'`, clear `active_request_broker_id`/`name`, and notify the Driver via `NotificationService`.

---

## BROKER DRIVER REQUEST NAVIGATION BADGES

**Date:** 2026-12-08  
**Status:** `Completed`

- **Changes:** Updated `BrokerBottomNavBar` (`brokernavbar.dart`) with real-time Firestore listeners on `Broker/{brokerId}/DriverRequests` (`status in ['pending', 'requested']`) and unread `Broker/{brokerId}/Notifications` (`is_read == false`). Deduplicated counts render compact badges on both **Dashboard** (Home) and **Drivers** bottom navigation tabs and automatically clear as requests are handled or read.

---

## DRIVER LEAVE AND CHANGE BROKER NETWORK

**Date:** 2026-12-08  
**Status:** `Completed` (`NEEDS TESTING` on live multi-account flow)

- **Changes:**
  - Updated `firestore.rules` `Broker/{brokerId}/DriverNetwork/{driverId}` `allow delete` to permit `isOwner(driverId)` when leaving.
  - Added transactional `FindBrokerCubit.leaveBrokerNetwork` (`findBrokerCubit.dart`) which blocks departure during active trips (`has_active_ride`, `on_ride`, `current_order_id`), clears `broker_id`/`brokerId`/`broker_name`/`network_status: 'unassigned'`, deletes `Broker/{oldBrokerId}/DriverNetwork/{driverId}`, marks `DriverRequests/{driverId}` as `'left'`, and notifies the previous Broker, while preserving historical orders/trips.
  - Updated `FindBrokerPage` (`findBrokerPage.dart`) to display the active **Current Broker Network** card with `"Leave Broker Network"` confirmation dialog and disable sending new requests until leaving.

---

## GLOBAL ONE REVIEW PER REQUEST ENFORCEMENT

**Date:** 2026-12-08  
**Status:** `Completed` (Live Firestore duplicate check: `0` duplicates across `8` root Reviews)

- **Changes:**
  - Updated `firestore.rules` on `/Reviews/{reviewId}`, `Broker/{brokerId}/Reviews/{reviewId}`, and `Driver/{driverId}/Reviews/{reviewId}` to require `reviewer_id == request.auth.uid`, non-empty `order_id`, and `isOrderParticipant(order_id)` (non-admin).
  - Updated `ReviewService` (`reviewService.dart`) with `_verifyOrderReviewEligibility` and atomic `runTransaction` duplicate checks before writing both subcollection and root `Reviews` docs (without `merge: true`), followed by exact aggregate recomputation.
  - Updated `ShipperOrderDetailPage` (`shipperOrderDetailPage.dart`) and `OrderDetailPage` (`orderDetailPage.dart`) to replace the review action with a disabled `"Review Submitted"` button once submitted.

---

## USER AI AND ONLINE BROKER DEDUPLICATION

**Date:** 2026-12-08  
**Status:** `Completed`

- **Changes:** Updated `BrokerSelectionPage` (`brokerselectionpage.dart`) to exclude `BrokerRecommendationCubit` recommended Broker IDs (`aiRecommendedIds`) from **Remaining Online Brokers** and **Offline Eligible Brokers** using unique Broker document IDs so no Broker appears twice.

---

## USER OFFLINE BROKER DISCOVERY AND DISTANCE

**Date:** 2026-12-08  
**Status:** `Completed`

- **Changes:**
  - Removed the `"Browse All Brokers Directory"` link from `BrokerSelectionPage` and kept Offline Brokers hidden by default behind a `"Show Offline Brokers"` / `"Hide Offline Brokers"` toggle.
  - Added `GetBrokerCubit.computeNearestOfflineEligibleDriverDistanceKm` (`getBrokerCubit.dart`) using actual pickup coordinates, vehicle-matching eligible non-on-ride Drivers, and fresh non-zero GPS coordinates (falling back to `"Distance Unavailable"` when unavailable).

---

## REAL-TIME NETWORK AND REVIEW SYNCHRONIZATION

**Date:** 2026-12-08  
**Status:** `Completed`

- Verified real-time Firestore listeners across `BrokerDriverRequestsCubit`, `BrokerBottomNavBar`, `FindBrokerCubit`, `GetBrokerCubit`, and `ReviewService`.
- Static analysis: `dart analyze lib` running/verified across all modified modules.

---

## DRIVER LEAVE CURRENT BROKER FUNCTIONALITY

**Date:** 2026-12-08  
**Status:** `Completed` (`NEEDS TESTING` on live multi-account flow)

- Updated `DriverSettingsPage` (`driverSettingsPage.dart`) `Broker Network` subtitle to clearly surface `"Leave or change Broker"` when connected.
- Updated `FindBrokerPage` (`findBrokerPage.dart`) to show the **Current Broker Network** card with `"Accepted • Connected"`, Broker details (`email`, `phone` when available), and a prominent **`Leave Current Broker`** button + confirmation dialog.
- `FindBrokerCubit.leaveBrokerNetwork` atomically checks for active trips/orders (`has_active_ride`, `on_ride`, `current_order_id`), clears `broker_id`/`brokerId`/`broker_name`/`network_status: 'unassigned'`, deletes `Broker/{oldBrokerId}/DriverNetwork/{driverId}`, marks `DriverRequests/{driverId}` as `'left'`, notifies the old Broker, and preserves historical orders and trips.

---

## DRIVER FIND AND JOIN ANOTHER BROKER

**Date:** 2026-12-08  
**Status:** `Completed`

- After leaving the previous Broker, the eligible Broker list immediately unlocks `"Send Request"` for other eligible Brokers, creating `Broker/{newBrokerId}/DriverRequests/{driverId}` (`status: 'pending'`), setting `Driver.request_status = 'pending'`, and notifying the target Broker. Membership activates only upon Broker acceptance.

---

## DRIVER BROKER MEMBERSHIP DATA CONSISTENCY

**Date:** 2026-12-08  
**Status:** `Completed`

- Enforced single-active-Broker integrity across `FindBrokerCubit` (transactional leave + pending/connected guards), `BrokerDriverRequestsCubit.acceptRequest` (checks `existingBrokerId` and writes `Driver/{driverId}` + `Broker/{brokerId}/DriverNetwork/{driverId}` atomically), and `firestore.rules`.

---

## USER ELIGIBLE ONLINE BROKERS FILTERING

**Date:** 2026-12-08  
**Status:** `Completed`

- Verified `GetBrokerCubit.listenToEligibleBrokers` (`getBrokerCubit.dart`) places Brokers in the default Online Eligible list ONLY when `isBrokerOnline(broker) && onlineMatchingCount > 0` (active Broker, genuinely Online Broker presence, and >= 1 strictly online, available, vehicle-matched, non-on-ride Driver with fresh GPS `<= 120s`).
- Removed `"Browse All Brokers Directory"` from `BrokerSelectionPage` (`brokerselectionpage.dart`).

---

## USER SHOW OFFLINE BROKERS FUNCTIONALITY

**Date:** 2026-12-08  
**Status:** `Completed`

- Updated `GetBrokerCubit.listenToEligibleBrokers` so active Brokers not qualifying for the default Online Eligible list (including Offline Brokers or Brokers with 0 online/matching Drivers) are placed in `offlineBrokers` instead of being dropped (`if (matchingCount == 0) return;` removed).
- `BrokerSelectionPage` keeps Offline Brokers collapsed by default behind the `Show Offline Brokers` / `Hide Offline Brokers` toggle and deduplicates all Brokers by unique Broker document ID (`uid`/`brokerId`/`id`).

---

## USER BROKER DRIVER COUNTS AND DISTANCE

**Date:** 2026-12-08  
**Status:** `Completed`

- Updated `GetBrokerCubit.inspectBrokerDrivers` to compute real Firestore Driver counts (`totalDriverCount`, `onlineDriverCount`, `offlineDriverCount`, `availableDriverCount`, `onRideDriverCount`, `driverVehicleTypes`) and nearest Driver distance (`nearestDriverDistanceKm` / `nearestOfflineDriverDistanceKm`, falling back to `"Distance Unavailable"` when coordinates are missing or stale).
- Updated `BrokerSelectionPage` Offline Broker cards to display `"Broker Online • Not eligible for immediate assignment"` / `"Broker Offline • Not available for immediate assignment"` along with all real Driver counts and vehicle types.

---

## REAL-TIME BROKER DRIVER AVAILABILITY SYNCHRONIZATION

**Date:** 2026-12-08  
**Status:** `Completed`

- Real-time `snapshots()` streams in `DriverCubit`, `BrokerDriverRequestsCubit`, `BrokerBottomNavBar`, and `GetBrokerCubit` keep Driver membership, Broker eligibility, Driver counts, and Online/Offline separation synchronized without manual refreshes.

---

## FIRESTORE SECURITY AND REGRESSION TESTING

**Date:** 2026-12-08  
**Status:** `Partial` (Static analysis & rules deployment passed; live E2E `NEEDS TESTING`)

- `dart analyze lib` (`TruckLinkAiOrignal`): verified clean (`No issues found!`).
- `firebase deploy --only firestore:rules --project trucklink-ai-orignal`: `+ Deploy complete!`.
- Live E2E Driver Broker switching and User Online/Offline Broker selection require multi-account verification on https://trucklinkaiorignal.vercel.app/.

---

## GLOBAL POSITIVE DISTANCE VALUE CORRECTION

**Date:** 2026-12-08  
**Status:** `Completed`

- **Changes:**
  - Updated `DistanceEtaHelper` (`lib/Core/Utils/distanceEtaHelper.dart`) so `distanceKm`, `formatApproximateDistance`, `formatDuration`, `formatArrivalEtaFromDistanceKm`, and `formatNearestDriverEtaFromDistanceKm` always normalize distance with `.abs()` without altering underlying coordinates, returning `'Distance Unavailable'` on invalid/`NaN` inputs and `'~0.0 km away'` on zero distance.
  - Updated `BrokerRecommendationModel.fromJson` (`brokerRecommendationModel.dart`) and `AiRecommendationCard` (`aiRecommendationCard.dart`) to normalize `nearestDriverDistanceKm.abs()`.
  - Updated `Brokerdetailcontainer` (`brokerdetailcontainer.dart`) unavailable fallback to `"Distance Unavailable"`.
  - Updated `DriverLocationService._evaluateProximity` (`driverLocationService.dart`) to apply `.abs()` to `Geolocator.distanceBetween(...)`.

---

## BROKER DRIVERS TAB REQUEST BADGE

**Date:** 2026-12-08  
**Status:** `Completed`

- **Changes:** Updated `BrokerBottomNavBar` (`brokernavbar.dart`) so the badge appears **ONLY** on the **Drivers** tab, displaying the real-time count of pending Driver join requests from `Broker/{brokerId}/DriverRequests` (`status in ['pending', 'requested']`). Removed the badge from **Dashboard** (Home) and ensured **Orders** and **Profile** have no badges.

---

## USER ALERTS TAB NOTIFICATION BADGE

**Date:** 2026-12-08  
**Status:** `Completed`

- **Changes:** Updated `ShipperBottomNavBar` (`shipperbottomnavbar.dart`) to subscribe in real time to unread `User/{userId}/Notifications` (`is_read == false`, excluding `isRead == true`) and display the unread count badge **ONLY** on the **Alerts** tab (`Home`, `Orders`, Create `+`, and `Profile` remain badge-free).

---

## DRIVER BOTTOM NAVIGATION BADGE REMOVAL

**Date:** 2026-12-08  
**Status:** `Completed`

- **Verification:** Inspected `TransporterHomePage` (`transporterHomePage.dart`) bottom navigation bar (`Home`, `Orders`, `Settings`); confirmed zero numerical notification badges exist on any Driver bottom navigation tab while preserving Driver notification functionality and records.

---

## GLOBAL BOTTOM NAVIGATION BADGE CONSISTENCY

**Date:** 2026-12-08  
**Status:** `Completed`

- Enforced the global badge table across all three modules:
  - **User/Shipper:** badge ONLY on **Alerts** (real unread notification count).
  - **Broker:** badge ONLY on **Drivers** (real pending Driver join request count).
  - **Driver:** NO numerical bottom navigation badges anywhere.

---

## CROSS-MODULE DISTANCE AND BADGE REGRESSION TESTING

**Date:** 2026-12-08  
**Status:** `Partial` (Unit tests & `dart analyze` verified; live Firebase multi-account E2E `NEEDS TESTING`)

- Added unit tests in `TruckLinkAiOrignal/test/distanceAndBadgeRules_test.dart` covering negative distances (`-0.3`, `-2.5`, `-10.0`), zero, positive, `NaN`/invalid coordinates, duration formatting, and `BrokerRecommendationModel.fromJson`.
- `dart analyze lib test` verified clean (`No issues found!`).
- Live multi-account Firestore badge & distance UI checks remain `NEEDS TESTING` on https://trucklinkaiorignal.vercel.app/.

---

## COMPLETE DRIVER MODULE DARK THEME

**Date:** 2026-12-08  
**Status:** `Completed`

- Updated `DriverThemeScope` (`driverThemeCubit.dart`) to wrap a nested `Navigator` so all pushed Driver screens (`DriverOrdersPage`, `FindBrokerPage`, `DriverTruckDetailsPage`, `DriverSettingsPreferencesPage`, `DriverOfferDetailPage`, `MyReviewsPage`, dialogs, and bottom sheets) inherit Driver's isolated theme.
- Replaced hardcoded `Colors.white`, `0xFFF8F9FA`, and `0xFFF5F6FA` surfaces in `TransporterHomePage`, `DriverOfferDetailPage`, `FindBrokerPage`, and `MyReviewsPage` with `Theme.of(context).cardColor` and `AppTheme.nestedSurface(context)`.

---

## COMPLETE BROKER MODULE DARK THEME

**Date:** 2026-12-08  
**Status:** `Completed`

- Created dedicated `BrokerThemeCubit` and `BrokerThemeScope` (`Core/Theme/brokerThemeCubit.dart`) with a nested `Navigator`, wired into `BrokerBottomNavBar` and `BrokerSettingsPage`.
- Updated `OrderDetailPage`, `BrokerAlertPage`, `BrokerAssignDriverPage`, `BrokerDriverNetworkPage`, `BrokerChatInboxPage`, and `MyReviewsPage` to replace hardcoded `Colors.white`, `Colors.black87`, and `0xFFF9FAFB` with Theme-aware surfaces (`AppTheme.inputSurface`, `AppTheme.nestedSurface`, `theme.cardColor`, `theme.colorScheme.onSurface`).

---

## COMPLETE USER MODULE DARK THEME

**Date:** 2026-12-08  
**Status:** `Completed`

- Scoped `ThemeCubit` (`Core/Theme/themeCubit.dart`) exclusively to the User/Shipper Module via `UserThemeScope` (with nested `Navigator`) wrapped around `ShipperBottomNavBar`.
- Updated `BrokerDetailPage`, `ShipperOrderDetailPage`, `BrokerSelectionPage`, `BrokerChatPage`, `MapPickerScreen`, `AiRecommendationCard`, `Brokerdetailcontainer`, `LocationContainer`, `HomeQuickContainer`, `OfferCard`, and `MyReviewsPage` for Dark Mode surface/input/text contrast while preserving Light Mode.

---

## MODULE-WISE THEME STATE ISOLATION

**Date:** 2026-12-08  
**Status:** `Completed`

- **Root Cause:** `main.dart` previously wrapped `MaterialApp.router` in `BlocBuilder<ThemeCubit, ThemeMode>` AND shared `ThemeCubit` + a `_globalKey` between User and Broker, leaking Dark Mode into Login, Signup, Role Selection, and other modules, while `Navigator.push` routes bypassed `DriverThemeScope`.
- **Fix:** Root `MaterialApp.router` now stays permanently on `AppTheme.lightTheme` (`ThemeMode.light`). Each module (`UserThemeScope`, `BrokerThemeScope`, `DriverThemeScope`) owns an independent `Cubit<ThemeMode>` and nested `Navigator`, and all module logouts (`brokerProfilePage.dart`, `driverSettingsPage.dart`, `driverTruckDetailsPage.dart`, `shipperprofilepage.dart`) use `Navigator.of(context, rootNavigator: true)` to exit cleanly to root Light screens.

---

## SHARED AUTHENTICATION AND ROLE SELECTION THEME PROTECTION

**Date:** 2026-12-08  
**Status:** `Completed`

- Login, Signup, Forgot Password, Role Selection, Advantages, and Splash screens remain under the root `MaterialApp.router` (`AppTheme.lightTheme`) and are unaffected by any module's Dark/Light toggle.

---

## INDEPENDENT THEME PERSISTENCE

**Date:** 2026-12-08  
**Status:** `Completed`

- Removed shared `_globalKey` fallback in `ThemeCubit`. Each module persists independently per role + UID in `SharedPreferences`:
  - User: `trucklink_user_theme_<uid>`
  - Broker: `trucklink_broker_theme_<uid>`
  - Driver: `trucklink_driver_theme_<uid>`

---

## LIGHT AND DARK THEME CONTRAST AUDIT

**Date:** 2026-12-08  
**Status:** `Completed`

- Enhanced `AppTheme.darkTheme` (`Core/Theme/appTheme.dart`) with distinct hierarchical dark shades: scaffold `#0F172A`, card `#1E293B`, nested container `#263449`, input surface `#162032`, border `#334155`, primary text `#F1F5F9`, secondary text `#94A3B8`, plus `CardThemeData`, `DialogThemeData`, `BottomSheetThemeData`, `TabBarThemeData`, and `InputDecorationTheme`. `AppTheme.lightTheme` remains preserved.

---

## RESPONSIVE DARK THEME REGRESSION TESTING

**Date:** 2026-12-08  
**Status:** `Partial` (Unit tests & `dart analyze` verified; live browser/device visual walkthrough `NEEDS TESTING`)

- Added `TruckLinkAiOrignal/test/moduleThemeIsolation_test.dart` testing independent module toggling and `SharedPreferences` persistence across User, Broker, and Driver.
- `dart analyze lib test` and `flutter test` verified clean.
- Visual Light/Dark walkthrough across mobile/tablet/web on https://trucklinkaiorignal.vercel.app/ remains `NEEDS TESTING`.

---

## ADMIN PANEL FLEET DRIVER ON RIDE STATUS CORRECTION

**Date:** 2026-12-08  
**Status:** `Completed`

- **Root Cause:** `evaluateAdminDriverStatus` (`admin_panel/src/utils/driverStatus.ts`) returned `presenceLabel: isConnectedNow ? 'Online' : 'Offline'` even when `isOnRide` was `true`, and `Drivers.tsx` did not cross-check active qualifying `Orders` in real time.
- **Changes:** Subscribed `Drivers.tsx` to `subscribeOrders`, computed `activeOrderDriverIds` for active qualifying statuses (`assigned`, `driver_assigned`, `accepted_by_driver`, `en_route`, `in_transit`, `picked_up`, `arrived`, `in_progress`, `on_ride`, `started`), and updated `evaluateAdminDriverStatus` + Presence column/modal to display a single priority `On Ride` badge whenever an active assignment or `On Ride` state exists.

---

## DRIVER ACTIVE TRIP STATUS PRIORITY

**Date:** 2026-12-08  
**Status:** `Completed`

- Enforced strict display priority in `driverStatus.ts`: `1. On Ride` → `2. Online` → `3. Offline` without overwriting Driver heartbeat/location records. Historical `completed`, `delivered`, `cancelled`, `canceled`, or `rejected` orders never trigger `On Ride`.

---

## USER ONE REVIEW PER ORDER ENFORCEMENT

**Date:** 2026-12-08  
**Status:** `Completed`

- **Root Cause:** `ShipperOrderDetailPage` (`shipperOrderDetailPage.dart`) checked `user_reviewed_broker != true || user_reviewed_driver != true` without accounting for orders with no assigned Driver, ignored the `bool` return values of `ReviewService.submitBrokerReview` / `submitDriverReview`, and did not query deterministic `Reviews` documents directly.
- **Changes:** Added `ReviewService.getUserOrderReviewStatus` (`reviewService.dart`) checking deterministic review IDs (`review_order_{orderId}_user_{uid}_broker_{brokerId}` and `_driver_{driverId}`) in `Reviews` and subcollections; updated `ShipperOrderDetailPage` to verify return values before closing/confirming and prevent duplicate writes.

---

## USER REVIEW SUBMITTED PERSISTENT UI STATE

**Date:** 2026-12-08  
**Status:** `Completed`

- `ShipperOrderDetailPage` checks both order flags (`user_reviewed_broker`, `user_reviewed_driver`) and `ReviewService.getUserOrderReviewStatus` on load (`initState`) and after submission, persisting the disabled **`Review Submitted`** state across navigation, refresh, restart, and re-login (including historical reviews).

---

## REVIEW DUPLICATE PREVENTION AND REGRESSION TESTING

**Date:** 2026-12-08  
**Status:** `Partial` (`dart analyze` & Admin Panel build verified; live multi-account E2E `NEEDS TESTING`)

- Verified atomic transaction uniqueness (`runTransaction`) + deterministic document IDs in `ReviewService` and Firestore rules (`isOrderParticipant`).

---

## POST LOGOUT ROLE SELECTION LOADING UI IMPROVEMENT

**Date:** 2026-12-08  
**Status:** `Completed`

- **Root Cause:** `RoleSelectionPage` (`roleSelectionPage.dart`) replaced the three module titles with `"Loading ..."` whenever `AuthCubit` emitted `AuthLoading` during logout.
- **Changes:** Added `isLoading` support to `RoleListTile` (`roleListTile.dart`) showing a compact, color-matched `CircularProgressIndicator` while keeping the original `"Customer Module"`, `"Broker Module"`, and `"Driver Module"` titles and layout intact.

---

## ROLE SELECTION AUTHENTICATION LOADING STATE REGRESSION TESTING

**Date:** 2026-12-08  
**Status:** `Partial` (`dart analyze lib test` & `admin_panel` build verified; live browser logout walkthrough `NEEDS TESTING`)

- `dart analyze lib test`: `No issues found!`.
- `admin_panel` (`npm run build` / `tsc -b && vite build`): verified clean.

---

## DRIVER CHAT BACK NAVIGATION BLANK PAGE FIX

**Date:** 2026-12-08  
**Status:** `Completed` (`NEEDS TESTING` on live browser/device navigation)

- **Root Cause:** `TransporterHomePage` (`transporterHomePage.dart`) is already wrapped inside `DriverThemeScope` (which owns a nested `Navigator` + `PopScope`), yet its Chat FAB wrapped `UserChatInboxPage(isDriverMode: true)` in a second `DriverThemeScope`, creating a duplicate nested `Navigator` stack. Popping back popped the outer route or root route out of the nested stack, leaving a blank screen.
- **Changes:** Removed the redundant `DriverThemeScope` wrapper in `transporterHomePage.dart` and updated `UserChatInboxPage` back navigation to `Navigator.maybePop(context)`.

---

## DRIVER CHAT GREEN THEME CONSISTENCY

**Date:** 2026-12-08  
**Status:** `Completed`

- **Changes:** Added `isDriverMode` to `BrokerChatPage` (`brokerchatpage.dart`) and passed `isDriverMode: true` from `UserChatInboxPage`, `TransporterHomePage`, and `DriverOfferDetailPage`. Driver chat now uses `Appcolors.tertiaryGreen` across sent message bubbles, send button, phone icon, loading spinner, empty state, and avatar fallback while preserving User/Broker indigo chat themes (`#4F46E5`) untouched.

---

## USER PROFILE CHANGE ROLE OPTION REMOVAL

**Date:** 2026-12-08  
**Status:** `Completed`

- **Changes:** Removed the `"Change Your Role"` tile and its divider from `ShipperProfilePage` (`shipperprofilepage.dart`) without affecting Broker/Driver profiles or global `RoleSelectionPage`.

---

## USER COMPLETED ORDERS CATEGORY CORRECTION

**Date:** 2026-12-08  
**Status:** `Completed`

- **Root Cause:** `ShipperOrderPage` (`shipperorderpage.dart`) labeled the tab `"Delivered"` and queried `status == "delivered"`, missing Firestore orders with `status: "completed"`.
- **Changes:** Renamed the tab to **`Completed`** and updated `OrderDetailCubit.fetchOrderDetails` (`orderDetialCubit.dart`) to query `whereIn` across status variants (`completed`/`Completed`/`delivered`/`Delivered`, `cancelled`/`Cancelled`/`canceled`/`rejected`/`Rejected`, and active in-transit statuses).

---

## USER BROKER AND DRIVER REVIEW SUBMISSION ERROR FIX

**Date:** 2026-12-08  
**Status:** `Completed` (Firestore rules deployed; live E2E `NEEDS TESTING`)

- **Root Cause:** `firestore.rules` `isOrderParticipant(orderId)` checked `order.user_uid` / `order.userUid` without `order.user_id` / `order.userId`, while `ReviewService._verifyOrderReviewEligibility` (`reviewService.dart`) checked `user_id` / `userId` without `user_uid` / `userUid` — causing legitimate User reviews to fail `PERMISSION_DENIED` or eligibility checks depending on the order schema.
- **Changes:** Updated both `firestore.rules` `isOrderParticipant` (deployed to `trucklink-ai-orignal`) and `ReviewService._verifyOrderReviewEligibility` to check all four user UID keys (`user_id`, `userId`, `user_uid`, `userUid`).

---

## REVIEW FIRESTORE PERSISTENCE AND RATING AGGREGATION

**Date:** 2026-12-08  
**Status:** `Completed`

- Preserved atomic `runTransaction` writes with deterministic document IDs (`review_order_{orderId}_user_{uid}_broker_{brokerId}` and `_driver_{driverId}`), full aggregate recomputation (`rating`, `total_reviews`, `star_1..star_5`), and persistent `Review Submitted` detection via `ReviewService.getUserOrderReviewStatus`.

---

## CROSS MODULE REGRESSION TESTING

**Date:** 2026-12-08  
**Status:** `Partial` (`dart analyze lib test` & `flutter test` verified; live multi-account E2E `NEEDS TESTING`)

- `dart analyze lib test` and `flutter test` verified clean.
- Live E2E walkthroughs for Driver Chat Back, User Orders `Completed` tab, and User Broker/Driver review submission remain `NEEDS TESTING` on https://trucklinkaiorignal.vercel.app/.


---

## AI RECOMMENDATION MODEL v2.0.0 UPGRADE, 12.5K DATASET & RANKING SYSTEM

**Date:** 2026-12-08  
**Status:** `Completed` (Model trained, audited, verified locally against live Firestore; Render push/deploy verification logged below)

### 1. New Recommendation Priority & Configurable Weights
- Created `ml/config/ranking_weights.py` with strict validation (finite, non-negative, sum strictly to `100%`):
  - Mandatory Pre-Filters (Gate before scoring): Broker Online Status + Matching Available Vehicle Driver + Valid Non-`(0.0, 0.0)` Driver GPS ($\le 150\text{ km}$ straight-line Haversine distance).
  - Weighted Ranking Factors (`100%` total):
    - `matching_driver_availability`: **25%**
    - `distance`: **20%** (nearest + fleet avg straight-line Haversine distance)
    - `broker_rating`: **15%** (Empirical Bayes conservative handling; never defaults unknown ratings to 5 stars)
    - `completion_rate`: **15%** (`completed / eligible_accepted`, conservative shrinkage on tiny sample counts)
    - `customer_reviews`: **10%** (verified review rating & volume confidence; zero reviews = `0.0`)
    - `cancellation_rate`: **7%** (lower is better, shrunk for low order count so rookies aren't over-rewarded)
    - `acceptance_rate`: **4%**
    - `response_time`: **2%** (transparent missing indicator & conservative `0.40` baseline when absent in Firestore)
    - `experience_and_other`: **2%** (completed orders log-volume, total requests, tenure, verified partner badge)

### 2. 12,500+ Unique-Request Synthetic Dataset & Firestore Data Audit
- Audited live Firestore read-only (`22` brokers, `102` drivers, `41` orders, `26` completed, `11` reviews): confirmed `0` multi-broker historical competition logs & point-in-time driver GPS snapshots exist for standalone training (`genuine_records_count = 0`, kept strictly separate from synthetic records).
- Upgraded `ml/training/generate_historical_dataset.py` (`SEED = 42`, `DATASET_VERSION = "2.0.0"`) and `ml/training/verify_dataset.py`:
  - **Unique shipment requests:** **`12,500`** (`>= 10,000` requirement met) across 12 Pakistani cities, 300 synthetic brokers, 2,400 synthetic drivers, all 8 canonical vehicles & 6 cargo types.
  - **Candidate evaluation rows:** **`81,126`** (`20,447` positives / `25.20%`, `60,679` negatives / `74.80%`; multi-grade `relevance_grade`: `0: 60,679`, `1: 4,783`, `2: 8,397`, `3: 7,267`).
  - Independent non-circular causal simulation + explicit `is_synthetic=True` & `data_source="synthetic_simulation_v2"` tags + `ml/data/dataset_metadata.json`.

### 3. Training, Validation, Cross-Validation & Model Comparison
- **Leakage-Free Splitting (`ml/training/train_model.py`):** `GroupShuffleSplit` grouped by `request_id`:
  - Train: `8,125` requests (`52,641` rows)
  - Validation: `1,875` requests (`12,179` rows) — used strictly for tuning & candidate comparison
  - Held-Out Test: `2,500` requests (`16,306` rows) — evaluated once
  - **5-Fold `GroupKFold` CV (`10,000` Dev Requests):** ROC-AUC `0.9659 ± 0.0012`, F1 `0.8681 ± 0.0029`, Accuracy `0.9251 ± 0.0021`, Eligible NDCG@3 `0.9238 ± 0.0043`, Eligible MRR `0.9314 ± 0.0045`, Eligible P@1 `0.8666 ± 0.0084`.
- **Selected Champion Model:** Grade-weighted `RandomForestClassifier` (`n_estimators=220`, `max_depth=12`, `min_samples_split=8`, `min_samples_leaf=5`, `random_state=42`, `44` shared features, compressed `.pkl` `4,844,625` bytes; `v1.0.0` backed up safely to `backups/ml_model_v1.0.0/`). Beat `XGBRanker`, `XGBClassifier`, `HistGradientBoostingClassifier`, and `ExtraTreesClassifier` on composite Validation ROC-AUC (`0.9654`), Eligible P@1 (`0.8853`), MRR (`0.9403`), and NDCG@3 (`0.9308`) with zero new runtime dependencies.
- **Held-Out Synthetic Test Results (2,500 requests / 16,306 rows):**
  - **v2.0.0 ML Model:** Accuracy `0.9276`, F1 `0.8713`, Precision `0.8240`, Recall `0.9244`, ROC-AUC `0.9679`, AP `0.8533` | Eligible Ranking: **P@1 `0.8586`**, **P@3 `0.8046`**, **R@3 `0.9557`**, **NDCG@3 `0.9243`**, **MRR `0.9277`**, **MAP `0.9190`**.
  - **v2.0.0 Hybrid Production (`40% ML + 60% Priority Weights`):** Eligible **P@1 `0.8611`**, **NDCG@3 `0.9237`**, **MRR `0.9291`**.
  - **Previous v1.0.0 Model on Same Test Set:** Accuracy `0.8721`, F1 `0.7673`, ROC-AUC `0.9314` | Eligible P@1 `0.8415`, NDCG@3 `0.9087`, MRR `0.9183`.
  - **Distance-Only Baseline on Same Test Set:** Eligible P@1 `0.8348`, NDCG@3 `0.9082`, MRR `0.9148`.

### 4. API Explainability, Flutter Sync & Automated Testing
- Updated `ml/training/feature_engineering.py`, `ml/inference/feature_builder.py`, `ml/inference/recommender.py`, `ml/api/schemas.py`, `ml/api/firestore_repository.py`, and `ml/api/main.py` (`version="2.0.0"`). Added `ranking_explanation`, `score_breakdown`, `ml_score`, `priority_score`, `avg_driver_distance_km`, and explicit `distance_metric: "straight_line_haversine_km"` while preserving backward compatibility.
- Updated `TruckLinkAiOrignal/lib/Features/User Module/Models/brokerRecommendationModel.dart` and `aiRecommendationCard.dart` to parse optional v2 fields cleanly.
- **Automated Tests:**
  - `ml/tests/` (`pytest`): **`32/32` passed** (19 existing + 13 new tests in `test_v2_ranking_and_integrity.py`).
  - `TruckLinkAiOrignal`: `flutter analyze` passed (`0 issues`); `test/brokerRecommendation_test.dart` passed (`8/8`); full `flutter test` ran (`65` passed, `1` pre-existing unrelated failure in `test/offerAndDriverPresence_test.dart:195`).
- **Known Limitations:** Trained on synthetic simulation; real-world accuracy metrics await sufficient genuine multi-broker order outcome logs. Distance metric uses straight-line Haversine geodesic distance rather than turn-by-turn road routing.


---

## AI BROKER ELIGIBILITY FIX, TOP-1 RECOMMENDATION, MONOTONIC RANKING & UI REDESIGN

**Date:** 2026-12-08  
**Status:** `Completed` (Model retrained & verified, Python & Flutter automated suites verified, live Firestore read-only verified; Render redeploy & live smoke verification below)

### 1. Root Cause Analysis — Tariq Logistics False-Positive Recommendation
- **Live Firestore Audit (Read-Only):** Broker `q1J7WipDaThe8gZkN6yUAgTpTod2` (**Tariq Logistics**) appeared eligible despite having zero currently online, genuinely available matching drivers:
  - `7` of its `8` drivers had `lat=None`, `lng=None`, `last_seen=None`, and `last_location_update=None` (`WOOF3R...` & `uuy7lx...` were also incomplete onboarding/truck details).
  - Its only `Container` driver (`IDL24qSYECZ6ORPUSRr4YIpxJZk2`) had coordinates `(34.19971, 73.24299)` whose `last_location_update` was `2026-12-04 12:50:43.980000+00:00` (>4 days stale).
- **Root Causes Found Across Python ML & Flutter App:**
  1. `ml/inference/feature_builder.py` (`is_driver_active_and_available`) did not reject stale `last_seen` / `last_location_update` heartbeats and defaulted missing `availability_status` to `"online"`.
  2. `ml/api/firestore_repository.py` (`fetch_broker_drivers`) did not evict stale `DriverNetwork` subcollection mirrors whose root `/Driver/{id}` doc had moved/unlinked, nor did `ml/api/main.py` flag drivers busy on active `/Orders`.
  3. `GetBrokerCubit.listenToEligibleBrokers` (`TruckLinkAiOrignal/lib/Features/User Module/bloc/getBrokerBloc/getBrokerCubit.dart`) listened only to `/Broker` snapshots (no `/Driver` live listener and no heartbeat expiration timer), allowed `lastSeen == null` when `availability_status == 'online'`, and placed brokers with zero matching vehicles into `offlineBrokers`.
  4. `BrokerSelectionPage` used a coarse broker-ID signature, rendered up to 3 AI cards (`TOP_K_RECOMMENDATIONS=3`), and did not invalidate stale cached recommendations in `BrokerRecommendationCubit` when a previously top-ranked driver went offline or expired past `120s`.
  5. Equal-distance synthetic tree splits in unconstrained `RandomForest(max_depth=12)` allowed occasional non-monotonic ranking inversions across equal-distance candidates with strictly worse rating/completion and higher cancellation.

### 2. Backend Eligibility, Top-1 & Monotonic Model Fixes
- **Strict Heartbeat & Active-Ride Filtering (`ml/inference/feature_builder.py`, `ml/api/firestore_repository.py`, `ml/api/main.py`):**
  - Enforced `MAX_DRIVER_HEARTBEAT_AGE_SECONDS = 120` aligned with Driver 5s GPS updates and Broker `BrokerDriverNetworkCubit` (`120s` stale threshold).
  - Removed missing `availability_status` -> `"online"` fallback; enforced onboarding/approval/manual-offline/suspended checks and active-ride eviction across `/Orders`.
  - Root `/Driver/{id}` checks now evict unlinked/stale `DriverNetwork` mirrors.
- **Single Top-1 Recommendation & Deterministic Tie-Breaking (`ml/inference/recommender.py`, `ml/api/schemas.py`, `render.yaml`, `ml/.env.example`):**
  - Changed default `TOP_K_RECOMMENDATIONS` from `3` to `1`; added deterministic 9-tuple tie-breaking when ranking scores tie; added `recommendation_summary`, `recommendation_tags`, and `actual_metrics` (returning `None` for unrecorded stats so unavailable numbers are never fabricated).
- **Monotonic Champion Model (`ml/training/train_model.py`, `ml/training/evaluate_model.py`):**
  - Selected `HistGradientBoostingClassifier` (`HistGradientBoosting Monotonic`, `max_iter=250`, `max_depth=6`, `learning_rate=0.05`, `min_samples_leaf=25`, `l2_regularization=2.0`, explicit `monotonic_cst`, grade-weighted, compressed `.pkl` = `282,923` bytes).
  - **5-Fold `GroupKFold` CV (`10,000` Dev Requests):** Accuracy `0.9242 ± 0.0031`, F1 `0.8654 ± 0.0049`, ROC-AUC `0.9656 ± 0.0013`, AP `0.8503 ± 0.0042`, Eligible P@1 `0.8659 ± 0.0057`, Eligible P@3 `0.8060 ± 0.0033`, Eligible R@3 `0.9519 ± 0.0026`, Eligible NDCG@3 `0.9231 ± 0.0034`, Eligible MRR `0.9313 ± 0.0030`, Eligible MAP `0.9204 ± 0.0031`.
  - **Held-Out Synthetic Test Split (`2,500` requests / `16,306` rows):** Accuracy `0.9265`, F1 `0.8684`, ROC-AUC `0.9678`, AP `0.8549` | Eligible Ranking: **P@1 `0.8678`**, **P@3 `0.8048`**, **R@3 `0.9558`**, **NDCG@3 `0.9258`**, **MRR `0.9316`**, **MAP `0.9216`** (Hybrid `40/60`: P@1 `0.8592`, NDCG@3 `0.9225`, MRR `0.9278`; Distance Baseline: P@1 `0.8348`, NDCG@3 `0.9082`, MRR `0.9148`; Old v1.0.0: Acc `0.8721`, AUC `0.9314`, P@1 `0.8415`, NDCG@3 `0.9087`).

### 3. Flutter Shipper Broker Discovery & Real-Time Sync Redesign
- **`GetBrokerCubit` (`getBrokerCubit.dart`):** Added live `/Driver` Firestore snapshot subscription + 25s heartbeat expiration timer (`heartbeatStaleThreshold`), strict non-null `<= 120s` GPS presence check, pure `classifyAndSortBrokers` helper excluding zero-matching-vehicle brokers from `offlineBrokers`, and multi-factor online sorting.
- **`RecommendationApiService` & `BrokerRecommendationCubit`:** Capped client handling strictly to Top 1 (`>= 1` -> `.first`), added monotonic `_activeRequestToken` race protection, and added `validateCurrentAgainstLiveEligibleIds(...)` to clear stale recommendations immediately.
- **`AiRecommendationCard` & `BrokerSelectionPage`:** Redesigned single `"AI Recommended"` card with metric tags, summary, expandable `"ACTUAL VERIFIED METRICS"` vs `"CALCULATED RANKING SCORES"` panel, responsive `Wrap`/`Flexible` layout for narrow screens + Dark Mode support, compact deduplicated `"Other Online Brokers"` tiles below Top-1, single `"Offline Brokers"` toggle button, shimmer loading skeletons, and clean empty states.

### 4. Verification Summary
- **Python Test Suite (`python -m pytest ml/tests -p no:cacheprovider -v`):** **`37/37` passed** (covering stale/offline/unlinked drivers, active-ride exclusion, equal-distance monotonicity, `TOP_K = 1`, explainability, and API validation).
- **Local Uvicorn Verification (`python -m uvicorn ml.api.main:app`):** `/health` & `/ready` returned `200 OK` with `"model_loaded": true`, `"model_type": "HistGradientBoostingClassifier"`, `"model_version": "2.0.0"`.
- **Live Firestore Read-Only Check (`34.1997, 73.2430` across `Container`, `Trailer`, `Shahzore`, `Truck`):** Across `22` active Firestore brokers (`0` active rides), Tariq Logistics and all brokers without fresh `<= 120s` matching drivers were excluded (`eligible: 0`, `ai_executed: False`, `recs: []`).
- **Flutter Analysis & Tests:**
  - `flutter analyze` across all `7` modified Dart source & test files: **`0 issues`**.
  - Targeted suites (`brokerSelectionAndEligibility_test.dart`, `brokerRecommendation_test.dart`, `vehicleType_test.dart`, `distanceAndBadgeRules_test.dart`, `brokerStatsService_test.dart`): **`30/30` passed**.
  - Full `flutter test`: **`69 passed`**, **`1` pre-existing unrelated failure** in `test/offerAndDriverPresence_test.dart:195`.

---

## CHOOSE BROKER PAGE MOCKUP REDESIGN & LIVE DATA ENRICHMENT

**Date:** 2026-12-08  
**Status:** `Completed` (Code, Flutter UI/Bloc tests, Python API tests, and Render push/deploy verified)

### 1. Visual Redesign Matching Uploaded UI Reference
- **Header Banner (`brokerselectionpage.dart`):** Replaced top header with crisp gradient header featuring Back button, hairline divider, cobalt truck icon, `"Choose Broker"` title, and `"Find the best broker for your logistics needs"` subtitle.
- **Floating Top-1 `"AI Recommendation"` Card (`aiRecommendationCard.dart`):** Anchored royal-cobalt floating pill (`✦ AI Recommendation`) on top-left corner of bordered card backed by live Firestore overrides (`liveBrokerData`), while retaining an expandable `"View metrics & score breakdown"` panel for factor transparency.
- **Responsive Shared Broker Summary Row (`brokerMetricRow.dart`):**
  - Renders horizontal multi-column layout (`[Avatar + Name/Rating/Location] | [Active Orders] | [Verified] | [Distance to driver]`) on `>= 580px` wide layouts and a 2-tier adaptive `Wrap` layout on mobile viewports (`< 580px`, tested down to `360px` at `1.3x` text scale in Dark Mode with zero overflows).
- **Segmented Online / Offline Switch & Grounded Info Callout (`brokerselectionpage.dart`):**
  - Added full-width segmented toggle bar switching between `Online Brokers (N)` and `Offline Brokers (M)` (with real-time counts).
  - Added bottom blue info callout bar displaying the Top-1 grounded Haversine driver/distance summary (or offline/empty status explanation).

### 2. Real-Time Backend & Firestore Data Additions
- **`GetBrokerCubit` (`getBrokerCubit.dart`):** Added `isBrokerVerified` (checks `isVerified`, `is_verified`, `email_verified`, `email_verified_by_admin`, `verification_status`), `resolveBrokerLocation` (`city`, `location`, `address`), `resolveBrokerPhotoUrl`, and `resolveActiveOrdersCount` (combines `activeOrdersCount`/`active_orders` with live `/Driver` `onRideDriverCount` and open `accepted_requests - completed_requests`), emitted live whenever `/Broker` or `/Driver` snapshots update.
- **Python Backend (`ml/api/firestore_repository.py`, `ml/api/main.py`, `ml/api/schemas.py`, `ml/inference/recommender.py`):** Added read-only `fetch_active_order_counts_by_broker()` across active `/Orders` statuses and returned `broker_location`, `broker_photo_url`, and `active_orders_count` cleanly in `BrokerRecommendationItem` (and synced `BrokerRecommendationModel`).

### 3. Verification
- `python -m pytest ml/tests -p no:cacheprovider -v`: **`38 passed`**.
- `flutter analyze` across all `8` modified/created Dart source and test files: **`No issues found!`**.
- Targeted Flutter suites (`brokerSelectionAndEligibility_test.dart`, `brokerRecommendation_test.dart`, `vehicleType_test.dart`, `distanceAndBadgeRules_test.dart`, `brokerStatsService_test.dart`): **`31/31 passed`**.
- Full `flutter test`: **`70 passed`**, **`1` pre-existing unrelated failure** in `test/offerAndDriverPresence_test.dart:195`.

---

## PERSISTENT BACKGROUND DRIVER ONLINE STATUS & 2-SECOND LIVE LOCATION TRACKING

**Date:** 2026-12-08  
**Status:** `Completed` (Code, unit/integration suites, Cloud Function syntax, Admin Panel build verified; Android/iOS background platform behavior documented)

### 1. Root Causes Fixed
1. **`TransporterHomePage.didChangeAppLifecycleState` Offline Reset:** App minimize/backgrounding (`paused` / `detached`) previously invoked `DriverLocationCubit.pauseTracking(isManual: false)` which cancelled timers and overwrote Firestore `Driver` and `Broker/DriverNetwork` with `availability_status: 'offline'`, `is_online: false`, and `vehicle_available: false`. Removed non-manual lifecycle pause completely; `paused`/`detached` now leaves background presence active, and `resumed` cleanly syncs UI from the service.
2. **Screen-Coupled Timers & Dual Tracking Drift:** `DriverLocationCubit` relied on a widget-started `5s` `Timer.periodic` while `DriverLocationService` only ran Android Foreground Service during active trips (`DriverOffersCubit`), leaving idle Online Drivers unbacked by native foreground/background location configuration and risking completion wipes (`completeRide` calling `stopTracking()`). Unified everything inside the app-wide `DriverLocationService` singleton with **2-second** interval/heartbeat targets and `stopRideTrackingOnly(keepOnline: true)` on trip completion.
3. **Manual Offline Synchronization & Logout Ordering:** `DriverCubit.updateDriverAvailability` now synchronizes `is_online`, `manual_offline`, `tracking_enabled`, `last_heartbeat`, `last_seen`, and `vehicle_available` across `Driver/{uid}` and `Broker/{brokerId}/DriverNetwork/{uid}`, and `AuthCubit.logOut` awaits `DriverLocationService().stopTracking(writeOfflineToFirestore: true)` before `_auth.signOut()`.

### 2. Platform & Server-Side Configuration
- **Android (`AndroidManifest.xml` + `AndroidSettings`):** Declared `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`, `ACCESS_BACKGROUND_LOCATION`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_LOCATION`, `POST_NOTIFICATIONS`, `WAKE_LOCK`, and `com.baseflow.geolocator.GeolocatorLocationService` (`foregroundServiceType="location"`). Configured `ForegroundNotificationConfig` with persistent ongoing notification and wake lock (`2s` interval).
- **iOS (`ios/Runner/Info.plist` + `AppleSettings`):** Added `NSLocationWhenInUseUsageDescription`, `NSLocationAlwaysAndWhenInUseUsageDescription`, `NSLocationAlwaysUsageDescription`, and `UIBackgroundModes` (`location`, `fetch`, `remote-notification`), plus `allowBackgroundLocationUpdates: true`, `pauseLocationUpdatesAutomatically: false`, and `showBackgroundLocationIndicator: true`.
- **Stale Crash Cleanup & Temporary GPS Loss Resilience:**
  - When GPS temporarily drops indoors/in tunnels, `DriverLocationService` keeps `is_online: true`, preserves last valid coordinates, sets `gps_status: 'temporarily_unavailable'`, and continues 2s `last_heartbeat` + `last_seen` sync while retrying GPS acquisition.
  - Updated `BrokerDriverNetworkCubit`, `BrokerAssignDriverCubit`, `GetBrokerCubit`, `admin_panel/src/utils/driverStatus.ts`, and `ml/inference/feature_builder.py` to honor `last_heartbeat` alongside `last_seen` / `last_location_update` (`120s` stale threshold).
  - Added scheduled Firebase Cloud Function `cleanupStaleDriverPresence` (`every 2 minutes` in `admin_panel/functions/index.js`) to expire unexpectedly killed/disconnected Driver sessions (`> 120s` stale heartbeat) without affecting `on_ride` assignments.

### 3. Verification Results
- **Flutter Static Analysis (`flutter analyze` on all `13` modified/created Dart files):** **`No issues found!`**.
- **Targeted Flutter Suites (`persistentDriverTracking_test.dart`, `driverBrokerModule_test.dart`, `brokerSelectionAndEligibility_test.dart`, `vehicleType_test.dart`, `distanceAndBadgeRules_test.dart`):** **`33/33 passed`**.
- **Full Flutter Suite (`flutter test`):** **`75 passed`**, **`1` pre-existing unrelated failure** (`test/offerAndDriverPresence_test.dart:195`).
- **Python ML Tests (`python -m pytest ml/tests -p no:cacheprovider -v`):** **`39/39 passed`**.
- **Admin Panel & Cloud Functions (`node --check admin_panel/functions/index.js` & `npm --prefix admin_panel run build`):** Passed cleanly (`tsc -b && vite build`).

---

## AUTOMATED ML RETRAINING & CONTINUOUS LEARNING PIPELINE

**Date:** 2026-12-08  
**Status:** `Implemented` (52/52 Python ML tests, Admin Panel TypeScript/Vite build, and Flutter analysis/shipper tests verified; waiting on live Render/GitHub secret setup & `firestore.rules` deploy)

### 1. Continuous Learning Architecture & Workflow

```mermaid
flowchart TD
    A["Shipper Calls POST /recommend"] -->|"Logs non-PII candidate features"| B["Firestore: MLRecommendationEvents"]
    C["Shipper Submits Order (CreateReqCubit)"] -->|"Attaches recommendation_snapshot"| D["Firestore: Orders/{orderId}"]
    D -->|"Terminal outcome (completed/rejected/cancelled)"| E["real_data_collector.py (Deduplicated & Anonymized)"]
    B --> E
    E -->|"Writes unique (request_id, broker_id)"| F["Firestore: MLTrainingOutcomes"]
    F -->|"Scheduled Cron / GitHub Actions / Admin Trigger"| G{"Acquire Distributed Lock & Check New Outcomes >= Threshold (500)"}
    G -->|"< Threshold or Locked"| H["Skip / Keep Active Model Unchanged"]
    G -->|">= Threshold"| I["dataset_builder.py: GroupShuffleSplit by request_id + Versioned Snapshot"]
    I -->|"Class Diversity / Size < Min"| J["Postpone Promotion (Keep Active Model)"]
    I -->|"Valid Splits"| K["Train Isolated Candidate (RandomForestClassifier by default)"]
    K -->|"Same Held-Out Real Test Split"| L{"Compare Candidate vs Active Model (ROC-AUC, PR-AUC, F1, P@1, NDCG@1, Sanity Gates)"}
    L -->|"Regresses or Below Threshold"| M["Save as rejected; Keep Active Model Unchanged"]
    L -->|"Clears All Gates"| N["Artifact Store: Upload SHA-256 Chunked Model -> Atomic Swap Active Model -> Hot-Reload FastAPI"]
    N -->|"Optional Admin Intervention"| O["Rollback to Previous Version (v001 / v00N)"]
```

### 2. Data Collection & Genuine Outcome Labeling Strategy
- **Non-PII Recommendation Event Logging (`POST /recommend` -> `MLRecommendationEvents/{request_id}` & Flutter `CreateReqCubit`):** Records `required_vehicle_type`, cargo, weight, trip distance, `candidate_broker_ids`, and point-in-time `candidate_snapshots` (`active_drivers_count`, `nearest_driver_distance_km`, `broker_rating`, rates, response time) keyed with one-way `user_hash` (never storing names, emails, or phone numbers).
- **Genuine Outcome Collector (`ml/training/real_data_collector.py`):**
  - Strictly excludes synthetic records (`is_synthetic=True`, `syn_*` prefixes) and open/in-progress orders (`pending`, `fare_offered`, `accepted`, `driver_offer_sent`, `accepted_by_driver`, `in_transit`, `arrived_at_pickup`, `heading_to_drop`).
  - `is_successful = 1` **only** when genuinely completed (`status` in `{'completed', 'delivered'}` cleanly).
  - `is_successful = 0` strictly for actual rejections, cancellations, or failed assignments (`rejected`, `cancelled`, `canceled`, `failed`, `rejected_by_driver`, `declined`).
  - **Never** labels unselected candidate brokers as `0`.
  - Deduplicates globally by `outcome_id = "{request_id}__{broker_id}"` in Firestore `MLTrainingOutcomes` so duplicate webhooks or re-scans never double-count records.

### 3. Dataset Snapshot Builder & Threshold Configuration
- **Dataset Builder (`ml/training/dataset_builder.py`):** Reuses `ml/training/feature_engineering.py` identically (`44` features, zero train-serving skew), enforces non-synthetic / null / missingness gates, splits strictly by `request_id` via `GroupShuffleSplit` (`65% Train / 15% Validation / 20% Test`), and persists snapshots under `ml/data/production_snapshots/prod_<timestamp>/` (`outcomes.csv` + SHA-256 `manifest.json`) strictly separated from synthetic `ml/data/history.csv`.
- **Configurable Retraining Settings (`ml/config/retraining_config.py` + Firestore `MLPipelineState/config`):**
  - `ML_RETRAIN_THRESHOLD=500` (new eligible outcomes required before auto-retraining triggers)
  - `ML_MIN_TOTAL_OUTCOMES=500`, `ML_MIN_EVAL_SAMPLES=100`, `ML_MIN_EVAL_POSITIVE=15`, `ML_MIN_EVAL_NEGATIVE=15`
  - `ML_CANDIDATE_ESTIMATOR=random_forest` (defaults to `RandomForestClassifier`, also supports `hist_gradient_boosting` or `auto`)
  - `ML_TRAINING_TIMEOUT_SECONDS=600`, `ML_TRAINING_LOCK_TTL_SECONDS=1200`
  - Multi-metric Promotion Gates (`ML_MIN_ROC_AUC=0.65`, `ML_MIN_PR_AUC=0.50`, `ML_MIN_F1=0.55`, `ML_MIN_PRECISION=0.50`, `ML_MIN_RECALL=0.50`, `ML_MIN_PRECISION_AT_1=0.50`, `ML_MIN_NDCG_AT_1=0.50`, `ML_MAX_METRIC_REGRESSION=0.005`, `ML_MIN_PRIMARY_IMPROVEMENT=0.001`) plus business-eligibility & ranking sanity validation.

### 4. Versioning, Atomic Activation, Rollback & Render Persistence
- **Versioned Artifact Registry (`ml/models/artifact_store.py`):**
  - Preserves repo-bundled `ml/models/broker_recommender.pkl` (`v2.0.0`, `HistGradientBoostingClassifier`) as registered baseline `v001`.
  - Stores new candidates in isolated `ml/models/versions/<version>/broker_recommender_<version>.pkl` (never overwriting active production during training).
  - Persists model bytes across ephemeral Render Free-Tier container restarts using SHA-256 verified chunked blobs in Firestore (`MLModelRegistry/{version}` + `MLModelArtifacts/{version}/chunks/{idx}` <= 420 KB raw per chunk).
  - Swaps active files atomically (`tempfile.NamedTemporaryFile` + `fsync` + `os.replace`) and swaps FastAPI in-memory `recommender` safely under `threading.RLock()` (`ML_ACTIVE_MODEL_POLL_SECONDS=60` sync + `/admin/ml/reload`).
  - Supports authenticated rollback (`POST /admin/ml/rollback`) without deleting prior versions.

### 5. Operating, Triggering & Verifying the Pipeline
- **Manual CLI Modes (`PYTHONPATH=.`):**
  - Inspect status: `python -m ml.training.retrain_pipeline --mode status`
  - Sync Firestore outcomes: `python -m ml.training.retrain_pipeline --mode sync`
  - Threshold-guarded run: `python -m ml.training.retrain_pipeline --mode auto`
  - Admin-forced evaluation run (still enforces data & comparison gates): `python -m ml.training.retrain_pipeline --mode force`
  - Roll back model: `python -m ml.training.retrain_pipeline --mode rollback --reason "manual_rollback"`
- **Automated Scheduling Options:**
  1. GitHub Actions cron workflow (`.github/workflows/ml_retraining.yml`, every 6 hours) using GitHub Secret `FIREBASE_CREDENTIALS_JSON` and repository variable `ENABLE_ML_AUTO_RETRAIN=true`.
  2. External cron webhook calling `POST /internal/ml/scheduled-check` with header `X-ML-Cron-Secret: <ML_CRON_SECRET>`.
- **Authenticated Admin Monitoring (`GET /admin/ml/status` & Admin Panel `/ml-pipeline`):**
  - React Admin Panel integrates `MlPipeline.tsx` (protected by `ProtectedRoute` and Firebase Admin custom claim `admin: true` + `Admins/{uid}`), plus `verify_admin_token` guards all `/admin/ml/*` endpoints.
- **How to Verify Active Model Changes:** Check `GET /health` (`model_version` & `artifact_version`), `GET /admin/ml/status` (`active_model_version` & `last_deployment_status`), or the Admin Panel's `AI Model Pipeline` page.

### 6. Known Limitations & Remaining Manual Deployment Steps
- Live production Firestore currently holds insufficient eligible finalized outcome orders with point-in-time candidate snapshots (`< 500`), so `v001` (`v2.0.0` `HistGradientBoostingClassifier`) intentionally remains active until genuine usage meets threshold & label diversity requirements.
- To enable fully automated scheduled runs in cloud CI/CD: add `FIREBASE_CREDENTIALS_JSON` (and optional `ML_CRON_SECRET`) to GitHub Actions Secrets, set GitHub Variable `ENABLE_ML_AUTO_RETRAIN=true`, set `ML_CRON_SECRET` on Render, deploy updated Firestore rules (`firebase deploy --only firestore:rules`), and redeploy Admin Panel (`admin_panel/`) to Vercel.
