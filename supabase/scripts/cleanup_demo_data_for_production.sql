-- ============================================================================
-- VMI ProTrack — Controlled Demo Data Cleanup Script (REVIEW BEFORE EXECUTION)
-- ============================================================================
-- PURPOSE:
--   Wipe confirmed synthetic/demonstration records AFTER a verified backup and
--   AFTER the company-authorized Master Admin account login is verified.
--
-- IMPORTANT RECOMMENDATION:
--   For official production launch, creating a BRAND-NEW Supabase project
--   (`VMI-ProTrack-Production`, region: ap-south-1) and running forward-only
--   migrations 001..020 produces a 100% clean database with ZERO audit-trigger
--   bypasses and ZERO residual demo audit history.
--
-- SAFETY GATES:
--   1. Back up the database + storage drawings BEFORE running this script.
--   2. Verify the NEW Master Admin email/account can log in BEFORE removing
--      any existing Plant Head access.
--   3. Keep all 5 exact Business Units (Machining = active, other 4 = inactive).
--   4. Preserve all 6 roles, permissions, shifts, and application settings.
--   5. Replace :'master_admin_user_id' with the verified Master Admin UUID.
-- ============================================================================

-- UNCOMMENT ONLY AFTER BACKUP & MASTER ADMIN VERIFICATION:
-- \set ON_ERROR_STOP on
-- \set master_admin_user_id 'REPLACE-WITH-VERIFIED-MASTER-ADMIN-UUID'

BEGIN;

-- Guard 1: Abort if no verified Master Admin exists.
DO $$
DECLARE
  v_admin_count INTEGER;
BEGIN
  SELECT COUNT(*) INTO v_admin_count
  FROM public.management_profiles mp
  JOIN public.user_business_units ubu ON ubu.user_id = mp.user_id
  JOIN public.roles r ON r.id = ubu.role_id
  WHERE r.code = 'plant_head'
    AND mp.is_active = TRUE
    AND ubu.is_active = TRUE;

  IF v_admin_count < 1 THEN
    RAISE EXCEPTION 'ABORTED: At least 1 active plant_head Master Admin must exist before cleanup!';
  END IF;
END $$;

-- 1. Operational, inspection, financial & sync records (child-to-parent order)
DELETE FROM public.google_sheets_sync_outbox;
DELETE FROM public.app_notifications;
DELETE FROM public.notifications;
DELETE FROM public.synchronization_conflicts;
DELETE FROM public.synchronization_events;

DELETE FROM public.earnings_adjustments;
DELETE FROM public.earnings_transactions;
DELETE FROM public.earning_period_closures;
DELETE FROM public.earning_periods;

DELETE FROM public.production_approvals;
DELETE FROM public.production_corrections;
DELETE FROM public.production_handovers;
DELETE FROM public.rejection_records;
DELETE FROM public.rework_records;
DELETE FROM public.production_submissions;
DELETE FROM public.production_job_members;

DELETE FROM public.quality_dispositions;
DELETE FROM public.quality_holds;
DELETE FROM public.inspection_approvals;
DELETE FROM public.inspection_observations;
DELETE FROM public.in_process_inspections;
DELETE FROM public.inspection_reports;

DELETE FROM public.production_jobs;
DELETE FROM public.production_batches;
DELETE FROM public.machine_setups;

-- 2. Excel staging & proposed accounts
DELETE FROM public.excel_import_staging;
DELETE FROM public.excel_import_mappings;
DELETE FROM public.excel_import_batches;
DELETE FROM public.proposed_management_accounts;

-- 3. Manufacturing master data (synthetic demo records)
DELETE FROM public.drawing_balloons;
DELETE FROM public.engineering_documents;
DELETE FROM public.inspection_parameters;
DELETE FROM public.inspection_template_revisions;
DELETE FROM public.inspection_templates;
DELETE FROM public.measuring_instruments;

DELETE FROM public.piece_rate_revisions;
DELETE FROM public.piece_rates;
DELETE FROM public.part_operation_machines;
DELETE FROM public.part_operations;
DELETE FROM public.part_revisions;
DELETE FROM public.parts;
DELETE FROM public.customers;

DELETE FROM public.machine_operations;
DELETE FROM public.machines;
DELETE FROM public.operations;

DELETE FROM public.group_members;
DELETE FROM public.group_revisions;
DELETE FROM public.production_groups;

DELETE FROM public.rejection_reasons;
DELETE FROM public.rework_reasons;

-- 4. Device credentials & enrollments
DELETE FROM app_private.device_credentials;
DELETE FROM public.device_revocations;
DELETE FROM public.device_enrollments;
DELETE FROM public.registered_devices;

-- 5. Employee authentication & synthetic employees / contractors
DELETE FROM app_private.employee_sessions;
DELETE FROM app_private.auth_attempts;
DELETE FROM app_private.employee_authentication;
DELETE FROM public.employee_business_units;
DELETE FROM public.employees;
DELETE FROM public.contractors;

-- 6. Preserve exact 5 Business Units (Machining = active, other 4 = inactive)
UPDATE public.business_units
SET is_active = (name = 'Machining Business Unit');

-- 7. Keep Google Sheets integration disabled until credentials are configured
UPDATE public.google_sheets_config
SET is_enabled = FALSE
WHERE is_enabled = TRUE;

-- 8. Verify non-admin test accounts removal (manually supply verified Master Admin UUID!)
--    DELETE FROM public.user_business_units WHERE user_id <> :'master_admin_user_id';
--    DELETE FROM public.management_profiles WHERE user_id <> :'master_admin_user_id';
--    (Then delete corresponding non-admin users in Supabase Auth Dashboard.)

-- 9. Post-cleanup verification check
DO $$
DECLARE
  v_bu_total INTEGER;
  v_bu_active INTEGER;
  v_jobs INTEGER;
  v_emps INTEGER;
  v_parts INTEGER;
  v_ledger INTEGER;
BEGIN
  SELECT COUNT(*), COUNT(*) FILTER (WHERE is_active) INTO v_bu_total, v_bu_active FROM public.business_units;
  SELECT COUNT(*) INTO v_jobs FROM public.production_jobs;
  SELECT COUNT(*) INTO v_emps FROM public.employees;
  SELECT COUNT(*) INTO v_parts FROM public.parts;
  SELECT COUNT(*) INTO v_ledger FROM public.earnings_transactions;

  IF v_bu_total <> 5 OR v_bu_active <> 1 THEN
    RAISE EXCEPTION 'CHECK FAILED: Expected 5 BUs (1 active), got % (% active)', v_bu_total, v_bu_active;
  END IF;
  IF v_jobs <> 0 OR v_emps <> 0 OR v_parts <> 0 OR v_ledger <> 0 THEN
    RAISE EXCEPTION 'CHECK FAILED: Residual records remain (jobs=%, emps=%, parts=%, ledger=%)', v_jobs, v_emps, v_parts, v_ledger;
  END IF;
END $$;

-- Switch ROLLBACK to COMMIT only when executing intentionally after dry-run review!
ROLLBACK;
