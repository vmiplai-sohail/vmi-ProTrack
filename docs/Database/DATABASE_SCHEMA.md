# VMIPL ProTrack — PostgreSQL Database Schema Design

**Database:** PostgreSQL 15+ (Supabase)  
**Primary Keys:** `UUID` (`gen_random_uuid()`)  
**Timestamps:** `TIMESTAMPTZ` (stored in UTC; IST shift dates derived via `AT TIME ZONE 'Asia/Kolkata'`)  
**Money:** `NUMERIC(14, 2)` (exact decimal, never `FLOAT`/`DOUBLE PRECISION`)  
**Security:** Row Level Security (RLS) enabled on every one of the **59 `public` tables**, default deny; **4** sensitive credential/session tables isolated inside sealed `app_private` schema (**63 tables total**).

> **Stage 2 Implementation Status (22/12/2026):** Implemented as forward-only SQL migrations [`001`](file:///c:/Nexora%20Growth/APP%20Data/VMIPL-ProTrack/supabase/migrations/20261222000100_foundation_and_auth.sql) through [`006`](file:///c:/Nexora%20Growth/APP%20Data/VMIPL-ProTrack/supabase/migrations/20261222000600_atomic_rpcs.sql) (`63` tables, `6` restricted views, `15` atomic RPCs). See [`DATABASE_MIGRATIONS.md`](file:///c:/Nexora%20Growth/APP%20Data/VMIPL-ProTrack/DATABASE_MIGRATIONS.md), [`DATABASE_ER_DIAGRAM.md`](file:///c:/Nexora%20Growth/APP%20Data/VMIPL-ProTrack/DATABASE_ER_DIAGRAM.md), and [`RLS_POLICY_MATRIX.md`](file:///c:/Nexora%20Growth/APP%20Data/VMIPL-ProTrack/RLS_POLICY_MATRIX.md). **Note:** Zero photography columns; `production_batches` added; `business_units.code` nullable; `rate_per_piece` uses `NUMERIC(14,4)`.

---

## 1. Entity Relationship Diagram (Core Production, Quality & Earnings)

```mermaid
erDiagram
  business_units ||--o{ employee_business_units : authorizes
  employees ||--o{ employee_business_units : has
  contractors ||--o{ employees : supplies
  business_units ||--o{ machines : houses
  business_units ||--o{ operations : defines
  customers ||--o{ parts : owns
  parts ||--o{ part_operations : maps
  operations ||--o{ part_operations : maps
  business_units ||--o{ part_operations : scopes
  part_operations ||--o{ piece_rate_revisions : prices
  machines ||--o{ machine_setups : configures
  part_operations ||--o{ machine_setups : targets
  inspection_templates ||--o{ inspection_template_revisions : versions
  inspection_template_revisions ||--o{ inspection_parameters : defines
  machine_setups ||--o{ inspection_reports : verifies
  inspection_reports ||--o{ inspection_observations : records
  inspection_reports ||--o{ inspection_approvals : decides
  inspection_reports ||--o{ quality_holds : triggers
  machine_setups ||--o{ production_jobs : runs
  production_groups ||--o{ group_revisions : versions
  group_revisions ||--o{ group_members : splits
  production_jobs ||--o{ production_job_members : snapshots
  production_jobs ||--o{ production_submissions : submits
  production_submissions ||--o{ production_approvals : approves
  production_submissions ||--o{ production_corrections : revises
  production_submissions ||--o{ earnings_transactions : posts
  earning_periods ||--o{ earnings_transactions : locks
  earnings_transactions ||--o{ earnings_adjustments : adjusts
```

---

## 2. Table Catalog (Complete Phase 1 Schema — 52 Tables)

### A. Organization & Identity
1. `business_units` — `id`, `code` (preserved from Excel), `name` (exact display name), `is_active`, `activated_at`, `deactivated_at`, `updated_by`.
2. `contractors` — `id`, `code`, `name`, `contact_person`, `phone`, `is_active`.
3. `employees` — `id`, `employee_code` (UNIQUE, TEXT to preserve leading zeros), `full_name`, `photo_path`, `category`, `employment_type` (`direct`|`contract`), `contractor_id`, `default_bu_id`, `designation`, `is_active`, `joining_date`, timestamps.
4. `employee_business_units` — `id`, `employee_id`, `business_unit_id`, `effective_from`, `effective_until`, `is_active`.
5. `management_profiles` — `id` (FK `auth.users`), `username`, `full_name`, `email`, `is_active`, `mfa_enabled`.
6. `roles` — `id`, `code` (`plant_head`|`operational_head`|`production_supervisor`|`quality_supervisor`|`employee`), `name`.
7. `permissions` — `id`, `code`, `module`, `description`.
8. `user_roles` — `id`, `user_id`, `role_id`, `business_unit_id` (nullable = all BUs), `granted_by`, `is_active`.
9. `role_permissions` — `role_id`, `permission_id`.
10. `employee_authentication` — `employee_id` (PK), `pin_hash` (Argon2id/scrypt via Edge Function), `failed_attempts`, `locked_until`, `pin_updated_at`, `pin_updated_by`. (Zero client SELECT access.)
11. `employee_sessions` — `id`, `employee_id`, `device_id`, `token_hash`, `started_at`, `last_activity_at`, `expires_at`, `ended_at`, `offline_expires_at`.
12. `registered_devices` — `id`, `device_code`, `device_name`, `business_unit_id`, `status` (`pending`|`authorized`|`revoked`), `app_version`, `last_sync_at`, `last_active_at`, `registered_at`, `revoked_at`, `revoked_reason`.
13. `device_authorizations` — `id`, `device_id`, `secret_hash`, `issued_at`, `rotated_at`, `expires_at`, `revoked_at`.

### B. Manufacturing Masters
14. `customers` — `id`, `code`, `name`, `is_active`.
15. `parts` — `id`, `part_number` (TEXT, UNIQUE), `part_name`, `description`, `customer_id`, `drawing_number`, `current_revision`, `photo_path`, `drawing_path`, `sop_path`, `is_active`.
16. `part_revisions` — `id`, `part_id`, `revision_code`, `drawing_number`, `drawing_path`, `effective_from`, `is_active`.
17. `operations` — `id`, `operation_code`, `operation_name`, `business_unit_id`, `description`, `is_active`.
18. `part_operations` — `id`, `part_id`, `business_unit_id`, `operation_id`, `sequence_no`, `standard_cycle_time_sec`, `output_per_cycle`, `fpi_template_id`, `inspection_required`, `is_active`. UNIQUE(`part_id`, `business_unit_id`, `operation_id`).
19. `machines` — `id`, `machine_number` (TEXT, UNIQUE), `machine_name`, `business_unit_id`, `machine_type`, `is_active`.
20. `machine_operations` — `machine_id`, `operation_id`, `is_active`.
21. `shifts` — `id`, `code` (`DAY`|`NIGHT`), `name`, `start_time_ist` (`08:00`/`20:00`), `end_time_ist` (`20:00`/`08:00`), `crosses_midnight` (`false`/`true`), `is_active`.
22. `piece_rates` — `id`, `part_operation_id`, `current_revision_id`, `is_active`.
23. `piece_rate_revisions` — `id`, `piece_rate_id`, `part_operation_id`, `rate_per_piece NUMERIC(14,2) CHECK (> 0)`, `revision_no`, `effective_from`, `effective_until`, `reason`, `created_by`, `approved_by`, `created_at`. Exclusion constraint prevents overlapping effective date ranges (`tstzrange` / `daterange` with `&&`).
24. `production_groups` — `id`, `group_code`, `group_name`, `business_unit_id`, `part_operation_id` (nullable), `is_active`.
25. `group_revisions` — `id`, `group_id`, `revision_no`, `effective_from`, `effective_until`, `total_percentage NUMERIC(5,2) CHECK (= 100.00)`, `designated_submitter_employee_id`, `created_by`.
26. `group_members` — `id`, `group_revision_id`, `employee_id`, `percentage NUMERIC(5,2) CHECK (> 0 AND <= 100)`. UNIQUE(`group_revision_id`, `employee_id`). Trigger verifies sum = `100.00` before activation.

### C. Quality & Inspection Masters
27. `inspection_templates` — `id`, `template_code`, `part_operation_id`, `title`, `is_active`.
28. `inspection_template_revisions` — `id`, `template_id`, `revision_no`, `drawing_revision`, `drawing_path`, `reference_image_path`, `effective_from`, `is_active`.
29. `inspection_parameters` — `id`, `template_revision_id`, `param_no`, `param_name`, `observation_type` (`numeric`|`ok_ng`|`yes_no`|`visual`|`text`|`photo`), `nominal_value`, `lower_tolerance`, `upper_tolerance`, `min_value`, `max_value`, `unit`, `instrument_name`, `inspection_method`, `is_ctq`, `is_mandatory`, `decimal_precision`, `inclusive_bounds`, `remarks`.
30. `measuring_instruments` — `id`, `code`, `name`, `calibration_due_date`, `is_active`.
31. `rejection_reasons` — `id`, `code`, `reason_text`, `business_unit_id`, `is_active`.
32. `rework_reasons` — `id`, `code`, `reason_text`, `business_unit_id`, `is_active`.
33. `documents` — `id`, `doc_type` (`drawing`|`sop`|`part_photo`|`fpi_photo`), `storage_path`, `mime_type`, `size_bytes`, `uploaded_by`, `created_at`.

### D. Operations & Transactions
34. `machine_setups` — `id`, `setup_code`, `machine_id`, `part_id`, `business_unit_id`, `operation_id`, `drawing_revision`, `template_revision_id`, `previous_setup_id`, `change_reason`, `setup_status` (`open`|`closed`|`on_hold`), `fpi_status`, `created_by_employee_id`, `started_at`, `closed_at`.
35. `production_jobs` — `id`, `job_code` (auto-generated), `business_unit_id`, `machine_id`, `part_id`, `operation_id`, `part_operation_id`, `setup_id`, `shift_id`, `shift_date` (DATE in IST), `job_type` (`individual`|`group`), `group_revision_id` (nullable), `piece_rate_revision_id` (snapshot), `rate_per_piece_snapshot NUMERIC(14,2)`, `started_by_employee_id`, `started_at`, `ended_at`, `status` (`active`|`submitted`|`returned`|`approved`|`on_hold`|`closed`), `idempotency_key` (UNIQUE).
36. `production_job_members` — `id`, `job_id`, `employee_id`, `percentage_snapshot NUMERIC(5,2)`, `is_submitter`. (Frozen at job creation.)
37. `production_submissions` — `id`, `job_id`, `submission_version`, `submitted_by_employee_id`, `total_qty INT CHECK (>= 0)`, `rejected_qty INT CHECK (>= 0)`, `rework_qty INT CHECK (>= 0)`, `accepted_qty INT GENERATED ALWAYS AS (total_qty - rejected_qty - rework_qty) STORED`, `remarks`, `exception_flags JSONB`, `approval_status`, `quality_clearance_status`, `idempotency_key` (UNIQUE), `submitted_at`, CHECK (`rejected_qty + rework_qty <= total_qty`).
38. `production_approvals` — `id`, `submission_id` (UNIQUE per active decision), `decision` (`approved`|`returned`), `supervisor_id`, `remarks`, `decided_at`.
39. `production_corrections` — `id`, `submission_id`, `requested_by`, `reason`, `previous_values JSONB`, `revised_submission_id`, `created_at`.
40. `inspection_reports` — `id`, `report_code`, `setup_id`, `job_id`, `template_revision_id`, `attempt_no`, `submitted_by_employee_id`, `status` (`not_submitted`|`draft`|`pending_quality_approval`|`approved`|`rejected`|`reinspection_required`|`quality_hold`|`resolved`), `has_ng`, `submitted_at`, `idempotency_key` (UNIQUE).
41. `inspection_observations` — `id`, `inspection_report_id`, `parameter_snapshot JSONB`, `numeric_value NUMERIC(14,4)`, `text_value`, `bool_result`, `photo_path`, `result` (`ok`|`ng`|`info`).
42. `inspection_approvals` — `id`, `inspection_report_id` (UNIQUE per attempt decision), `decision` (`approved`|`rejected`|`reinspection_required`), `quality_supervisor_id`, `remarks`, `decided_at`.
43. `quality_holds` — `id`, `setup_id`, `job_id`, `inspection_report_id`, `affected_qty`, `reason`, `status` (`active`|`resolved`), `placed_by`, `resolved_by`, `disposition`, `placed_at`, `resolved_at`.
44. `rejection_records` — `id`, `submission_id`, `rejection_reason_id`, `qty INT CHECK (> 0)`, `remarks`.
45. `rework_records` — `id`, `submission_id`, `rework_reason_id`, `qty INT CHECK (> 0)`, `remarks`.

### E. Financial Ledger & Closing
46. `earning_periods` — `id`, `year`, `month`, `start_date`, `end_date`, `status` (`open`|`closed`|`reopened`), `closed_by`, `closed_at`, `reopen_reason`, `reopened_by`. UNIQUE(`year`, `month`).
47. `earnings_transactions` — `id`, `submission_id`, `job_id`, `employee_id`, `business_unit_id`, `shift_date`, `earning_period_id`, `job_type`, `original_qty INT`, `rate_per_piece NUMERIC(14,2)`, `gross_job_amount NUMERIC(14,2)`, `share_percentage NUMERIC(5,2)`, `amount NUMERIC(14,2)`, `rework_qty INT DEFAULT 0`, `rework_amount NUMERIC(14,2) DEFAULT 0 CHECK (= 0)`, `state` (`estimated`|`pending_approval`|`quality_hold`|`approved`|`period_locked`), `idempotency_key` (UNIQUE), `created_at`, `posted_at`. (Immutable once approved/locked.)
48. `earnings_adjustments` — `id`, `original_transaction_id`, `employee_id`, `earning_period_id`, `adjustment_amount NUMERIC(14,2)`, `reason`, `approved_by`, `created_at`.

### F. Platform, Imports, Sync & Audit
49. `notifications` — `id`, `recipient_user_id`, `recipient_role`, `business_unit_id`, `title`, `body`, `category`, `entity_ref`, `is_read`, `created_at`.
50. `excel_import_batches` — `id`, `target_master`, `filename`, `worksheet_name`, `header_row`, `total_rows`, `inserted_count`, `updated_count`, `error_count`, `status`, `error_report_path`, `imported_by`, `created_at`.
51. `excel_import_mappings` — `id`, `name`, `target_master`, `column_mapping JSONB`, `created_by`, `created_at`.
52. `synchronization_events` — `id`, `idempotency_key` (UNIQUE), `device_id`, `employee_id`, `event_type`, `payload JSONB`, `local_created_at`, `server_watermark`, `master_refs JSONB`, `status`, `retry_count`, `error_message`, `processed_at`.
53. `synchronization_conflicts` — `id`, `sync_event_id`, `conflict_type`, `local_payload JSONB`, `server_snapshot JSONB`, `resolution_status` (`open`|`resolved`|`discarded`), `resolved_by`, `resolution_notes`, `created_at`, `resolved_at`.
54. `audit_logs` — `id`, `actor_user_id`, `actor_employee_id`, `actor_role`, `event_type`, `entity_table`, `entity_id`, `previous_value JSONB`, `new_value JSONB`, `reason`, `device_id`, `created_at`. (Append-only; UPDATE/DELETE revoked via trigger and privileges.)
55. `application_settings` — `key` (PK), `value JSONB`, `updated_by`, `updated_at`.

---

## 3. Critical Constraints & Atomic RPCs (Stage 2 Implementation)
- `fn_start_production_job(...)`: Checks active BU, active employee, active part-op, valid rate revision, non-conflicting machine setup, snapshots rate + group members atomically.
- `fn_submit_fpi(...)`: Saves parameter snapshots, auto-calculates OK/NG, triggers Quality Hold if any mandatory NG.
- `fn_decide_fpi(...)`: Row-locks `inspection_reports FOR UPDATE`; guarantees single valid state transition.
- `fn_submit_production(...)`: Validates `rejected + rework <= total`, creates submission with idempotency key, calculates estimated/pending earnings server-side.
- `fn_decide_production(...)`: Row-locks `production_submissions FOR UPDATE`; only transitions earnings to `approved` if supervisor approved AND FPI cleared AND no active quality hold AND valid rate/group AND period open.
- `fn_close_earning_period(...)`: Verifies blocking exceptions before locking.
- `audit_logs` trigger forbids `UPDATE` and `DELETE` unconditionally.

---

## 4. Backend Role & Column-Level Security Requirements (Added Stage 1.1)
Production security MUST NOT rely on client-side hiding. Stage 2 PostgreSQL implementation must enforce:
1. **Separate Production vs Financial Views:**
   - `v_supervisor_production_jobs`: Exposes `job_code`, `machine`, `part`, `operation`, `employee_code/name`, `total_qty`, `accepted_qty`, `rejected_qty`, `rework_qty`, `status`, `fpi_status` **ONLY** — **NO** `rate_per_piece_snapshot`, `gross_job_amount`, or `percentage_snapshot` columns!
   - `v_quality_inspection_queue`: Exposes inspection reports, parameter specs, observations, CTQ flags, hold quantities, and waiting times **ONLY** — **NO** financial columns or supervisor approval flags.
   - `earnings_transactions` & `piece_rate_revisions`: RLS denies `SELECT` entirely for `production_supervisor` and `quality_supervisor` roles.
2. **Row Level Security (RLS) Business Unit Isolation:**
   - Every query checks `business_unit_id = ANY(current_authorized_bu_ids())` derived strictly from authenticated JWT claims / `user_roles` table (never client-supplied filter parameters).
   - `employee` role RLS restricts `SELECT` on `earnings_transactions` strictly to `employee_id = current_employee_id()`.
3. **Server-Side RPC Permission Gates:**
   - `fn_decide_production` requires `approve_production_quantity` AND assigned BU match; rejects `quality_supervisor` and `employee`.
   - `fn_decide_fpi` requires `approve_fpi` / `reject_fpi` AND assigned BU match; rejects `production_supervisor`, `operational_head`, and `plant_head` default bypass.
   - All admin RPCs (`toggle_business_unit`, `set_device_status`, `update_piece_rate`, `close_earning_period`) require `plant_head` (or explicit audited delegation) and log to immutable `audit_logs`.

---

## 5. Production Batches Entity & Offline Sync Rules (Added Stage 1.2)
Add **`production_batches`** linked to `business_units`, `machines`, `parts`, `operations`, `machine_setups`, `inspection_reports`, and `production_jobs`:
- `id UUID PRIMARY KEY` (client/offline-generated UUIDv4 to eliminate collisions)
- `display_batch_number TEXT UNIQUE` (human-readable `B-YYYYMMDD-NNNN` assigned/reconciled server-side on sync)
- `business_unit_id UUID NOT NULL`, `machine_id UUID NOT NULL`, `part_id UUID NOT NULL`, `operation_id UUID NOT NULL`
- `setup_id UUID NOT NULL`, `drawing_revision TEXT NOT NULL`, `template_revision TEXT NOT NULL`
- `status TEXT CHECK (status IN ('open','quality_hold','closed'))`
- `inspection_status TEXT`, `created_by_employee_id UUID`, `created_at TIMESTAMPTZ`, `closed_at TIMESTAMPTZ`, `closed_by UUID`

**Stage 2 & Stage 9 Offline Sync Requirements:**
- Offline batch UUIDv4s reconcile idempotently; display numbering collisions re-sequence cleanly on sync while preserving internal UUID foreign keys.
- Duplicate prevention on `production_submissions` via unique `idempotency_key` + `submission_version`.
- Independent inspection attempts link via `previous_attempt_id` so reinspection never overwrites prior observations.
- Rate snapshot validation compares cached `piece_rate_revision_id` against effective server revision at job start.
- Offline quantity submissions and Quality Holds quarantine conflicts inside `synchronization_conflicts` for supervisor review.

---

## 6. Stage 1.3 Machine Ownership & Concurrency Constraints (Stage 2 PostgreSQL)
To prevent conflicting simultaneous active individual/group jobs on the same machine under real concurrency:
```sql
CREATE UNIQUE INDEX uq_active_machine_job
ON production_jobs (machine_id)
WHERE status IN ('active', 'on_hold');
```
- `fn_start_production_job` acquires a transaction-level row lock on `machines FOR UPDATE` before checking active ownership and inserting the job.
- Group jobs store **one** authoritative `production_jobs` row with multiple `production_job_members` snapshot rows — physical quantity is never duplicated per member.
- Transitioning an active job from Individual to Group requires an audited transition RPC preserving original rate snapshots.
