# VMI ProTrack — Development Progress

**Last Updated:** 23/12/2026  
**Current Status:** **Stage 3.3 COMPLETE — Verified Live on `VMIPL-ProTrack-Dev` (`http://localhost:8080/` DEMO & `http://localhost:8081/` DEV) — Stopped Before Stage 4**

## Completed
- [x] Stage 3.3 (Reconciliation, Parity & Demo Polish): Migration `015`, approval queue parity (`2` pending sup / `2` pending QC), non-owner group visibility (`Ramkumar ₹6,300` & `Group 50%`), read-only approved FPI lockout, dynamic `5 min` timeout footer, direct Prod/QC `Reports` links, build env guard `scripts/verify_build_env.ps1`, `0` analyzer errors/warnings, `91/91` Flutter tests, and `9/9` live logins + parity checks. See [`STAGE_3_3_RECONCILIATION_AND_WALKTHROUGH.md`](file:///c:/Nexora%20Growth/APP%20Data/VMIPL-ProTrack/STAGE_3_3_RECONCILIATION_AND_WALKTHROUGH.md).
- [x] Stage 3.2 (`VMI ProTrack`, `VMIPL-ProTrack-Dev`, `dikiomwndbkwborrxtum`):
  - Migration `014` pushed live (`fn_get_part_operation_matrix`, `fn_get_part_drawing_refs`, `fn_get_earnings_ledger`, `fn_get_notifications_for_caller`, `fn_update_inactivity_timeout`, `employee_idle_timeout_seconds = 300`).
  - Realigned 15 baseline demo jobs to `001` Ramkumar (`₹7,425`), `002` Ravi (`₹5,850`), `003` Ashok (`₹4,770`), `004` Sunil (`₹3,287`).
  - Rebuilt default `/` unified split-screen login (`VmiUnifiedLoginScreen` + modal `Admin Login` + local `assets/images/cnc_hero_bg.png`).
  - Fixed `StartProductionScreen` part→op→machine mapping, `FpiEntryScreen` real signed drawing & compact table, `earningsStateOverride` Pending QC/Sup split, and `EmployeePortalScaffold` configurable auto-logout.
  - Built `ProductionManagementDashboard`, `QualityManagementDashboard`, `EarningsManagementScreen`, and full **32-report `ReportCentreScreen`** (`ReportEngine`, Excel `.xlsx` & printable A4 HTML/PDF).
  - Added `AsyncActionButton`, `friendlyErrorMessage()`, `_NotificationBell`, Settings timeout dropdown, and Part Master `Active` default filter.
  - Verified: `flutter analyze` **0 errors / 0 warnings**, `flutter test` **91/91 passed**, live Supabase read-only SQL checks green. See [`STAGE_3_2_HANDOVER.md`](file:///c:/Nexora%20Growth/APP%20Data/VMIPL-ProTrack/STAGE_3_2_HANDOVER.md).
- [x] Stage 0–2.2: Schema, RLS, 15 RPCs, hardening `007`, 15-job demo dataset, `fn_dev_reset_demo_data()`.
- [x] Stage 2.3 (Live Cloud Integration on **`VMIPL-ProTrack-Dev`**, `dikiomwndbkwborrxtum`):
  - Pre-impl Git checkpoint (`8457987`).
  - Forward-only Migrations **`008`** (`srv_*` bridge RPCs + `fn_set_device_status`), **`009`** (`service_role` table grants), and **`010`** (native Supabase `app_metadata` JWT support).
  - Deployed all **`3 / 3` Edge Functions** (`employee-pin-auth` v3 native JWT, `device-enroll` v2, `admin-reset-pin` v2).
  - Provisioned **5 active dev management Auth accounts** + **4 inactive BU supervisor placeholders** + **6 employee PINs (`0001`–`0006`)** + enrolled test browser kiosk **`DEV-TAB-2026-512629`** (all credentials strictly in Git-ignored `supabase/.env.dev-accounts.local`).
  - Implemented `HttpSupabaseTransport`, platform-aware `kiosk_storage`, `LiveSupabaseNotifier`, and `LiveDevApp` (zero hardcoded data, zero Demo fallback, zero one-click demo logins in DEV).
  - Live verification: **`18 / 18` HTTPS/RBAC/parallel concurrency tests PASSED**, **`70 / 70` Flutter tests PASSED**, **`21 / 21` PG 17 SQL tests PASSED**, **`3 / 3` reset guard tests PASSED**, exact **`15`-job baseline preserved**.
  - Dual previews live: **`http://localhost:8080/`** (`DEMO`) & **`http://localhost:8081/`** (`DEVELOPMENT — Supabase Connected`).
  - Created all 7 Stage 2.3 reports + rendered screenshot PDF & ZIP in `Stage_2_3_Live_Verification/`.

## Not Executed in Stage 2.2 (Deferred to Stage 2.3)
- [ ] Edge Function deployment (`employee-pin-auth`, `device-enroll`, `admin-reset-pin`) and Auth test users (`management_profiles` + `production_approvals`/`inspection_approvals`).
- [ ] Multi-session parallel concurrency race tests (`psql` / dual-connection client).
- [ ] `pg_dump` / `pg_restore` drill.
