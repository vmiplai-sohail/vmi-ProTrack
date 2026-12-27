# VMI ProTrack — Database Integrity Report

**Project Reference:** `dikiomwndbkwborrxtum` (`ap-south-1`)  
**Migrations Applied:** `001` through `021` (`20261227002100_final_master_impl_backend.sql`)  
**Storage Buckets (all private, `public = false`):**
1. `engineering-drawings`
2. `sop-documents`
3. `employee-photos` (`file_size_limit = 153,600` bytes / 150 KB, `allowed_mime_types = ['image/webp', 'image/jpeg']`)

## Preserved Clean Production Baseline
- **Business Units:** `5` total, `1` active (`Machining Business Unit`), `4` inactive (`Cutting`, `Fabrication`, `Bending`, `Powder`)
- **Roles:** `6` (`employee`, `in_process_inspection`, `operational_head`, `plant_head`, `production_supervisor`, `quality_supervisor`)
- **Master Admin:** `1` (`username='vivek'`, `email='vmiplai@gmail.com'`, `role='plant_head'`, `All Plant Locations`)
- **Demo / Test Records:** `0` jobs, `0` batches, `0` employees, `0` parts, `0` machines, `0` drawings, `₹0.00` earnings
- **Integrity Triggers Enabled (`tgenabled = 'O'`):**
  - `trg_audit_no_update` on `public.audit_events`
  - `trg_earnings_immutability` on `public.earnings_transactions`
  - `trg_group_members_sum` on `public.group_members`

## RLS & Security Isolation
- `app_private.current_authorized_bu_ids()` grants cross-BU access when `user_business_units.business_unit_id IS NULL` (`All Plant Locations`) for `quality_supervisor`, `in_process_inspection`, `operational_head`, and `plant_head`.
- `employee-photos` bucket is private with strict RLS (`emp_photos_plant_head_all`, `emp_photos_mgmt_read`, `emp_photos_self_read`).
- All new RPCs revoke `PUBLIC`/`anon` execute privileges and grant strictly to `authenticated`.
