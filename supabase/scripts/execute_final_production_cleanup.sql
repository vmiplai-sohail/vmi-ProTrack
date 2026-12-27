-- ============================================================================
-- VMI ProTrack — Authorized Final Production Cleanup & Master Admin Transition
-- Project: dikiomwndbkwborrxtum (VMIPL-ProTrack-Dev -> Production Backend)
-- Master Admin UUID (preserved & converted): 9f948a4c-363b-4cdf-be9e-d1e043bb9925
--   username: vivek
--   email:    vmiplai@gmail.com
--   role:     plant_head (Plant Head / Master Admin)
--   password: Old demo password destroyed via CSPRNG bcrypt; owner sets
--             permanent password via email recovery / Supabase Auth Dashboard.
-- ============================================================================

BEGIN;

-- Guard: Verify target Master Admin profile & plant_head role exist.
DO $$
DECLARE
  v_ok BOOLEAN;
BEGIN
  SELECT EXISTS (
    SELECT 1
    FROM public.management_profiles mp
    JOIN public.user_business_units ubu ON ubu.user_id = mp.id
    JOIN public.roles r ON r.id = ubu.role_id
    WHERE mp.id = '9f948a4c-363b-4cdf-be9e-d1e043bb9925'
      AND r.code = 'plant_head'
  ) INTO v_ok;
  IF NOT v_ok THEN
    RAISE EXCEPTION 'ABORT: Target Master Admin UUID not found with plant_head role!';
  END IF;
END $$;

-- Temporarily disable mutation/sum triggers solely inside this transaction.
ALTER TABLE public.audit_events DISABLE TRIGGER trg_audit_no_update;
ALTER TABLE public.earnings_transactions DISABLE TRIGGER trg_earnings_immutability;
ALTER TABLE public.group_members DISABLE TRIGGER trg_group_members_sum;

-- 1. Operational, inspection, financial, notification & sync data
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

-- 2. Excel staging, master change log & proposed accounts
DELETE FROM public.excel_import_staging;
DELETE FROM public.excel_import_mappings;
DELETE FROM public.excel_import_batches;
DELETE FROM public.master_change_log;
DELETE FROM public.proposed_management_accounts;

-- 3. Manufacturing master data (all synthetic/demo/previously uploaded records)
DELETE FROM public.drawing_balloons;
DELETE FROM public.inspection_parameters;
DELETE FROM public.inspection_template_revisions;
DELETE FROM public.inspection_templates;
DELETE FROM public.measuring_instruments;

DELETE FROM public.group_members;
DELETE FROM public.group_revisions;
DELETE FROM public.production_groups;

DELETE FROM public.piece_rate_revisions;
DELETE FROM public.piece_rates;
DELETE FROM public.part_operation_machines;
DELETE FROM public.part_operations;
DELETE FROM public.part_revisions;
UPDATE public.parts SET drawing_doc_id = NULL;
UPDATE public.engineering_documents SET part_id = NULL;
DELETE FROM public.engineering_documents;
DELETE FROM public.parts;
DELETE FROM public.customers;

DELETE FROM public.machine_operations;
DELETE FROM public.machines;
DELETE FROM public.operations;

DELETE FROM public.rejection_reasons;
DELETE FROM public.rework_reasons;

-- 4. Remove all historical demo audit events (already archived externally!)
DELETE FROM public.audit_events;

-- 5. Employee auth, employees & contractors (before registered_devices!)
DELETE FROM app_private.employee_sessions;
DELETE FROM app_private.auth_attempts;
DELETE FROM app_private.employee_authentication;
DELETE FROM public.employee_business_units;
DELETE FROM public.employees;
DELETE FROM public.contractors;

-- 6. Devices & tablet credentials
DELETE FROM app_private.device_credentials;
DELETE FROM public.device_revocations;
DELETE FROM public.device_enrollments;
DELETE FROM public.registered_devices;

-- 7. Convert existing Vivek Mittal account into permanent Master Admin
--    and remove all demo credentials & aliases.
UPDATE public.management_profiles
SET username = 'vivek',
    email = 'vmiplai@gmail.com',
    full_name = 'Vivek Mittal',
    designation = 'Plant Head / Master Admin',
    is_active = TRUE,
    updated_at = NOW()
WHERE id = '9f948a4c-363b-4cdf-be9e-d1e043bb9925';

UPDATE auth.users
SET email = 'vmiplai@gmail.com',
    email_confirmed_at = COALESCE(email_confirmed_at, NOW()),
    encrypted_password = extensions.crypt(encode(extensions.gen_random_bytes(32), 'hex'), extensions.gen_salt('bf')),
    raw_user_meta_data = COALESCE(raw_user_meta_data, '{}'::jsonb) || jsonb_build_object(
      'full_name', 'Vivek Mittal',
      'username', 'vivek',
      'email', 'vmiplai@gmail.com',
      'email_verified', true
    ),
    updated_at = NOW()
WHERE id = '9f948a4c-363b-4cdf-be9e-d1e043bb9925';

UPDATE auth.identities
SET identity_data = jsonb_build_object(
  'sub', '9f948a4c-363b-4cdf-be9e-d1e043bb9925',
  'email', 'vmiplai@gmail.com',
  'email_verified', true,
  'phone_verified', false
),
updated_at = NOW()
WHERE user_id = '9f948a4c-363b-4cdf-be9e-d1e043bb9925';

-- 8. Ensure exactly 1 active plant_head BU assignment (all business units scope)
DELETE FROM public.user_business_units
WHERE user_id <> '9f948a4c-363b-4cdf-be9e-d1e043bb9925';

UPDATE public.user_business_units
SET business_unit_id = NULL,
    is_active = TRUE
WHERE user_id = '9f948a4c-363b-4cdf-be9e-d1e043bb9925';

-- 9. Delete all other management & temporary/kiosk auth users + sessions
DELETE FROM public.management_profiles
WHERE id <> '9f948a4c-363b-4cdf-be9e-d1e043bb9925';

DELETE FROM auth.refresh_tokens;
DELETE FROM auth.sessions;
DELETE FROM auth.identities
WHERE user_id <> '9f948a4c-363b-4cdf-be9e-d1e043bb9925';
DELETE FROM auth.users
WHERE id <> '9f948a4c-363b-4cdf-be9e-d1e043bb9925';

-- 10. Preserve exact 5 Business Units (Machining active, 4 inactive)
UPDATE public.business_units
SET is_active = (name = 'Machining Business Unit');

-- 11. Production branding & disabled Google Sheets config
UPDATE public.organization_settings
SET app_name = 'VMI ProTrack',
    updated_by = '9f948a4c-363b-4cdf-be9e-d1e043bb9925',
    updated_at = NOW();

UPDATE public.google_sheets_config
SET is_enabled = FALSE
WHERE is_enabled = TRUE;

-- 12. Record the single permanent cleanup audit event
INSERT INTO public.audit_events (
  actor_user_id, actor_role, action, entity_type, entity_id, revised_value, reason
) VALUES (
  '9f948a4c-363b-4cdf-be9e-d1e043bb9925',
  'plant_head',
  'production.final_cleanup_completed',
  'system',
  'dikiomwndbkwborrxtum',
  jsonb_build_object(
    'master_admin_username', 'vivek',
    'master_admin_email', 'vmiplai@gmail.com',
    'backup_archive', '2026-12-27_pre_cleanup + 2026-12-27_final_pre_cleanup_archive',
    'demo_password_invalidated', true,
    'storage_objects_deleted', 7
  ),
  'Owner-authorized complete demo cleanup and transition to production backend.'
);

-- Re-enable all 3 triggers before commit!
ALTER TABLE public.audit_events ENABLE TRIGGER trg_audit_no_update;
ALTER TABLE public.earnings_transactions ENABLE TRIGGER trg_earnings_immutability;
ALTER TABLE public.group_members ENABLE TRIGGER trg_group_members_sum;

-- 13. Strict zero-count verification assertions (aborts transaction if ANY mismatch!)
DO $$
DECLARE
  v_bu INT; v_bu_act INT; v_mp INT; v_au INT; v_sess INT; v_emp INT;
  v_cust INT; v_cont INT; v_part INT; v_mach INT; v_op INT; v_rate INT;
  v_job INT; v_ir INT; v_doc INT; v_dev INT; v_tx INT; v_so INT; v_roles INT;
  v_sum NUMERIC;
BEGIN
  SELECT count(*), count(*) FILTER (WHERE is_active) INTO v_bu, v_bu_act FROM public.business_units;
  SELECT count(*) INTO v_mp FROM public.management_profiles;
  SELECT count(*) INTO v_au FROM auth.users;
  SELECT count(*) INTO v_sess FROM auth.sessions;
  SELECT count(*) INTO v_emp FROM public.employees;
  SELECT count(*) INTO v_cust FROM public.customers;
  SELECT count(*) INTO v_cont FROM public.contractors;
  SELECT count(*) INTO v_part FROM public.parts;
  SELECT count(*) INTO v_mach FROM public.machines;
  SELECT count(*) INTO v_op FROM public.operations;
  SELECT count(*) INTO v_rate FROM public.piece_rates;
  SELECT count(*) INTO v_job FROM public.production_jobs;
  SELECT count(*) INTO v_ir FROM public.inspection_reports;
  SELECT count(*) INTO v_doc FROM public.engineering_documents;
  SELECT count(*) INTO v_dev FROM public.registered_devices;
  SELECT count(*), COALESCE(sum(amount), 0) INTO v_tx, v_sum FROM public.earnings_transactions;
  SELECT count(*) INTO v_so FROM storage.objects;
  SELECT count(*) INTO v_roles FROM public.roles;

  IF v_bu <> 5 OR v_bu_act <> 1 THEN RAISE EXCEPTION 'BU count mismatch: %/%', v_bu, v_bu_act; END IF;
  IF v_roles <> 6 THEN RAISE EXCEPTION 'Roles mismatch: %', v_roles; END IF;
  IF v_mp <> 1 OR v_au <> 1 THEN RAISE EXCEPTION 'Admin count mismatch: mp=%, au=%', v_mp, v_au; END IF;
  IF v_sess <> 0 THEN RAISE EXCEPTION 'Sessions remaining: %', v_sess; END IF;
  IF v_emp + v_cust + v_cont + v_part + v_mach + v_op + v_rate + v_job + v_ir + v_doc + v_dev + v_tx + v_so <> 0 THEN
    RAISE EXCEPTION 'Residual data detected! emp=%,cust=%,cont=%,part=%,mach=%,op=%,rate=%,job=%,ir=%,doc=%,dev=%,tx=%,so=%',
      v_emp,v_cust,v_cont,v_part,v_mach,v_op,v_rate,v_job,v_ir,v_doc,v_dev,v_tx,v_so;
  END IF;
  IF v_sum <> 0 THEN RAISE EXCEPTION 'Earnings sum not zero: %', v_sum; END IF;
END $$;

COMMIT;
