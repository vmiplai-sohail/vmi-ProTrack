-- ============================================================================
-- Migration 021: Final Master Implementation Backend Hardening
--   1. Employee optional Business Unit + effective-dated multi-BU transfer RPC
--   2. Private `employee-photos` storage bucket (150 KB max, WebP/JPEG only)
--   3. `in_process_inspection` + All Plant Locations in current_authorized_bu_ids()
--   4. Machine maintenance status + real-time availability + emergency release
--   5. Strengthened `fn_start_production_job` (unassigned BU, maintenance, 23505 lock)
--   6. Editable Shift Management (custom shifts, breaks, BU scope, effective date)
--   7. Atomic 7-sheet Excel import RPC with multi-machine mapping (CNC-01,CNC-02)
--   8. Enhanced readiness summary + Plant Head backup slice export RPC
-- ============================================================================

-- 1. Employee Optional Business Unit
ALTER TABLE public.employees
  ALTER COLUMN default_bu_id DROP NOT NULL;

-- 2. Private Storage Bucket for Employee Profile Photos (150 KB, WebP/JPEG only)
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'employee-photos',
  'employee-photos',
  false,
  153600,
  ARRAY['image/webp', 'image/jpeg']::text[]
)
ON CONFLICT (id) DO UPDATE
SET public = false,
    file_size_limit = 153600,
    allowed_mime_types = ARRAY['image/webp', 'image/jpeg']::text[];

DROP POLICY IF EXISTS emp_photos_plant_head_all ON storage.objects;
CREATE POLICY emp_photos_plant_head_all ON storage.objects
  FOR ALL TO authenticated
  USING (bucket_id = 'employee-photos' AND app_private.is_plant_head())
  WITH CHECK (bucket_id = 'employee-photos' AND app_private.is_plant_head());

DROP POLICY IF EXISTS emp_photos_mgmt_read ON storage.objects;
CREATE POLICY emp_photos_mgmt_read ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'employee-photos' AND app_private.is_management());

DROP POLICY IF EXISTS emp_photos_self_read ON storage.objects;
CREATE POLICY emp_photos_self_read ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'employee-photos'
    AND app_private.current_employee_id() IS NOT NULL
    AND name LIKE (app_private.current_employee_id()::text || '/%')
  );

-- 3. Fix `current_authorized_bu_ids()` to include `in_process_inspection`
--    and All Plant Locations (business_unit_id IS NULL)!
CREATE OR REPLACE FUNCTION app_private.current_authorized_bu_ids()
RETURNS SETOF UUID
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private
AS $$
  SELECT bu.id FROM public.business_units bu
  WHERE app_private.is_plant_head()
  UNION
  SELECT bu.id FROM public.business_units bu
  WHERE app_private.is_operational_head() AND bu.is_active = true
  UNION
  SELECT COALESCE(ubu.business_unit_id, bu.id)
  FROM public.user_business_units ubu
  JOIN public.roles r ON r.id = ubu.role_id
  LEFT JOIN public.business_units bu ON ubu.business_unit_id IS NULL AND bu.is_active = true
  WHERE ubu.user_id = app_private.current_management_user_id()
    AND ubu.is_active = true
    AND r.code IN ('production_supervisor', 'quality_supervisor', 'in_process_inspection')
    AND COALESCE(ubu.business_unit_id, bu.id) IS NOT NULL
  UNION
  SELECT ebu.business_unit_id
  FROM public.employee_business_units ebu
  JOIN public.business_units bu ON bu.id = ebu.business_unit_id
  WHERE ebu.employee_id = app_private.current_employee_id()
    AND ebu.is_active = true
    AND bu.is_active = true
    AND ebu.effective_from <= (now() AT TIME ZONE 'Asia/Kolkata')::date
    AND (ebu.effective_until IS NULL OR ebu.effective_until >= (now() AT TIME ZONE 'Asia/Kolkata')::date);
$$;

-- 4. Machine Maintenance Columns
ALTER TABLE public.machines
  ADD COLUMN IF NOT EXISTS is_under_maintenance BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS maintenance_reason TEXT,
  ADD COLUMN IF NOT EXISTS maintenance_updated_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS maintenance_updated_by UUID;

-- 5. Complete Shift Management Columns (preserve existing timings!)
ALTER TABLE public.shifts DROP CONSTRAINT IF EXISTS shifts_code_check;
ALTER TABLE public.shifts
  ADD COLUMN IF NOT EXISTS break_minutes INT NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS shift_kind TEXT NOT NULL DEFAULT 'day',
  ADD COLUMN IF NOT EXISTS business_unit_id UUID REFERENCES public.business_units(id),
  ADD COLUMN IF NOT EXISTS effective_from DATE NOT NULL DEFAULT (now() AT TIME ZONE 'Asia/Kolkata')::date,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT now();

UPDATE public.shifts SET shift_kind = 'night' WHERE code = 'NIGHT' AND shift_kind <> 'night';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'shifts_kind_check'
  ) THEN
    ALTER TABLE public.shifts
      ADD CONSTRAINT shifts_kind_check CHECK (shift_kind IN ('day', 'night'));
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'shifts_break_nonneg_check'
  ) THEN
    ALTER TABLE public.shifts
      ADD CONSTRAINT shifts_break_nonneg_check CHECK (break_minutes >= 0 AND break_minutes <= 240);
  END IF;
END $$;

-- 6. Strengthen Employee BU Assignment RPC (Effective-Dated Multi-BU + History)
CREATE OR REPLACE FUNCTION public.fn_assign_employee_business_units(
  p_employee_id UUID,
  p_business_unit_ids UUID[],
  p_default_bu_id UUID DEFAULT NULL,
  p_effective_from DATE DEFAULT NULL,
  p_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_actor UUID := app_private.current_management_user_id();
  v_eff DATE := COALESCE(p_effective_from, (now() AT TIME ZONE 'Asia/Kolkata')::date);
  v_prev UUID[];
  v_bu UUID;
  v_next_default UUID;
BEGIN
  IF v_actor IS NULL OR NOT app_private.is_plant_head() THEN
    RAISE EXCEPTION 'Only Plant Head can modify employee business unit assignments';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.employees WHERE id = p_employee_id) THEN
    RAISE EXCEPTION 'Employee not found';
  END IF;

  SELECT ARRAY_AGG(business_unit_id) INTO v_prev
  FROM public.employee_business_units
  WHERE employee_id = p_employee_id AND is_active = true AND effective_until IS NULL;

  -- Close previous open assignments that are removed (preserves full history!)
  UPDATE public.employee_business_units
  SET is_active = false,
      effective_until = GREATEST(effective_from, v_eff - 1)
  WHERE employee_id = p_employee_id
    AND is_active = true
    AND (p_business_unit_ids IS NULL OR NOT (business_unit_id = ANY(p_business_unit_ids)));

  IF p_business_unit_ids IS NOT NULL AND array_length(p_business_unit_ids, 1) > 0 THEN
    FOREACH v_bu IN ARRAY p_business_unit_ids LOOP
      INSERT INTO public.employee_business_units (employee_id, business_unit_id, effective_from, is_active)
      VALUES (p_employee_id, v_bu, v_eff, true)
      ON CONFLICT (employee_id, business_unit_id, effective_from)
      DO UPDATE SET is_active = true, effective_until = NULL;
    END LOOP;
    v_next_default := COALESCE(
      CASE WHEN p_default_bu_id = ANY(p_business_unit_ids) THEN p_default_bu_id ELSE NULL END,
      p_business_unit_ids[1]
    );
  ELSE
    v_next_default := NULL;
  END IF;

  UPDATE public.employees
  SET default_bu_id = v_next_default,
      updated_at = now()
  WHERE id = p_employee_id;

  INSERT INTO public.audit_events (
    actor_user_id, actor_role, action, entity_type, entity_id,
    previous_value, revised_value, reason
  ) VALUES (
    v_actor, 'plant_head', 'employee.bu_assigned', 'employees', p_employee_id::text,
    jsonb_build_object('business_unit_ids', COALESCE(v_prev, ARRAY[]::UUID[])),
    jsonb_build_object('business_unit_ids', COALESCE(p_business_unit_ids, ARRAY[]::UUID[]), 'default_bu_id', v_next_default, 'effective_from', v_eff),
    COALESCE(NULLIF(trim(p_reason), ''), 'Business unit assignment updated')
  );

  RETURN jsonb_build_object('employee_id', p_employee_id, 'default_bu_id', v_next_default, 'count', COALESCE(array_length(p_business_unit_ids, 1), 0));
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_get_employee_bu_assignments(p_employee_id UUID)
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private
AS $$
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id', ebu.id,
    'business_unit_id', ebu.business_unit_id,
    'business_unit_name', bu.name,
    'effective_from', ebu.effective_from,
    'effective_until', ebu.effective_until,
    'is_active', ebu.is_active
  ) ORDER BY ebu.is_active DESC, ebu.effective_from DESC), '[]'::jsonb)
  FROM public.employee_business_units ebu
  JOIN public.business_units bu ON bu.id = ebu.business_unit_id
  WHERE ebu.employee_id = p_employee_id
    AND (app_private.is_plant_head() OR app_private.is_operational_head() OR app_private.current_employee_id() = p_employee_id);
$$;

-- 7. Employee Photo Setter RPC (returns previous path so caller cleans old blob)
CREATE OR REPLACE FUNCTION public.fn_set_employee_photo(
  p_employee_id UUID,
  p_storage_path TEXT, -- NULL removes photo
  p_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_actor UUID := app_private.current_management_user_id();
  v_prev TEXT;
BEGIN
  IF v_actor IS NULL OR NOT app_private.is_plant_head() THEN
    RAISE EXCEPTION 'Only Plant Head can update employee photographs';
  END IF;
  SELECT profile_photo_url INTO v_prev FROM public.employees WHERE id = p_employee_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Employee not found';
  END IF;

  UPDATE public.employees
  SET profile_photo_url = NULLIF(trim(COALESCE(p_storage_path, '')), ''),
      updated_at = now()
  WHERE id = p_employee_id;

  INSERT INTO public.audit_events (
    actor_user_id, actor_role, action, entity_type, entity_id,
    previous_value, revised_value, reason
  ) VALUES (
    v_actor, 'plant_head',
    CASE WHEN p_storage_path IS NULL OR trim(p_storage_path) = '' THEN 'employee.photo_removed' ELSE 'employee.photo_updated' END,
    'employees', p_employee_id::text,
    jsonb_build_object('profile_photo_url', v_prev),
    jsonb_build_object('profile_photo_url', p_storage_path),
    COALESCE(NULLIF(trim(p_reason), ''), 'Profile photograph updated')
  );

  RETURN jsonb_build_object('employee_id', p_employee_id, 'previous_path', v_prev, 'new_path', p_storage_path);
END;
$$;

-- 8. Machine Maintenance Toggle RPC
CREATE OR REPLACE FUNCTION public.fn_set_machine_maintenance(
  p_machine_id UUID,
  p_under_maintenance BOOLEAN,
  p_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_actor UUID := app_private.current_management_user_id();
  v_m public.machines%ROWTYPE;
BEGIN
  IF v_actor IS NULL OR NOT (app_private.is_plant_head() OR app_private.is_production_supervisor()) THEN
    RAISE EXCEPTION 'Not authorized to change machine maintenance status';
  END IF;
  SELECT * INTO v_m FROM public.machines WHERE id = p_machine_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Machine not found'; END IF;
  IF NOT app_private.can_access_bu(v_m.business_unit_id) THEN
    RAISE EXCEPTION 'Not authorized for this business unit';
  END IF;

  UPDATE public.machines
  SET is_under_maintenance = p_under_maintenance,
      maintenance_reason = CASE WHEN p_under_maintenance THEN NULLIF(trim(COALESCE(p_reason, '')), '') ELSE NULL END,
      maintenance_updated_at = now(),
      maintenance_updated_by = v_actor,
      updated_at = now()
  WHERE id = p_machine_id;

  INSERT INTO public.audit_events (
    actor_user_id, actor_role, action, entity_type, entity_id,
    previous_value, revised_value, reason
  ) VALUES (
    v_actor, CASE WHEN app_private.is_plant_head() THEN 'plant_head' ELSE 'production_supervisor' END,
    'machine.maintenance_changed', 'machines', p_machine_id::text,
    jsonb_build_object('is_under_maintenance', v_m.is_under_maintenance),
    jsonb_build_object('is_under_maintenance', p_under_maintenance),
    COALESCE(NULLIF(trim(p_reason), ''), 'Maintenance status updated')
  );

  RETURN jsonb_build_object('machine_id', p_machine_id, 'is_under_maintenance', p_under_maintenance);
END;
$$;

-- 9. Real-Time Machine Availability RPC (Management + Authorized Employees)
CREATE OR REPLACE FUNCTION public.fn_get_machine_availability(
  p_business_unit_id UUID DEFAULT NULL
)
RETURNS TABLE (
  machine_id UUID,
  machine_number TEXT,
  machine_name TEXT,
  business_unit_id UUID,
  business_unit_name TEXT,
  is_active BOOLEAN,
  is_under_maintenance BOOLEAN,
  maintenance_reason TEXT,
  availability_status TEXT,
  is_available BOOLEAN,
  active_job_id UUID,
  active_job_code TEXT,
  operator_employee_id UUID,
  operator_name TEXT,
  operator_code TEXT,
  part_number TEXT,
  operation_name TEXT,
  display_batch_number TEXT,
  fpi_status TEXT,
  started_at TIMESTAMPTZ
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private
AS $$
  SELECT
    m.id,
    m.machine_number,
    m.machine_name,
    m.business_unit_id,
    bu.name,
    m.is_active,
    m.is_under_maintenance,
    m.maintenance_reason,
    CASE
      WHEN NOT m.is_active THEN 'inactive'
      WHEN m.is_under_maintenance THEN 'maintenance'
      WHEN j.id IS NOT NULL AND (j.status = 'on_hold' OR b.inspection_status IN ('quality_hold', 'rejected')) THEN 'quality_hold'
      WHEN j.id IS NOT NULL AND COALESCE(b.inspection_status, 'not_submitted') IN ('not_submitted', 'draft', 'pending_quality_approval', 'reinspection_required') THEN 'awaiting_fpi'
      WHEN j.id IS NOT NULL THEN 'running'
      ELSE 'available'
    END AS availability_status,
    (m.is_active AND NOT m.is_under_maintenance AND j.id IS NULL) AS is_available,
    j.id,
    j.job_code,
    e.id,
    e.full_name,
    e.employee_code,
    p.part_number,
    o.operation_name,
    b.display_batch_number,
    b.inspection_status,
    j.started_at
  FROM public.machines m
  JOIN public.business_units bu ON bu.id = m.business_unit_id
  LEFT JOIN public.production_jobs j
    ON j.machine_id = m.id AND j.status IN ('active', 'on_hold')
  LEFT JOIN public.employees e ON e.id = j.started_by_employee_id
  LEFT JOIN public.parts p ON p.id = j.part_id
  LEFT JOIN public.operations o ON o.id = j.operation_id
  LEFT JOIN public.production_batches b ON b.id = j.batch_id
  WHERE (p_business_unit_id IS NULL OR m.business_unit_id = p_business_unit_id)
    AND app_private.can_access_bu(m.business_unit_id)
  ORDER BY
    CASE
      WHEN j.id IS NOT NULL AND (j.status = 'on_hold' OR b.inspection_status IN ('quality_hold', 'rejected')) THEN 1
      WHEN j.id IS NOT NULL AND COALESCE(b.inspection_status, 'not_submitted') IN ('not_submitted', 'draft', 'pending_quality_approval', 'reinspection_required') THEN 2
      WHEN j.id IS NOT NULL THEN 3
      WHEN m.is_under_maintenance THEN 4
      WHEN m.is_active THEN 5
      ELSE 6
    END,
    m.machine_number;
$$;

-- 10. Emergency Machine Release RPC (Plant Head + Production Supervisor)
CREATE OR REPLACE FUNCTION public.fn_emergency_release_machine(
  p_machine_id UUID,
  p_action TEXT, -- 'cancel' | 'close'
  p_reason TEXT,
  p_actual_qty INT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_actor UUID := app_private.current_management_user_id();
  v_role TEXT := CASE WHEN app_private.is_plant_head() THEN 'plant_head' ELSE 'production_supervisor' END;
  v_job public.production_jobs%ROWTYPE;
  v_batch public.production_batches%ROWTYPE;
  v_hold_exists BOOLEAN;
BEGIN
  IF v_actor IS NULL OR NOT (app_private.is_plant_head() OR app_private.is_production_supervisor()) THEN
    RAISE EXCEPTION 'Only Master Admin or Production Supervisor can release an occupied machine';
  END IF;
  IF p_reason IS NULL OR length(trim(p_reason)) < 5 THEN
    RAISE EXCEPTION 'A mandatory reason (at least 5 characters) is required for emergency machine release';
  END IF;
  IF p_action NOT IN ('cancel', 'close') THEN
    RAISE EXCEPTION 'Invalid emergency release action: %', p_action;
  END IF;

  SELECT * INTO v_job
  FROM public.production_jobs
  WHERE machine_id = p_machine_id AND status IN ('active', 'on_hold')
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No active production job found on this machine';
  END IF;
  IF NOT app_private.can_access_bu(v_job.business_unit_id) THEN
    RAISE EXCEPTION 'Not authorized for this business unit';
  END IF;

  SELECT * INTO v_batch FROM public.production_batches WHERE id = v_job.batch_id;
  SELECT EXISTS (
    SELECT 1 FROM public.quality_holds qh WHERE qh.batch_id = v_job.batch_id AND qh.status = 'active'
  ) INTO v_hold_exists;

  -- Never bypass an unresolved quality hold!
  IF v_hold_exists OR v_job.status = 'on_hold' OR v_batch.inspection_status IN ('quality_hold', 'rejected') THEN
    RAISE EXCEPTION 'This machine has an active Quality Hold. Resolve the quality disposition before releasing the machine.';
  END IF;

  IF p_action = 'close' AND (p_actual_qty IS NOT NULL AND p_actual_qty < 0) THEN
    RAISE EXCEPTION 'Actual quantity cannot be negative';
  END IF;

  IF p_action = 'close' AND COALESCE(p_actual_qty, 0) > 0 THEN
    -- Record submission without auto-approving quantities/earnings!
    INSERT INTO public.production_submissions (
      job_id, version_no, is_current, total_qty, employee_entered_qty,
      rejected_qty, rework_qty, remarks, submitted_by_employee_id
    ) VALUES (
      v_job.id,
      COALESCE((SELECT MAX(version_no) + 1 FROM public.production_submissions WHERE job_id = v_job.id), 1),
      true, p_actual_qty, p_actual_qty, 0, 0,
      'Emergency release closure: ' || trim(p_reason),
      v_job.started_by_employee_id
    );
    UPDATE public.production_jobs
    SET status = 'submitted', ended_at = now()
    WHERE id = v_job.id;
  ELSE
    UPDATE public.production_jobs
    SET status = 'closed', ended_at = now()
    WHERE id = v_job.id;
  END IF;

  INSERT INTO public.audit_events (
    actor_user_id, actor_role, action, entity_type, entity_id,
    previous_value, revised_value, reason
  ) VALUES (
    v_actor, v_role, 'machine.emergency_release', 'production_jobs', v_job.id::text,
    jsonb_build_object('machine_id', p_machine_id, 'status', v_job.status, 'job_code', v_job.job_code),
    jsonb_build_object('action', p_action, 'actual_qty', p_actual_qty, 'new_status', CASE WHEN p_action = 'close' AND COALESCE(p_actual_qty, 0) > 0 THEN 'submitted' ELSE 'closed' END),
    trim(p_reason)
  );

  PERFORM app_private.fn_push_notification(
    'emg-rel-' || v_job.id::text || '-' || extract(epoch from now())::text,
    'machine_emergency_release', NULL, v_job.started_by_employee_id, v_job.business_unit_id,
    'Machine Released by Management',
    'Job ' || v_job.job_code || ' was released: ' || trim(p_reason),
    'warning', 'production_job', v_job.id::text, '/employee/dashboard', false
  );

  RETURN jsonb_build_object('job_id', v_job.id, 'job_code', v_job.job_code, 'released', true, 'action', p_action);
END;
$$;

-- 11. Strengthen `fn_start_production_job` for unassigned BU, maintenance,
--     `part_operation_machines`, and friendly concurrency violation messages!
CREATE OR REPLACE FUNCTION public.fn_start_production_job(
  p_idempotency_key UUID,
  p_business_unit_id UUID,
  p_machine_id UUID,
  p_part_id UUID,
  p_operation_id UUID,
  p_job_type TEXT,
  p_batch_mode TEXT,
  p_client_batch_id UUID,
  p_group_id UUID DEFAULT NULL,
  p_setup_id UUID DEFAULT NULL,
  p_new_setup_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_emp_id UUID := app_private.current_employee_id();
  v_dev_id UUID := app_private.current_device_id();
  v_existing_job public.production_jobs%ROWTYPE;
  v_bu public.business_units%ROWTYPE;
  v_machine public.machines%ROWTYPE;
  v_part public.parts%ROWTYPE;
  v_po public.part_operations%ROWTYPE;
  v_rate_rev public.piece_rate_revisions%ROWTYPE;
  v_group_rev public.group_revisions%ROWTYPE;
  v_tpl_rev_id UUID;
  v_shift_code TEXT;
  v_shift_date DATE;
  v_shift_id UUID;
  v_setup_id UUID;
  v_batch public.production_batches%ROWTYPE;
  v_batch_number TEXT;
  v_job_id UUID;
  v_job_code TEXT;
  v_conflict public.production_jobs%ROWTYPE;
  v_hold_exists BOOLEAN;
BEGIN
  IF v_emp_id IS NULL THEN
    RAISE EXCEPTION 'Authenticated employee session on an authorized tablet is required';
  END IF;

  SELECT * INTO v_existing_job FROM public.production_jobs WHERE idempotency_key = p_idempotency_key;
  IF FOUND THEN
    RETURN jsonb_build_object(
      'job_id', v_existing_job.id,
      'job_code', v_existing_job.job_code,
      'batch_id', v_existing_job.batch_id,
      'idempotent_replay', true
    );
  END IF;

  -- Check if employee has ANY active BU assignment
  IF NOT EXISTS (
    SELECT 1 FROM public.employee_business_units ebu
    WHERE ebu.employee_id = v_emp_id AND ebu.is_active = true
      AND ebu.effective_from <= (now() AT TIME ZONE 'Asia/Kolkata')::date
      AND (ebu.effective_until IS NULL OR ebu.effective_until >= (now() AT TIME ZONE 'Asia/Kolkata')::date)
  ) THEN
    RAISE EXCEPTION 'Your business unit has not been assigned. Please contact your supervisor.';
  END IF;

  SELECT * INTO v_bu FROM public.business_units WHERE id = p_business_unit_id;
  IF NOT FOUND OR NOT v_bu.is_active THEN
    RAISE EXCEPTION 'Business unit is inactive or does not exist; new production is blocked';
  END IF;
  IF NOT app_private.can_access_bu(p_business_unit_id) THEN
    RAISE EXCEPTION 'Your business unit has not been assigned. Please contact your supervisor.';
  END IF;

  SELECT s.shift_code, s.shift_date INTO v_shift_code, v_shift_date
  FROM app_private.fn_resolve_ist_shift(now()) s;
  SELECT id INTO v_shift_id FROM public.shifts WHERE code = v_shift_code;
  PERFORM app_private.fn_ensure_open_earning_period(v_shift_date);

  -- Row-level lock on physical machine!
  SELECT * INTO v_machine FROM public.machines WHERE id = p_machine_id FOR UPDATE;
  IF NOT FOUND OR NOT v_machine.is_active OR v_machine.business_unit_id <> p_business_unit_id THEN
    RAISE EXCEPTION 'Machine is inactive or does not belong to the selected business unit';
  END IF;
  IF v_machine.is_under_maintenance THEN
    RAISE EXCEPTION 'This machine is currently under maintenance. Please select another available machine.';
  END IF;

  SELECT * INTO v_conflict
  FROM public.production_jobs
  WHERE machine_id = p_machine_id AND status IN ('active', 'on_hold')
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'This machine has just been assigned to another operator. Please select another available machine.';
  END IF;

  SELECT * INTO v_part FROM public.parts WHERE id = p_part_id AND is_active = true;
  IF NOT FOUND THEN RAISE EXCEPTION 'Part is inactive or does not exist'; END IF;

  SELECT * INTO v_po FROM public.part_operations
  WHERE part_id = p_part_id AND business_unit_id = p_business_unit_id
    AND operation_id = p_operation_id AND is_active = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Selected operation is not mapped to this part and business unit';
  END IF;

  -- Accept either explicit part_operation_machines mapping OR machine_operations mapping
  IF NOT EXISTS (
    SELECT 1 FROM public.part_operation_machines pom
    WHERE pom.part_operation_id = v_po.id AND pom.machine_id = p_machine_id AND pom.is_active = true
  ) AND NOT EXISTS (
    SELECT 1 FROM public.machine_operations mo
    WHERE mo.machine_id = p_machine_id AND mo.operation_id = p_operation_id AND mo.is_active = true
  ) THEN
    RAISE EXCEPTION 'Selected machine is not eligible for this part and operation';
  END IF;

  SELECT prr.* INTO v_rate_rev
  FROM public.piece_rate_revisions prr
  WHERE prr.part_operation_id = v_po.id
    AND prr.effective_from <= v_shift_date
    AND (prr.effective_until IS NULL OR prr.effective_until >= v_shift_date)
  ORDER BY prr.revision_no DESC
  LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No active piece rate configured for this part and operation';
  END IF;

  IF p_job_type = 'group' THEN
    IF p_group_id IS NULL THEN RAISE EXCEPTION 'Group ID is required for group production'; END IF;
    SELECT gr.* INTO v_group_rev
    FROM public.group_revisions gr
    JOIN public.production_groups pg ON pg.id = gr.group_id
    WHERE gr.group_id = p_group_id AND pg.is_active = true
      AND pg.business_unit_id = p_business_unit_id AND gr.is_active = true
      AND gr.effective_from <= v_shift_date
      AND (gr.effective_until IS NULL OR gr.effective_until >= v_shift_date)
    ORDER BY gr.revision_no DESC LIMIT 1;
    IF NOT FOUND THEN RAISE EXCEPTION 'No active group revision found'; END IF;
  ELSIF p_job_type <> 'individual' THEN
    RAISE EXCEPTION 'Invalid job_type: %', p_job_type;
  END IF;

  SELECT itr.id INTO v_tpl_rev_id
  FROM public.inspection_templates it
  JOIN public.inspection_template_revisions itr ON itr.template_id = it.id
  WHERE it.part_operation_id = v_po.id AND it.is_active = true AND itr.is_active = true
  ORDER BY itr.revision_no DESC LIMIT 1;

  IF p_batch_mode = 'new_batch' THEN
    IF p_client_batch_id IS NULL THEN
      RAISE EXCEPTION 'Batch ID is required for new batch';
    END IF;
    IF p_setup_id IS NOT NULL THEN
      SELECT id INTO v_setup_id FROM public.machine_setups
      WHERE id = p_setup_id AND machine_id = p_machine_id
        AND part_id = p_part_id AND operation_id = p_operation_id
        AND setup_status <> 'closed';
    END IF;
    IF v_setup_id IS NULL THEN
      INSERT INTO public.machine_setups (
        machine_id, part_id, operation_id, setup_code, setup_status, started_by_employee_id
      ) VALUES (
        p_machine_id, p_part_id, p_operation_id,
        'STP-' || to_char(now() AT TIME ZONE 'Asia/Kolkata', 'YYYYMMDD-HH24MISS') || '-' || substr(md5(random()::text), 1, 4),
        'active', v_emp_id
      ) RETURNING id INTO v_setup_id;
    END IF;

    v_batch_number := 'B-' || to_char(v_shift_date, 'YYYYMMDD') || '-' || upper(substr(replace(p_client_batch_id::text, '-', ''), 1, 6));
    INSERT INTO public.production_batches (
      id, display_batch_number, business_unit_id, machine_id, part_id, operation_id,
      setup_id, drawing_revision, template_revision_id, created_by_employee_id,
      status, inspection_status
    ) VALUES (
      p_client_batch_id, v_batch_number, p_business_unit_id, p_machine_id, p_part_id, p_operation_id,
      v_setup_id, v_part.current_revision, v_tpl_rev_id, v_emp_id,
      'open', 'not_submitted'
    ) RETURNING * INTO v_batch;
  ELSIF p_batch_mode = 'continue_batch' THEN
    SELECT * INTO v_batch FROM public.production_batches WHERE id = p_client_batch_id FOR UPDATE;
    IF NOT FOUND OR v_batch.status <> 'open'
       OR v_batch.business_unit_id <> p_business_unit_id
       OR v_batch.machine_id <> p_machine_id
       OR v_batch.part_id <> p_part_id
       OR v_batch.operation_id <> p_operation_id THEN
      RAISE EXCEPTION 'Selected batch is not eligible to continue';
    END IF;
    SELECT EXISTS (
      SELECT 1 FROM public.quality_holds qh WHERE qh.batch_id = v_batch.id AND qh.status = 'active'
    ) INTO v_hold_exists;
    IF v_hold_exists OR v_batch.inspection_status IN ('quality_hold', 'rejected') THEN
      RAISE EXCEPTION 'Cannot continue a batch under Quality Hold';
    END IF;
  ELSE
    RAISE EXCEPTION 'Invalid batch mode: %', p_batch_mode;
  END IF;

  v_job_code := 'JOB-' || to_char(v_shift_date, 'YYYYMMDD') || '-' || upper(substr(md5(p_idempotency_key::text), 1, 6));
  BEGIN
    INSERT INTO public.production_jobs (
      job_code, business_unit_id, batch_id, machine_id, part_id, operation_id,
      setup_id, shift_id, shift_date, job_type, group_revision_id,
      rate_revision_id, rate_per_piece_snapshot, started_by_employee_id,
      started_device_id, status, idempotency_key
    ) VALUES (
      v_job_code, p_business_unit_id, v_batch.id, p_machine_id, p_part_id, p_operation_id,
      v_batch.setup_id, v_shift_id, v_shift_date, p_job_type,
      CASE WHEN p_job_type = 'group' THEN v_group_rev.id ELSE NULL END,
      v_rate_rev.id, v_rate_rev.rate_per_piece, v_emp_id,
      v_dev_id, 'active', p_idempotency_key
    ) RETURNING id INTO v_job_id;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'This machine has just been assigned to another operator. Please select another available machine.';
  END;

  RETURN jsonb_build_object(
    'job_id', v_job_id,
    'job_code', v_job_code,
    'batch_id', v_batch.id,
    'display_batch_number', v_batch.display_batch_number,
    'inspection_status', v_batch.inspection_status,
    'idempotent_replay', false
  );
END;
$$;

-- 12. Shift Management RPCs (Add, Edit, Toggle Active, List)
CREATE OR REPLACE FUNCTION public.fn_get_shifts()
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private
AS $$
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id', s.id,
    'code', s.code,
    'name', s.name,
    'start_time_ist', s.start_time_ist::text,
    'end_time_ist', s.end_time_ist::text,
    'crosses_midnight', s.crosses_midnight,
    'break_minutes', s.break_minutes,
    'shift_kind', s.shift_kind,
    'business_unit_id', s.business_unit_id,
    'effective_from', s.effective_from,
    'is_active', s.is_active
  ) ORDER BY s.is_active DESC, s.start_time_ist, s.code), '[]'::jsonb)
  FROM public.shifts s;
$$;

CREATE OR REPLACE FUNCTION public.fn_upsert_shift(
  p_id UUID DEFAULT NULL,
  p_code TEXT DEFAULT NULL,
  p_name TEXT DEFAULT NULL,
  p_start_time_ist TIME DEFAULT NULL,
  p_end_time_ist TIME DEFAULT NULL,
  p_break_minutes INT DEFAULT 0,
  p_shift_kind TEXT DEFAULT 'day',
  p_business_unit_id UUID DEFAULT NULL,
  p_effective_from DATE DEFAULT NULL,
  p_is_active BOOLEAN DEFAULT true
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_actor UUID := app_private.current_management_user_id();
  v_crosses BOOLEAN;
  v_code TEXT := upper(trim(COALESCE(p_code, '')));
  v_name TEXT := trim(COALESCE(p_name, ''));
  v_out_id UUID;
BEGIN
  IF v_actor IS NULL OR NOT app_private.is_plant_head() THEN
    RAISE EXCEPTION 'Only Plant Head can modify shift configurations';
  END IF;
  IF v_code = '' OR v_name = '' OR p_start_time_ist IS NULL OR p_end_time_ist IS NULL THEN
    RAISE EXCEPTION 'Shift code, name, start time, and end time are required';
  END IF;
  IF p_start_time_ist = p_end_time_ist THEN
    RAISE EXCEPTION 'Start time and end time cannot be identical';
  END IF;
  IF p_shift_kind NOT IN ('day', 'night') THEN
    RAISE EXCEPTION 'Shift classification must be day or night';
  END IF;
  v_crosses := (p_end_time_ist < p_start_time_ist);

  IF p_id IS NULL THEN
    INSERT INTO public.shifts (
      code, name, start_time_ist, end_time_ist, crosses_midnight,
      break_minutes, shift_kind, business_unit_id, effective_from, is_active, updated_at
    ) VALUES (
      v_code, v_name, p_start_time_ist, p_end_time_ist, v_crosses,
      COALESCE(p_break_minutes, 0), p_shift_kind, p_business_unit_id,
      COALESCE(p_effective_from, (now() AT TIME ZONE 'Asia/Kolkata')::date),
      COALESCE(p_is_active, true), now()
    ) RETURNING id INTO v_out_id;
  ELSE
    UPDATE public.shifts
    SET code = v_code,
        name = v_name,
        start_time_ist = p_start_time_ist,
        end_time_ist = p_end_time_ist,
        crosses_midnight = v_crosses,
        break_minutes = COALESCE(p_break_minutes, 0),
        shift_kind = p_shift_kind,
        business_unit_id = p_business_unit_id,
        effective_from = COALESCE(p_effective_from, effective_from),
        is_active = COALESCE(p_is_active, is_active),
        updated_at = now()
    WHERE id = p_id
    RETURNING id INTO v_out_id;
  END IF;

  INSERT INTO public.audit_events (
    actor_user_id, actor_role, action, entity_type, entity_id, revised_value
  ) VALUES (
    v_actor, 'plant_head',
    CASE WHEN p_id IS NULL THEN 'shift.created' ELSE 'shift.updated' END,
    'shifts', v_out_id::text,
    jsonb_build_object('code', v_code, 'name', v_name, 'start_time_ist', p_start_time_ist::text, 'end_time_ist', p_end_time_ist::text, 'break_minutes', p_break_minutes, 'is_active', p_is_active)
  );

  RETURN jsonb_build_object('id', v_out_id, 'code', v_code, 'crosses_midnight', v_crosses);
END;
$$;

-- 13. Enhanced Master Readiness Summary RPC
CREATE OR REPLACE FUNCTION public.fn_get_master_readiness_summary()
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private
AS $$
  SELECT jsonb_build_object(
    'total_active_parts', (SELECT count(*) FROM public.parts WHERE is_active = true),
    'parts_missing_operations', (SELECT count(*) FROM public.parts p WHERE p.is_active = true AND NOT EXISTS (SELECT 1 FROM public.part_operations po WHERE po.part_id = p.id AND po.is_active = true)),
    'part_ops_without_rate', (SELECT count(*) FROM public.part_operations po WHERE po.is_active = true AND NOT EXISTS (SELECT 1 FROM public.piece_rate_revisions prr WHERE prr.part_operation_id = po.id)),
    'part_ops_without_machines', (SELECT count(*) FROM public.part_operations po WHERE po.is_active = true AND NOT EXISTS (SELECT 1 FROM public.part_operation_machines pom WHERE pom.part_operation_id = po.id AND pom.is_active = true) AND NOT EXISTS (SELECT 1 FROM public.machine_operations mo WHERE mo.operation_id = po.operation_id AND mo.is_active = true)),
    'part_ops_without_fpi', (SELECT count(*) FROM public.part_operations po WHERE po.is_active = true AND NOT EXISTS (SELECT 1 FROM public.inspection_templates it WHERE it.part_operation_id = po.id AND it.is_active = true)),
    'ready_parts', (SELECT count(*) FROM public.parts p WHERE p.is_active = true AND EXISTS (SELECT 1 FROM public.part_operations po JOIN public.piece_rate_revisions prr ON prr.part_operation_id = po.id WHERE po.part_id = p.id AND po.is_active = true)),
    'employees_without_bu', (SELECT count(*) FROM public.employees e WHERE e.is_active = true AND NOT EXISTS (SELECT 1 FROM public.employee_business_units ebu WHERE ebu.employee_id = e.id AND ebu.is_active = true)),
    'employees_pending_pin', (SELECT count(*) FROM public.employees e WHERE e.is_active = true AND NOT EXISTS (SELECT 1 FROM app_private.employee_authentication ea WHERE ea.employee_id = e.id)),
    'machines_under_maintenance', (SELECT count(*) FROM public.machines WHERE is_under_maintenance = true)
  );
$$;

-- 14. Backup & Data Export Slice RPC (Plant Head ONLY; zero secrets/PINs!)
CREATE OR REPLACE FUNCTION public.fn_export_backup_slice(p_slice TEXT)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, app_private
AS $$
BEGIN
  IF NOT app_private.is_plant_head() THEN
    RAISE EXCEPTION 'Only Plant Head can export complete data slices';
  END IF;

  RETURN CASE p_slice
    WHEN 'employees' THEN (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'employee_code', e.employee_code, 'full_name', e.full_name,
        'employment_type', e.employment_type, 'is_active', e.is_active,
        'default_bu_id', e.default_bu_id, 'created_at', e.created_at
      ) ORDER BY e.employee_code), '[]'::jsonb) FROM public.employees e
    )
    WHEN 'production' THEN (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'job_code', j.job_code, 'shift_date', j.shift_date, 'status', j.status,
        'job_type', j.job_type, 'rate_per_piece', j.rate_per_piece_snapshot,
        'started_at', j.started_at, 'ended_at', j.ended_at
      ) ORDER BY j.started_at DESC), '[]'::jsonb) FROM public.production_jobs j
    )
    WHEN 'earnings' THEN (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'shift_date', t.shift_date, 'state', t.state, 'original_qty', t.original_qty,
        'rework_qty', t.rework_qty, 'rate_per_piece', t.rate_per_piece,
        'amount', t.amount, 'posted_at', t.posted_at
      ) ORDER BY t.shift_date DESC), '[]'::jsonb) FROM public.earnings_transactions t
    )
    WHEN 'fpi_history' THEN (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'report_code', ir.report_code, 'status', ir.status, 'submitted_at', ir.submitted_at,
        'remarks', ir.remarks
      ) ORDER BY ir.submitted_at DESC), '[]'::jsonb) FROM public.inspection_reports ir
    )
    WHEN 'rejections' THEN (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'reason_text', r.reason_text, 'is_active', r.is_active, 'business_unit_id', r.business_unit_id
      ) ORDER BY r.reason_text), '[]'::jsonb) FROM public.rejection_reasons r
    )
    WHEN 'audit_logs' THEN (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'created_at', a.created_at, 'actor_role', a.actor_role, 'action', a.action,
        'entity_type', a.entity_type, 'entity_id', a.entity_id, 'reason', a.reason
      ) ORDER BY a.created_at DESC), '[]'::jsonb) FROM public.audit_events a
    )
    ELSE '[]'::jsonb
  END;
END;
$$;

-- 15. Atomic 7-Sheet Master Import RPC (Supports optional employee BU, multi-BU,
--     comma-separated multi-machine mapping CNC-01,CNC-02,CNC-03, and idempotent upserts!)
CREATE OR REPLACE FUNCTION public.fn_import_seven_sheet_master(p_payload JSONB)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_actor UUID := app_private.current_management_user_id();
  v_row JSONB;
  v_bu_id UUID;
  v_bu_ids UUID[];
  v_bu_part TEXT;
  v_cont_id UUID;
  v_cust_id UUID;
  v_part_id UUID;
  v_op_id UUID;
  v_po_id UUID;
  v_mach_id UUID;
  v_mach_code TEXT;
  v_emp_id UUID;
  v_tpl_id UUID;
  v_rev_id UUID;
  v_new_cnt INT := 0;
  v_upd_cnt INT := 0;
  v_today DATE := (now() AT TIME ZONE 'Asia/Kolkata')::date;
BEGIN
  IF v_actor IS NULL OR NOT app_private.is_plant_head() THEN
    RAISE EXCEPTION 'Only Plant Head can import master data';
  END IF;

  -- 1. Employees (Business Unit OPTIONAL; supports comma-separated multi-BU!)
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'employees', '[]'::jsonb)) LOOP
    v_bu_ids := ARRAY[]::UUID[];
    IF COALESCE(trim(v_row->>'business_unit'), '') <> '' THEN
      FOR v_bu_part IN SELECT trim(x) FROM unnest(string_to_array(v_row->>'business_unit', ',')) x WHERE trim(x) <> '' LOOP
        SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(v_bu_part) LIMIT 1;
        IF v_bu_id IS NOT NULL THEN
          v_bu_ids := array_append(v_bu_ids, v_bu_id);
        END IF;
      END LOOP;
    END IF;

    v_cont_id := NULL;
    IF lower(COALESCE(v_row->>'category', 'direct')) = 'contract' AND COALESCE(trim(v_row->>'contractor_name'), '') <> '' THEN
      INSERT INTO public.contractors (code, name, is_active)
      VALUES (upper(regexp_replace(trim(v_row->>'contractor_name'), '[^A-Za-z0-9]+', '_', 'g')), trim(v_row->>'contractor_name'), true)
      ON CONFLICT (code) DO UPDATE SET name = EXCLUDED.name
      RETURNING id INTO v_cont_id;
    END IF;

    SELECT id INTO v_emp_id FROM public.employees WHERE employee_code = trim(v_row->>'employee_code');
    IF v_emp_id IS NULL THEN
      INSERT INTO public.employees (
        employee_code, full_name, employment_type, contractor_id, default_bu_id, is_active, created_by
      ) VALUES (
        trim(v_row->>'employee_code'), trim(v_row->>'employee_name'),
        CASE WHEN lower(COALESCE(v_row->>'category','direct')) = 'contract' THEN 'contract' ELSE 'direct' END,
        v_cont_id, CASE WHEN array_length(v_bu_ids,1) > 0 THEN v_bu_ids[1] ELSE NULL END,
        lower(COALESCE(v_row->>'status','active')) <> 'inactive', v_actor
      ) RETURNING id INTO v_emp_id;
      v_new_cnt := v_new_cnt + 1;
    ELSE
      UPDATE public.employees
      SET full_name = trim(v_row->>'employee_name'),
          employment_type = CASE WHEN lower(COALESCE(v_row->>'category','direct')) = 'contract' THEN 'contract' ELSE 'direct' END,
          contractor_id = v_cont_id,
          default_bu_id = CASE WHEN array_length(v_bu_ids,1) > 0 THEN v_bu_ids[1] ELSE default_bu_id END,
          is_active = lower(COALESCE(v_row->>'status','active')) <> 'inactive',
          updated_at = now()
      WHERE id = v_emp_id;
      v_upd_cnt := v_upd_cnt + 1;
    END IF;

    IF array_length(v_bu_ids, 1) > 0 THEN
      FOREACH v_bu_id IN ARRAY v_bu_ids LOOP
        INSERT INTO public.employee_business_units (employee_id, business_unit_id, effective_from, is_active)
        VALUES (v_emp_id, v_bu_id, v_today, true)
        ON CONFLICT (employee_id, business_unit_id, effective_from) DO UPDATE SET is_active = true, effective_until = NULL;
      END LOOP;
    END IF;
  END LOOP;

  -- 2. Machines
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'machines', '[]'::jsonb)) LOOP
    SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(trim(v_row->>'business_unit')) LIMIT 1;
    IF v_bu_id IS NULL THEN CONTINUE; END IF;
    IF EXISTS (SELECT 1 FROM public.machines WHERE machine_number = trim(v_row->>'machine_code')) THEN
      UPDATE public.machines
      SET machine_name = trim(v_row->>'machine_name'),
          business_unit_id = v_bu_id,
          is_active = lower(COALESCE(v_row->>'status','active')) <> 'inactive',
          updated_at = now()
      WHERE machine_number = trim(v_row->>'machine_code');
      v_upd_cnt := v_upd_cnt + 1;
    ELSE
      INSERT INTO public.machines (machine_number, machine_name, business_unit_id, is_active)
      VALUES (trim(v_row->>'machine_code'), trim(v_row->>'machine_name'), v_bu_id, lower(COALESCE(v_row->>'status','active')) <> 'inactive');
      v_new_cnt := v_new_cnt + 1;
    END IF;
  END LOOP;

  -- 3. Parts (+ auto-resolve Customers)
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'parts', '[]'::jsonb)) LOOP
    SELECT id INTO v_cust_id FROM public.customers WHERE lower(name) = lower(trim(v_row->>'customer_name')) LIMIT 1;
    IF v_cust_id IS NULL THEN
      INSERT INTO public.customers (code, name)
      VALUES (upper(left(regexp_replace(trim(v_row->>'customer_name'), '[^A-Za-z0-9]+', '_', 'g'), 24)), trim(v_row->>'customer_name'))
      ON CONFLICT (code) DO UPDATE SET name = EXCLUDED.name
      RETURNING id INTO v_cust_id;
    END IF;
    IF EXISTS (SELECT 1 FROM public.parts WHERE part_number = trim(v_row->>'part_number')) THEN
      UPDATE public.parts
      SET part_name = trim(v_row->>'part_name'),
          customer_id = v_cust_id,
          drawing_number = COALESCE(NULLIF(trim(v_row->>'drawing_number'), ''), drawing_number),
          current_revision = COALESCE(NULLIF(trim(v_row->>'drawing_revision'), ''), current_revision),
          is_active = lower(COALESCE(v_row->>'status','active')) <> 'inactive',
          updated_at = now()
      WHERE part_number = trim(v_row->>'part_number');
      v_upd_cnt := v_upd_cnt + 1;
    ELSE
      INSERT INTO public.parts (part_number, part_name, customer_id, drawing_number, current_revision, is_active)
      VALUES (
        trim(v_row->>'part_number'), trim(v_row->>'part_name'), v_cust_id,
        NULLIF(trim(v_row->>'drawing_number'), ''),
        COALESCE(NULLIF(trim(v_row->>'drawing_revision'), ''), 'R01'),
        lower(COALESCE(v_row->>'status','active')) <> 'inactive'
      );
      v_new_cnt := v_new_cnt + 1;
    END IF;
  END LOOP;

  -- 4. Operations_Rates (with comma-separated multi-machine mapping!)
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'operations_rates', '[]'::jsonb)) LOOP
    SELECT id INTO v_part_id FROM public.parts WHERE part_number = trim(v_row->>'part_number') LIMIT 1;
    SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(trim(v_row->>'business_unit')) LIMIT 1;
    IF v_part_id IS NULL OR v_bu_id IS NULL THEN CONTINUE; END IF;

    SELECT id INTO v_op_id FROM public.operations
    WHERE business_unit_id = v_bu_id AND lower(operation_name) = lower(trim(v_row->>'operation_name')) LIMIT 1;
    IF v_op_id IS NULL THEN
      INSERT INTO public.operations (operation_code, operation_name, business_unit_id, is_active)
      VALUES (
        upper(left(regexp_replace(trim(v_row->>'operation_name'), '[^A-Za-z0-9]+', '_', 'g'), 24)),
        trim(v_row->>'operation_name'), v_bu_id, true
      ) RETURNING id INTO v_op_id;
    END IF;

    INSERT INTO public.part_operations (part_id, business_unit_id, operation_id, sequence_no, is_active)
    VALUES (v_part_id, v_bu_id, v_op_id, COALESCE(NULLIF(trim(v_row->>'sequence_no'), '')::int, 10), lower(COALESCE(v_row->>'status','active')) <> 'inactive')
    ON CONFLICT (part_id, business_unit_id, operation_id) DO UPDATE
    SET sequence_no = EXCLUDED.sequence_no, is_active = EXCLUDED.is_active
    RETURNING id INTO v_po_id;

    -- Rate revision (avoid duplicate identical revision!)
    IF NOT EXISTS (
      SELECT 1 FROM public.piece_rate_revisions
      WHERE part_operation_id = v_po_id
        AND rate_per_piece = (v_row->>'rate_per_piece')::numeric(12,4)
        AND effective_from = COALESCE(NULLIF(trim(v_row->>'effective_from'), '')::date, v_today)
    ) THEN
      INSERT INTO public.piece_rate_revisions (part_operation_id, revision_no, rate_per_piece, effective_from, created_by)
      VALUES (
        v_po_id,
        COALESCE((SELECT MAX(revision_no) + 1 FROM public.piece_rate_revisions WHERE part_operation_id = v_po_id), 1),
        (v_row->>'rate_per_piece')::numeric(12,4),
        COALESCE(NULLIF(trim(v_row->>'effective_from'), '')::date, v_today),
        v_actor
      );
      v_new_cnt := v_new_cnt + 1;
    END IF;

    -- Multi-machine mapping: comma-separated machine codes (CNC-01,CNC-02,CNC-03)
    IF COALESCE(trim(v_row->>'machine_name'), '') <> '' THEN
      FOR v_mach_code IN SELECT trim(x) FROM unnest(string_to_array(v_row->>'machine_name', ',')) x WHERE trim(x) <> '' LOOP
        SELECT id INTO v_mach_id FROM public.machines WHERE lower(machine_number) = lower(v_mach_code) LIMIT 1;
        IF v_mach_id IS NOT NULL THEN
          INSERT INTO public.part_operation_machines (part_operation_id, machine_id, is_active)
          VALUES (v_po_id, v_mach_id, true)
          ON CONFLICT (part_operation_id, machine_id) DO UPDATE SET is_active = true;

          INSERT INTO public.machine_operations (machine_id, operation_id, is_active)
          VALUES (v_mach_id, v_op_id, true)
          ON CONFLICT (machine_id, operation_id) DO UPDATE SET is_active = true;
        END IF;
      END LOOP;
    END IF;
  END LOOP;

  -- 5. FPI Parameters
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'fpi_rows', '[]'::jsonb)) LOOP
    SELECT po.id INTO v_po_id
    FROM public.part_operations po
    JOIN public.parts p ON p.id = po.part_id
    JOIN public.operations o ON o.id = po.operation_id
    WHERE p.part_number = trim(v_row->>'part_number')
      AND lower(o.operation_name) = lower(trim(v_row->>'operation_name'))
    LIMIT 1;
    IF v_po_id IS NULL THEN CONTINUE; END IF;

    SELECT id INTO v_tpl_id FROM public.inspection_templates WHERE part_operation_id = v_po_id LIMIT 1;
    IF v_tpl_id IS NULL THEN
      INSERT INTO public.inspection_templates (part_operation_id, template_code, is_active)
      VALUES (v_po_id, 'TPL-' || upper(substr(md5(v_po_id::text), 1, 8)), true)
      RETURNING id INTO v_tpl_id;
    END IF;

    SELECT id INTO v_rev_id FROM public.inspection_template_revisions
    WHERE template_id = v_tpl_id AND drawing_revision = COALESCE(NULLIF(trim(v_row->>'drawing_revision'), ''), 'R01')
    ORDER BY revision_no DESC LIMIT 1;
    IF v_rev_id IS NULL THEN
      INSERT INTO public.inspection_template_revisions (template_id, revision_no, drawing_revision, is_active, created_by)
      VALUES (
        v_tpl_id,
        COALESCE((SELECT MAX(revision_no) + 1 FROM public.inspection_template_revisions WHERE template_id = v_tpl_id), 1),
        COALESCE(NULLIF(trim(v_row->>'drawing_revision'), ''), 'R01'),
        true, v_actor
      ) RETURNING id INTO v_rev_id;
    END IF;

    INSERT INTO public.inspection_parameters (
      template_revision_id, param_no, param_name, observation_type,
      nominal_value, lower_tolerance, upper_tolerance, unit, is_mandatory, balloon_no
    ) VALUES (
      v_rev_id,
      COALESCE(NULLIF(trim(v_row->>'sr_no'), ''), '1'),
      trim(v_row->>'dimension_name'),
      CASE WHEN lower(COALESCE(v_row->>'inspection_type','numerical')) LIKE '%num%' THEN 'numeric' ELSE 'ok_ng' END,
      NULLIF(trim(v_row->>'nominal_value'), '')::numeric,
      CASE WHEN NULLIF(trim(v_row->>'min_limit'), '') IS NOT NULL AND NULLIF(trim(v_row->>'nominal_value'), '') IS NOT NULL
        THEN (v_row->>'min_limit')::numeric - (v_row->>'nominal_value')::numeric ELSE NULL END,
      CASE WHEN NULLIF(trim(v_row->>'max_limit'), '') IS NOT NULL AND NULLIF(trim(v_row->>'nominal_value'), '') IS NOT NULL
        THEN (v_row->>'max_limit')::numeric - (v_row->>'nominal_value')::numeric ELSE NULL END,
      NULLIF(trim(v_row->>'unit'), ''),
      COALESCE((v_row->>'is_mandatory')::boolean, true),
      NULLIF(trim(v_row->>'balloon_no'), '')
    )
    ON CONFLICT DO NOTHING;
    v_new_cnt := v_new_cnt + 1;
  END LOOP;

  -- 6. Rejection Reasons
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'rejection_reasons', '[]'::jsonb)) LOOP
    v_bu_id := NULL;
    IF COALESCE(trim(v_row->>'business_unit'), '') <> '' THEN
      SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(trim(v_row->>'business_unit')) LIMIT 1;
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM public.rejection_reasons
      WHERE lower(reason_text) = lower(trim(v_row->>'reason_text'))
        AND COALESCE(business_unit_id::text, '') = COALESCE(v_bu_id::text, '')
    ) THEN
      INSERT INTO public.rejection_reasons (reason_text, business_unit_id, is_active)
      VALUES (trim(v_row->>'reason_text'), v_bu_id, lower(COALESCE(v_row->>'status','active')) <> 'inactive');
      v_new_cnt := v_new_cnt + 1;
    END IF;
  END LOOP;

  INSERT INTO public.audit_events (
    actor_user_id, actor_role, action, entity_type, entity_id, revised_value
  ) VALUES (
    v_actor, 'plant_head', 'excel.seven_sheet_imported', 'excel_import_batches',
    COALESCE(p_payload->>'filename', 'workbook.xlsx'),
    jsonb_build_object('new_count', v_new_cnt, 'updated_count', v_upd_cnt)
  );

  RETURN jsonb_build_object('status', 'ok', 'new_count', v_new_cnt, 'updated_count', v_upd_cnt);
END;
$$;

-- Restrict execution permissions
REVOKE ALL ON FUNCTION public.fn_assign_employee_business_units(UUID, UUID[], UUID, DATE, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_assign_employee_business_units(UUID, UUID[], UUID, DATE, TEXT) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_get_employee_bu_assignments(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_get_employee_bu_assignments(UUID) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_set_employee_photo(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_set_employee_photo(UUID, TEXT, TEXT) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_set_machine_maintenance(UUID, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_set_machine_maintenance(UUID, BOOLEAN, TEXT) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_get_machine_availability(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_get_machine_availability(UUID) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_emergency_release_machine(UUID, TEXT, TEXT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_emergency_release_machine(UUID, TEXT, TEXT, INT) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_get_shifts() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_get_shifts() TO authenticated;
REVOKE ALL ON FUNCTION public.fn_upsert_shift(UUID, TEXT, TEXT, TIME, TIME, INT, TEXT, UUID, DATE, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_upsert_shift(UUID, TEXT, TEXT, TIME, TIME, INT, TEXT, UUID, DATE, BOOLEAN) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_get_master_readiness_summary() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_get_master_readiness_summary() TO authenticated;
REVOKE ALL ON FUNCTION public.fn_export_backup_slice(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_export_backup_slice(TEXT) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_import_seven_sheet_master(JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_import_seven_sheet_master(JSONB) TO authenticated;
