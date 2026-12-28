# ENVIRONMENT_CONFIGURATION.md — VMIPL ProTrack

## 1. Three Strictly Separated Runtime Modes

Controlled at build/run time via `--dart-define=APP_ENV=<mode>` in [`lib/core/config/app_config.dart`](file:///c:/Nexora%20Growth/APP%20Data/VMIPL-ProTrack/lib/core/config/app_config.dart).

| Mode | `APP_ENV` | Backend | Credentials Required | Fallback to Demo? |
|---|---|---|---|---|
| **DEMO** | `demo` (default) | In-memory Stage 1.3 fixtures | None | N/A |
| **DEVELOPMENT** | `dev` / `development` | Local or dedicated dev Supabase | `SUPABASE_URL`, `SUPABASE_ANON_KEY` | **NO — Fails Closed** |
| **PRODUCTION** | `prod` / `production` | Dedicated VMIPL Supabase (`https://` only) | `SUPABASE_URL`, `SUPABASE_ANON_KEY` | **NO — Fails Closed** |

## 2. Build Examples

```powershell
# Demo preview (default)
flutter run -d chrome

# Local Supabase development
flutter run -d chrome `
  --dart-define=APP_ENV=dev `
  --dart-define=SUPABASE_URL=http://localhost:54321 `
  --dart-define=SUPABASE_ANON_KEY=<LOCAL_ANON_KEY>

# Dedicated Production Web Release (future, requires approval!)
flutter build web --release `
  --dart-define=APP_ENV=prod `
  --dart-define=SUPABASE_URL=https://<VMIPL_PROJECT>.supabase.co `
  --dart-define=SUPABASE_ANON_KEY=<PROD_ANON_KEY>
```

## 3. Fail-Closed Guarantees (Verified by Unit Tests)

- Missing `SUPABASE_URL` or `SUPABASE_ANON_KEY` in `dev`/`prod` throws `ConfigurationException`.
- Unknown `APP_ENV` strings throw `ConfigurationException`.
- Non-`https://` URLs in `prod` throw `ConfigurationException`.
- Any key containing `service_role` throws `ConfigurationException`.
- Git `.gitignore` excludes `.env`, `.env.*` (except `.env.example`), `supabase/.temp/`, and `supabase/.branches/`.
