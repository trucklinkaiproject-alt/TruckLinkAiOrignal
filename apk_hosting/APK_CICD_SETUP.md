# TruckLink AI – APK Hosting & Automated CI/CD Setup Guide

## Architecture Overview
- **Source Branch (`main`)**: Flutter source code (`TruckLinkAiOrignal/`), ML API (`ml/`), and Admin Panel (`admin_panel/`). No large `.apk` binaries are stored in `main`.
- **Deployment Branch (`apk-deploy`)**: Contains only the standalone Node.js APK hosting server (`server.js`, `package.json`), the public download page (`public/index.html`), `metadata.json`, and the latest verified `app-release.apk`.
- **GitHub Actions Workflow**: `.github/workflows/build-and-deploy-apk.yml` automatically builds, validates (size + ZIP integrity + SHA-256), and pushes the latest APK to `apk-deploy` on every push to `main` touching Flutter files (or manual `workflow_dispatch`).
- **Separate Render Service**: `trucklink-ai-apk` (completely independent of `trucklink-ai-recommendations` and the Vercel Admin Panel).

## Render Service Configuration (`trucklink-ai-apk`)
Create **one** new Web Service in the Render Dashboard (`https://dashboard.render.com`):
1. Click **New + → Web Service** and connect `trucklinkaiproject-alt/TruckLinkAiOrignal`.
2. Configure:
   - **Name:** `trucklink-ai-apk`
   - **Branch:** `apk-deploy`
   - **Root Directory:** *(leave blank / `.`)*
   - **Runtime:** `Node`
   - **Build Command:** `node -e "console.log('TruckLink AI APK hosting ready')"`
   - **Start Command:** `node server.js`
   - **Health Check Path:** `/health`
   - **Auto-Deploy:** `Yes` (deploys automatically whenever GitHub Actions updates `apk-deploy`)
   - **Plan:** `Free`
3. Public URLs once live:
   - **Download Website:** `https://trucklink-ai-apk.onrender.com/`
   - **Direct APK URL:** `https://trucklink-ai-apk.onrender.com/download/trucklink-ai.apk`
   - **Metadata JSON:** `https://trucklink-ai-apk.onrender.com/api/metadata`
   - **Health Endpoint:** `https://trucklink-ai-apk.onrender.com/health`

## Optional GitHub Secrets
Add these under **GitHub Repo → Settings → Secrets and variables → Actions**:
1. **`RENDER_APK_DEPLOY_HOOK_URL`** *(optional if Render Auto-Deploy is enabled on `apk-deploy`)*:
   - Copy the **Deploy Hook** URL from Render → `trucklink-ai-apk` → Settings → Deploy Hook.
2. **Android Release Signing** *(optional — if omitted, falls back to Gradle default signing)*:
   - `ANDROID_KEYSTORE_BASE64`: Base64-encoded `.jks` keystore (`base64 -w 0 release.jks`)
   - `ANDROID_STORE_PASSWORD`
   - `ANDROID_KEY_ALIAS`
   - `ANDROID_KEY_PASSWORD`

## Incrementing Version & Build Number for Future Releases
Edit `TruckLinkAiOrignal/pubspec.yaml` line `19`:
```yaml
version: 1.0.0+1   # format: <versionName>+<buildNumber>
```
For your next release, increment to e.g. `version: 1.0.1+2` (or `1.0.0+2`), commit, and push to `main`. GitHub Actions will automatically build the new APK, update `metadata.json`, replace `app-release.apk` on `apk-deploy`, and trigger Render deployment while keeping the same download URL.
