# Test Environment & Toolchain Specification

**Recorded At (UTC):** `2026-12-16T17:02:19.971839+00:00`

| Component / Tool | Exact Observed Version / Configuration |
|---|---|
| Operating System | `Windows 11 (10.0.26300)` |
| Python | `Python 3.13.5` |
| Flutter SDK | `Flutter 3.38.7 • channel stable • https://github.com/flutter/flutter.git` |
| Node.js | `v22.21.1` |
| npm | `11.6.1` |
| Java Runtime (Emulator) | `openjdk version "21.0.6" 2025-01-21` |
| Firestore Emulator JAR | `C:\Users\mrkam\.cache\firebase\emulators\cloud-firestore-emulator-v1.19.8.jar` |
| Firestore Project ID | `trucklink-ai-orignal` |
| Firestore Rules Path | `D:\Fyp Project Orignal\TruckLinkAiOrignal\firestore.rules` |

## Notes on Emulator & Security Sandbox

- Firestore integration tests (`TC-FB-01..04`, `TC-E2E-01..04`) run locally on `127.0.0.1:8080` against `TruckLinkAiOrignal/firestore.rules` under project ID `trucklink-ai-orignal`.
- No live production customer, broker, driver, or order documents in cloud Firestore were created, modified, or deleted during QA execution.
- External pre-QA and post-QA backups are stored strictly outside the Git working directory under `D:\TruckLinkAI_Backups\`.
