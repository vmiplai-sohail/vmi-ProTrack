# DEVICE_ENROLLMENT.md — VMIPL ProTrack

## 1. Tablet Enrollment Workflow

1. **Plant Head** generates a short-lived, single-use enrollment invitation token (raw random token sent securely to IT/supervisor; only SHA-256 `token_hash` stored in `public.device_enrollments` with `expires_at`).
2. **Company Tablet** opens the enrollment endpoint and calls Edge Function [`device-enroll`](file:///c:/Nexora%20Growth/APP%20Data/VMIPL-ProTrack/supabase/functions/device-enroll/index.ts) with `{ invite_token, app_version }`.
3. Server verifies token hash exists, `used_at IS NULL`, and `expires_at > now()`.
4. Server inserts `public.registered_devices` (`status = 'authorized'`, assigned BU, `enrolled_by`, `enrolled_at`), generates a cryptographically random 32-byte `device_secret`, stores **only** its SHA-256 hash in `app_private.device_credentials`, marks the invite consumed, and writes a secret-free `device.enrolled` audit event.
5. Tablet receives `{ device_id, device_code, device_name, business_unit_id, device_secret }` **exactly once**.
6. Every subsequent employee login sends `x-device-id` and `x-device-secret` headers to `employee-pin-auth`.

## 2. Device Lifecycle States

| Status | Meaning | Employee Access |
|---|---|---|
| `pending` | Created awaiting Plant Head authorization | Blocked |
| `authorized` | Approved and credential active | Allowed (for assigned BU) |
| `suspended` | Temporarily paused (maintenance/audit) | Blocked immediately |
| `revoked` | Permanently decommissioned (logged in `device_revocations`) | Blocked immediately; active sessions invalidated by RLS |

## 3. Replacement & Re-Enrollment

1. Plant Head revokes the old tablet record with a mandatory reason (`device_revocations`).
2. Generate a fresh short-lived invite token for the replacement tablet.
3. Enroll the new tablet via `device-enroll` — old secrets never transfer.

## 4. Platform Storage Strategy & Limitations

- **Current Web PWA:** Browser `user-agent`, screen size, or boolean `localStorage` flags are **never** used as proof of authorization. Only backend-validated `device_credentials` hashes authorize login. However, browsers lack hardware attestation; restrict web tablets to managed kiosk OS mode.
- **Future Android APK:** Store `device_secret` inside Android Keystore / `EncryptedSharedPreferences`, optionally bound to Play Integrity or MDM certificate pinning.
