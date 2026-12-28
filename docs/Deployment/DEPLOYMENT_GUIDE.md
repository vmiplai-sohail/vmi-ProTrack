# VMIPL ProTrack — Deployment Guide

> **Notice:** No external deployment, Supabase production provisioning, or paid service creation has been executed. This guide documents the target deployment path for future approved rollout.

---

## 1. Local Web Preview (Stage 1)
```powershell
flutter pub get
flutter run -d chrome --web-port 8080
```
Or serve a production-style local web build:
```powershell
flutter build web --release
# Serve build/web with any static HTTP server on localhost
```

## 2. Vercel Static Hosting (Future Staging / Production)
The repository includes `vercel.json` configured for Flutter Web SPA routing (`/*` → `/index.html`), cache headers, and security headers.

Build command:
```bash
flutter build web --release --dart-define=APP_ENV=prod --dart-define=SUPABASE_URL=$SUPABASE_URL --dart-define=SUPABASE_ANON_KEY=$SUPABASE_ANON_KEY
```
Output directory: `build/web`.

**Never** pass `SUPABASE_SERVICE_ROLE_KEY` into Flutter `--dart-define` builds.

## 3. Supabase Backend Deployment (Stage 2+)
1. Create separate Supabase projects for `dev`, `staging`, and `prod`.
2. Apply SQL migrations sequentially from `supabase/migrations/`.
3. Deploy Edge Functions (Employee PIN verification, device enrollment/rotation, Excel import validation, HR export sanitization).
4. Configure private Storage buckets (`drawings`, `sops`, `part-photos`, `fpi-photos`) with signed time-limited URLs.
5. Enable Point-in-Time Recovery (PITR) and automated daily backups before go-live.

## 4. Future Android APK Build
```powershell
flutter build apk --release --dart-define=APP_ENV=prod
```
Configure Android Keystore-backed device credential storage before shop-floor tablet rollout.

## 5. Rollback & Recovery
- Web deployments: Vercel instant rollback to previous immutable build.
- Database: PITR restore + immutable forward-only migrations (never destructively drop ledger tables).
