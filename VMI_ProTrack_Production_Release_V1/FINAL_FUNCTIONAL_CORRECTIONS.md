# VMI ProTrack — Final Functional Corrections Summary

**Company:** Vijaya Manohar Industries Pvt. Ltd.  
**Live URL:** `https://vmi-protrack.pages.dev`  
**Backend Project:** `dikiomwndbkwborrxtum` (Supabase PostgreSQL 17, region `ap-south-1`)  
**Migration Applied:** `20261227002100_final_master_impl_backend.sql`  
**Edge Functions Redeployed:** `admin-manage-user`, `employee-pin-auth`

## Corrections Implemented

| Area | Fix Implemented |
| --- | --- |
| **Employee Optional BU & Multi-BU** | `employees.default_bu_id` made nullable; added `fn_assign_employee_business_units` (effective-dated `employee_business_units` history + audit trail) & `fn_get_employee_bu_assignments`. Unassigned employees are blocked from production with: *"Your business unit has not been assigned. Please contact your supervisor."* |
| **Employee Profile Photo** | Created private `employee-photos` Supabase Storage bucket (`public=false`, `150 KB` ceiling, `image/webp` & `image/jpeg` only). Built HTML5 Canvas WebRTC capture/upload utility (`employee_photo_web.dart`): 400×400 square crop, WebP preferred / JPEG fallback, EXIF stripped, tracks stopped immediately on capture/cancel, old blob deleted on replacement, zero facial recognition. `employee-pin-auth` returns short-lived signed URLs (300s lookup / 1800s login). |
| **Management BU Access & `All Plant Locations`** | Fixed `app_private.current_authorized_bu_ids()` to include `in_process_inspection` alongside `production_supervisor` and `quality_supervisor`. Updated `admin-manage-user` to allow `All Plant Locations` (`business_unit_id = NULL`) and multi-BU `business_unit_ids[]`. Protected the last active Master Admin from deactivation/deletion. |
| **Real-Time Machine Locking & Maintenance** | Added `is_under_maintenance`, `maintenance_reason`, `maintenance_updated_at`, `maintenance_updated_by` columns to `public.machines`, plus `fn_set_machine_maintenance`, `fn_get_machine_availability`, and `fn_emergency_release_machine`. Strengthened `fn_start_production_job` with row-level `FOR UPDATE`, unassigned-BU check, maintenance check, `part_operation_machines` support, and friendly `23505` concurrency error message. Occupied machines disappear immediately from `StartProductionScreen`. |
| **Shift Management** | Removed rigid `shifts_code_check` constraint; added `break_minutes`, `shift_kind` (`day`/`night`), `business_unit_id` (nullable = All Plant Locations), `effective_from`, and `fn_get_shifts` / `fn_upsert_shift`. Full Add/Edit/Toggle Active UI inside `ShiftMasterScreen`. |
| **7-Sheet Excel Master Setup** | Updated `FinalSevenSheetExcel` + atomic `fn_import_seven_sheet_master`: optional/multi-BU `Employees`, comma-separated **`Eligible Machine Codes`** (`CNC-01,CNC-02,CNC-03`) in `Operations_Rates`, `All Plant Locations` in `Management_Users`, `Rejection_Reasons` import, 5,000-row dropdown validations (`2..5001`), leading-zero text formatting, zero passwords/PINs. |
| **Backup & Data Export Center** | Added `Backup & Data Management (Exports Only)` card in `SettingsHubScreen` with Master Data `.xlsx` + Production, Earnings, FPI History, Rejections, and Audit History `.json` downloads via `fn_export_backup_slice` (Plant Head only, zero credentials). |
| **GitHub Actions CI** | Upgraded `actions/checkout@v4` to `actions/checkout@v5` in `.github/workflows/deploy-cloudflare-pages.yml` for Node 24 compatibility. |
| **Password Recovery** | Previously deployed and verified (`df40f9e` / `e1828101`): dedicated `ResetPasswordScreen`, URL token scrubbing before GoRouter initializes, zero browser storage persistence, recovery session termination after password change. |
