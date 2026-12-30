-- ============================================================================
-- Migration 025: Remove Business Unit Login/Start Restriction for Employees
-- ============================================================================
-- Per owner instruction: any active existing employee may log in on an
-- authorized tablet and start production on any active Business Unit without
-- requiring a pre-assigned employee_business_units row.
-- Management role-based BU isolation remains strictly enforced.
-- ============================================================================

-- 1. Grant active Business Units to authenticated employee sessions
CREATE OR REPLACE FUNCTION app_private.current_authorized_bu_ids()
RETURNS SETOF uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'app_private'
AS $function$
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
  SELECT bu.id FROM public.business_units bu
  WHERE app_private.is_employee_session() AND bu.is_active = true;
$function$;

-- 2. Remove employee_business_units requirement from fn_start_production_job
CREATE OR REPLACE FUNCTION public.fn_start_production_job(
  p_idempotency_key uuid,
  p_business_unit_id uuid,
  p_machine_id uuid,
  p_part_id uuid,
  p_operation_id uuid,
  p_job_type text,
  p_batch_mode text,
  p_client_batch_id uuid,
  p_group_id uuid DEFAULT NULL::uuid,
  p_setup_id uuid DEFAULT NULL::uuid,
  p_new_setup_reason text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'app_private'
AS $function$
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

  SELECT * INTO v_bu FROM public.business_units WHERE id = p_business_unit_id;
  IF NOT FOUND OR NOT v_bu.is_active THEN
    RAISE EXCEPTION 'Business unit is inactive or does not exist; new production is blocked';
  END IF;

  SELECT s.shift_code, s.shift_date INTO v_shift_code, v_shift_date
  FROM app_private.fn_resolve_ist_shift(now()) s;
  SELECT id INTO v_shift_id FROM public.shifts WHERE code = v_shift_code;
  PERFORM app_private.fn_ensure_open_earning_period(v_shift_date);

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
        setup_code, business_unit_id, machine_id, part_id, operation_id,
        drawing_revision, template_revision_id, change_reason,
        setup_status, created_by_employee_id
      ) VALUES (
        'STP-' || to_char(now() AT TIME ZONE 'Asia/Kolkata', 'YYYYMMDD-HH24MISS') || '-' || substr(md5(random()::text), 1, 4),
        p_business_unit_id, p_machine_id, p_part_id, p_operation_id,
        COALESCE(v_part.current_revision, 'R01'), v_tpl_rev_id, p_new_setup_reason,
        'open', v_emp_id
      ) RETURNING id INTO v_setup_id;
    END IF;

    v_batch_number := 'B-' || to_char(v_shift_date, 'YYYYMMDD') || '-' || upper(substr(replace(p_client_batch_id::text, '-', ''), 1, 6));
    INSERT INTO public.production_batches (
      id, display_batch_number, business_unit_id, machine_id, part_id, operation_id,
      setup_id, drawing_revision, template_revision_id,
      created_by_employee_id, created_device_id, status, inspection_status
    ) VALUES (
      p_client_batch_id, v_batch_number, p_business_unit_id, p_machine_id, p_part_id, p_operation_id,
      v_setup_id, COALESCE(v_part.current_revision, 'R01'), v_tpl_rev_id,
      v_emp_id, v_dev_id, 'open', 'not_submitted'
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
      job_code, business_unit_id, batch_id, setup_id, machine_id, part_id, operation_id,
      part_operation_id, shift_id, shift_date, job_type, group_revision_id,
      piece_rate_revision_id, rate_per_piece_snapshot, started_by_employee_id,
      started_device_id, status, idempotency_key
    ) VALUES (
      v_job_code, p_business_unit_id, v_batch.id, v_batch.setup_id, p_machine_id, p_part_id, p_operation_id,
      v_po.id, v_shift_id, v_shift_date, p_job_type,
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
$function$;
