# SERVER_BUSINESS_RULES.md — VMIPL ProTrack

All critical business rules are independently enforced on PostgreSQL in Migration `006` ([`20261222000600_atomic_rpcs.sql`](file:///c:/Nexora%20Growth/APP%20Data/VMIPL-ProTrack/supabase/migrations/20261222000600_atomic_rpcs.sql)). Client validation improves UX only and is never trusted.

| Rule | Server Enforcement |
|---|---|
| Exact 5 BUs; Phase 1 Machining active only | `fn_start_production_job` checks `business_units.is_active = true`; `fn_toggle_business_unit` blocks deactivation if open/hold jobs exist. |
| No manual batch entry; unique offline-safe ID | `production_batches.id` accepts client UUIDv4; `display_batch_number` (`B-YYYYMMDD-NNNN`) generated safely via `pg_advisory_xact_lock`. |
| Mandatory fresh FPI for **every new batch** | `new_batch` initializes `inspection_status = 'not_submitted'`; prior batch approvals never apply. |
| Continue batch compatibility | `continue_batch` validates BU, machine, part, operation, drawing revision, status `<> 'closed'`, and zero quality hold. |
| Anti-bypass for Quality Hold | `new_batch` checks for active `quality_holds` on the same `setup_id` and rejects replacement batches until resolved. |
| Machine-level ownership | `FOR UPDATE` row lock on `machines` + partial unique index `uq_active_machine_job` on `(machine_id) WHERE status IN ('active','on_hold')`. Same employee **may** run multiple *different* machines simultaneously. |
| Exact tolerance evaluation | `fn_save_or_submit_fpi` computes `lower = nominal + lower_tolerance`, `upper = nominal + upper_tolerance`, `result`, and `deviation_from_limit` using `NUMERIC(14,4)` and freezes `parameter_snapshot`. |
| Hard NG approval lockout | Mandatory NG immediately creates `quality_holds`, sets setup/batch/job to `on_hold`, and `fn_decide_fpi` hard-blocks `'approved'` even if header flags are manipulated. |
| Approved FPI immutability | Approved inspections cannot be edited; reinspection always creates a linked new attempt (`attempt_no + 1`, `previous_attempt_id`). |
| Mandatory QC gate | `fn_decide_fpi`, `fn_record_quality_disposition`, and `fn_release_quality_hold` require `is_quality_supervisor()`. Plant Head cannot bypass. |
| Quantity constraints | `total_qty > 0`, `rejected_qty >= 0`, `rework_qty >= 0`, `rejected_qty + rework_qty <= total_qty`, generated `accepted_qty = total - rejected - rework`. |
| Return & resubmission history | `fn_return_production` requires remarks and logs `production_corrections`. `fn_resubmit_production` preserves version 1 (`is_current = false`) and inserts version 2 (`is_current = true`). |
| Duplicate prevention | Every mutation requires a unique `idempotency_key` UUID and locks target rows (`FOR UPDATE`); `production_approvals.submission_id` and `inspection_approvals.inspection_report_id` are `UNIQUE`. |
| IST operational date | `app_private.fn_resolve_ist_shift` converts timestamps to `Asia/Kolkata`: Day `08:00–20:00`, Night `20:00–08:00` next day (shift date = shift **start** date). |
| No photography / no targets / no payroll | Zero photo buckets, zero target columns, zero attendance/PF/ESIC/salary deduction tables in Phase 1. |
