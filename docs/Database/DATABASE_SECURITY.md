# DATABASE_SECURITY.md — VMIPL ProTrack

## 1. Defense-in-Depth Layers

1. **Network & Config Fail-Closed:** `APP_ENV=dev|prod` throw `ConfigurationException` when `SUPABASE_URL` or `SUPABASE_ANON_KEY` are absent/invalid, reject `http://` in `prod`, and reject any key containing `service_role`.
2. **Sealed `app_private` Schema:** Stores PIN hashes (`employee_authentication`), device secrets (`device_credentials`), active sessions (`employee_sessions`), and brute-force attempts (`auth_attempts`). Completely revoked from `PUBLIC`, `anon`, and `authenticated`.
3. **Zero `anon` Access:** Every public table and RPC revokes all privileges from `PUBLIC` and `anon`.
4. **Column-Level Financial Isolation:** Because PostgreSQL RLS filters *rows* rather than *columns*, direct `SELECT` on `production_jobs`, `production_job_members`, `piece_rates`, `piece_rate_revisions`, `group_revisions`, `group_members`, `earnings_transactions`, and `earnings_adjustments` is **revoked** from `authenticated`. Role-specific views expose strictly permitted columns:
   - `v_supervisor_production_jobs` — **zero** financial columns.
   - `v_quality_inspection_queue` — **zero** financial columns.
   - `v_employee_own_earnings` — caller's own rows only.
5. **Atomic RPC Mutations Only:** `authenticated` has **no** direct `INSERT/UPDATE/DELETE` grants on transactional/financial tables. All mutations pass through `SECURITY DEFINER` RPCs pinned with `SET search_path = public, app_private`, explicit authorization checks, row locks (`FOR UPDATE`), and idempotency keys.
6. **Mandatory Quality Gate:** `fn_decide_fpi` strictly enforces `is_quality_supervisor()`. Neither Plant Head nor Production Supervisor can approve or bypass FPI.
7. **Immutable Audit Trail:** `audit_events` enforces a `BEFORE UPDATE OR DELETE` trigger blocking all mutations. `app_private.fn_write_audit` strips secret-like keys (`pin`, `pin_hash`, `password`, `secret`, `token`, etc.) before writing.
8. **Closed-Period Ledger Protection:** `fn_block_closed_period_earnings()` prevents updating or deleting `earnings_transactions` inside closed periods; corrections require delta rows in `earnings_adjustments`.
9. **Private Storage Only:** Storage policies restrict `engineering-drawings` and `sop-documents` to authenticated users (Plant Head writes). Zero employee/component photo buckets exist in Phase 1.

## 2. Browser-Based Device Binding Limitation

On desktop/tablet web browsers, JavaScript cannot access hardware-backed attestation (unlike Android Keystore/StrongBox). The device secret returned by `device-enroll` can be extracted by a user with full browser DevTools access on an unmanaged browser. **Mitigations:**
- Managed kiosk tablets in locked-down browser/OS mode.
- Short-lived employee sessions (60s idle logout on client, server-side revocation on logout/PIN reset/device revoke).
- Instant Plant Head tablet revocation (`registered_devices.status = 'revoked'`), immediately invalidating all RLS checks in `app_private.is_employee_session()`.
- Future Android APK will store the device secret in Android Keystore / EncryptedSharedPreferences.
