-- ============================================================================
-- Migration 023: Fix End-to-End Production Workflow RPC Column/Check Bugs
--                and Support Zero-Template FPI Parts During Trial Run
-- ============================================================================
-- Fixes discovered during live trial-run audit:
--   1. fn_start_production_job:
--        - machine_setups: used `started_by_employee_id` (actual: `created_by_employee_id`),
--          omitted NOT NULL `business_unit_id` & `drawing_revision`,
--          and passed `setup_status='active'` (CHECK allows 'open'|'on_hold'|'closed').
--        - production_batches: pass `created_device_id`.
--        - production_jobs: used `rate_revision_id` (actual: `piece_rate_revision_id`)
--          and omitted NOT NULL `part_operation_id`.
--   2. fn_decide_fpi:
--        - quality_holds: passed nonexistent `job_id` and omitted NOT NULL `setup_id`.
--   3. inspection_reports.template_revision_id: allow NULL when no FPI template
--      has been configured yet (e.g., initial trial run).
--   4. fn_submit_production: allow completion when no FPI template is attached to
--      the batch (still requires FPI when a template IS configured).
--   5. fn_resubmit_production: populate `employee_entered_qty`.
-- ============================================================================

-- 1. Allow FPI submissions on parts that do not yet have an FPI template revision
ALTER TABLE public.inspection_reports
  ALTER COLUMN template_revision_id DROP NOT NULL;

-- 2. Fixed fn_start_production_job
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

  -- Row-level lock on physical machine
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

  -- Accept explicit part_operation_machines mapping OR machine_operations mapping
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

-- 3. Fixed fn_decide_fpi (use setup_id, remove nonexistent job_id in quality_holds)
CREATE OR REPLACE FUNCTION public.fn_decide_fpi(
  p_inspection_report_id uuid,
  p_decision text,
  p_remarks text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'app_private'
AS $function$
DECLARE
  v_user_id UUID := app_private.current_management_user_id();
  v_ir public.inspection_reports%ROWTYPE;
  v_emp_id UUID;
  v_machine_no TEXT;
  v_part_no TEXT;
BEGIN
  IF v_user_id IS NULL OR NOT (app_private.is_in_process_inspector() OR app_private.is_quality_supervisor()) THEN
    RAISE EXCEPTION 'Only an authorized In-Process Inspector or Quality Supervisor can approve, reject, or request reinspection for FPI';
  END IF;

  SELECT * INTO v_ir FROM public.inspection_reports WHERE id = p_inspection_report_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Inspection report not found'; END IF;
  IF NOT app_private.can_access_bu(v_ir.business_unit_id) THEN
    RAISE EXCEPTION 'Not authorized for this business unit';
  END IF;

  IF EXISTS (SELECT 1 FROM public.inspection_approvals WHERE inspection_report_id = p_inspection_report_id) THEN
    RAISE EXCEPTION 'Inspection % already has a final quality decision (duplicate approval prevented)', v_ir.report_code;
  END IF;

  IF p_decision = 'approved' THEN
    IF NOT v_ir.is_complete THEN
      RAISE EXCEPTION 'Incomplete inspection cannot be approved';
    END IF;
    IF v_ir.has_mandatory_ng OR EXISTS (
      SELECT 1 FROM public.inspection_observations io
      WHERE io.inspection_report_id = v_ir.id
        AND (io.parameter_snapshot ->> 'is_mandatory')::BOOLEAN = true
        AND io.result = 'ng'
    ) THEN
      RAISE EXCEPTION 'APPROVAL BLOCKED: Mandatory inspection parameter is NG. Request reinspection after corrective action.';
    END IF;
  ELSIF p_decision IN ('rejected', 'reinspection_required') THEN
    IF p_remarks IS NULL OR length(trim(p_remarks)) = 0 THEN
      RAISE EXCEPTION 'Mandatory reason/remarks required when rejecting or requesting reinspection';
    END IF;
  ELSE
    RAISE EXCEPTION 'Invalid FPI decision: %', p_decision;
  END IF;

  INSERT INTO public.inspection_approvals (
    inspection_report_id, decision, quality_supervisor_id, remarks
  ) VALUES (
    p_inspection_report_id, p_decision, v_user_id, p_remarks
  );

  UPDATE public.inspection_reports SET status = p_decision WHERE id = v_ir.id;
  UPDATE public.production_batches SET inspection_status = p_decision WHERE id = v_ir.batch_id;

  SELECT pb.created_by_employee_id, m.machine_number, p.part_number
  INTO v_emp_id, v_machine_no, v_part_no
  FROM public.production_batches pb
  LEFT JOIN public.machines m ON m.id = pb.machine_id
  LEFT JOIN public.parts p ON p.id = pb.part_id
  WHERE pb.id = v_ir.batch_id;

  IF p_decision = 'approved' THEN
    IF NOT EXISTS (SELECT 1 FROM public.quality_holds WHERE batch_id = v_ir.batch_id AND status = 'active') THEN
      UPDATE public.earnings_transactions et
      SET state = 'approved', posted_at = now()
      FROM public.production_jobs pj
      WHERE et.job_id = pj.id
        AND pj.batch_id = v_ir.batch_id
        AND et.state = 'pending_quality_approval';
    END IF;

    IF v_emp_id IS NOT NULL THEN
      PERFORM app_private.fn_push_notification(
        'fpi-app-' || v_ir.id::text, 'fpi_approved', NULL, v_emp_id, v_ir.business_unit_id,
        'FPI Approved',
        'First Piece Inspection approved for ' || COALESCE(v_part_no,'') || ' on ' || COALESCE(v_machine_no,'') || '.',
        'success', 'inspection_report', v_ir.id::text, '/employee/dashboard', false
      );
    END IF;
  ELSE
    UPDATE public.production_jobs
    SET status = 'on_hold'
    WHERE batch_id = v_ir.batch_id
      AND status IN ('active', 'submitted');

    INSERT INTO public.quality_holds (
      business_unit_id, batch_id, setup_id, inspection_report_id, affected_qty, reason, status, placed_by_user_id
    ) VALUES (
      v_ir.business_unit_id, v_ir.batch_id, v_ir.setup_id, v_ir.id, 0,
      COALESCE(p_remarks, 'FPI ' || p_decision), 'active', v_user_id
    );

    UPDATE public.earnings_transactions et
    SET state = 'quality_hold'
    FROM public.production_jobs pj
    WHERE et.job_id = pj.id
      AND pj.batch_id = v_ir.batch_id
      AND et.state IN ('pending_quality_approval', 'pending_production_approval');

    IF v_emp_id IS NOT NULL THEN
      PERFORM app_private.fn_push_notification(
        'fpi-hold-' || v_ir.id::text, 'quality_hold', NULL, v_emp_id, v_ir.business_unit_id,
        'Quality Hold Placed',
        'Batch placed on hold: ' || COALESCE(p_remarks, p_decision),
        'critical', 'inspection_report', v_ir.id::text, '/employee/dashboard', true
      );
    END IF;
  END IF;

  PERFORM app_private.fn_write_audit(
    'fpi.' || p_decision, 'inspection_reports', v_ir.id::TEXT,
    jsonb_build_object('status', v_ir.status),
    jsonb_build_object('status', p_decision),
    p_remarks
  );

  RETURN jsonb_build_object(
    'inspection_report_id', v_ir.id,
    'status', p_decision
  );
END;
$function$;

-- 4. Fixed fn_submit_production (allow trial run submission when part has NO FPI template yet)
CREATE OR REPLACE FUNCTION public.fn_submit_production(
  p_idempotency_key uuid,
  p_job_id uuid,
  p_total_qty integer,
  p_rejected_qty integer DEFAULT 0,
  p_rework_qty integer DEFAULT 0,
  p_remarks text DEFAULT NULL::text,
  p_close_batch boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'app_private'
AS $function$
DECLARE
  v_emp_id UUID := app_private.current_employee_id();
  v_dev_id UUID := app_private.current_device_id();
  v_existing public.production_submissions%ROWTYPE;
  v_job public.production_jobs%ROWTYPE;
  v_batch public.production_batches%ROWTYPE;
  v_sub_id UUID;
  v_part_no TEXT;
BEGIN
  IF v_emp_id IS NULL THEN RAISE EXCEPTION 'Authenticated employee session required'; END IF;

  SELECT * INTO v_existing FROM public.production_submissions WHERE idempotency_key = p_idempotency_key;
  IF FOUND THEN
    RETURN jsonb_build_object('submission_id', v_existing.id, 'idempotent_replay', true);
  END IF;

  SELECT * INTO v_job FROM public.production_jobs WHERE id = p_job_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Job not found'; END IF;
  IF NOT app_private.employee_owns_job(p_job_id) THEN
    RAISE EXCEPTION 'Employee is not authorized to submit quantities for this job';
  END IF;
  IF v_job.status NOT IN ('active', 'on_hold') THEN
    RAISE EXCEPTION 'Job % is not open for production submission (status=%)', v_job.job_code, v_job.status;
  END IF;

  SELECT * INTO v_batch FROM public.production_batches WHERE id = v_job.batch_id;
  -- Require FPI before submission whenever an FPI template IS configured for the batch.
  -- When no FPI template exists yet (initial trial run), allow submission cleanly.
  IF v_batch.inspection_status = 'not_submitted' AND v_batch.template_revision_id IS NOT NULL THEN
    RAISE EXCEPTION 'First Piece Inspection (FPI) must be submitted before ending production for batch %', v_batch.display_batch_number;
  END IF;

  IF p_total_qty <= 0 OR p_rejected_qty < 0 OR p_rework_qty < 0
     OR (p_rejected_qty + p_rework_qty) > p_total_qty THEN
    RAISE EXCEPTION 'Invalid quantities: total=%, rejected=%, rework=%', p_total_qty, p_rejected_qty, p_rework_qty;
  END IF;

  INSERT INTO public.production_submissions (
    job_id, submission_version, submitted_by_employee_id, submitted_device_id,
    total_qty, employee_entered_qty, rejected_qty, rework_qty, remarks, is_current, idempotency_key
  ) VALUES (
    v_job.id, 1, v_emp_id, v_dev_id,
    p_total_qty, p_total_qty, p_rejected_qty, p_rework_qty, p_remarks, true, p_idempotency_key
  ) RETURNING id INTO v_sub_id;

  UPDATE public.production_jobs SET status = 'submitted', ended_at = now() WHERE id = v_job.id;

  IF p_close_batch THEN
    PERFORM public.fn_close_batch(v_job.batch_id);
  END IF;

  SELECT part_number INTO v_part_no FROM public.parts WHERE id = v_job.part_id;
  PERFORM app_private.fn_push_notification(
    'prod-sub-' || v_sub_id::text, 'production_submitted', 'production_supervisor', NULL, v_job.business_unit_id,
    'Production Submitted for Verification',
    v_job.job_code || ' • ' || COALESCE(v_part_no,'') || ' — ' || p_total_qty || ' Nos',
    'info', 'production_job', v_job.id::text, '/management/prod/approvals', true
  );

  PERFORM app_private.fn_enqueue_sheets_event(
    'Live Production', v_job.id::text,
    jsonb_build_object('job_id', v_job.id, 'job_code', v_job.job_code, 'batch_number', v_batch.display_batch_number,
      'employee_entered_qty', p_total_qty, 'status', 'submitted', 'submitted_at', now()),
    'submitted'
  );

  PERFORM app_private.fn_write_audit(
    'production.submitted', 'production_submissions', v_sub_id::TEXT,
    NULL,
    jsonb_build_object('job_id', v_job.id, 'employee_entered_qty', p_total_qty)
  );

  RETURN jsonb_build_object(
    'submission_id', v_sub_id,
    'accepted_qty', p_total_qty - p_rejected_qty - p_rework_qty,
    'payable_qty', p_total_qty
  );
END;
$function$;

-- 5. Fixed fn_resubmit_production (also set employee_entered_qty)
CREATE OR REPLACE FUNCTION public.fn_resubmit_production(
  p_idempotency_key uuid,
  p_previous_submission_id uuid,
  p_total_qty integer,
  p_rejected_qty integer,
  p_rework_qty integer,
  p_remarks text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'app_private'
AS $function$
DECLARE
  v_emp_id UUID := app_private.current_employee_id();
  v_dev_id UUID := app_private.current_device_id();
  v_prev public.production_submissions%ROWTYPE;
  v_job public.production_jobs%ROWTYPE;
  v_new_id UUID;
BEGIN
  IF v_emp_id IS NULL THEN RAISE EXCEPTION 'Authenticated employee session required'; END IF;
  SELECT * INTO v_prev FROM public.production_submissions WHERE id = p_previous_submission_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Previous submission not found'; END IF;
  SELECT * INTO v_job FROM public.production_jobs WHERE id = v_prev.job_id FOR UPDATE;
  IF v_job.status <> 'returned' THEN RAISE EXCEPTION 'Only returned submissions may be resubmitted'; END IF;
  IF NOT app_private.employee_owns_job(v_job.id) THEN RAISE EXCEPTION 'Not authorized'; END IF;
  IF p_total_qty <= 0 OR p_rejected_qty < 0 OR p_rework_qty < 0 OR (p_rejected_qty + p_rework_qty) > p_total_qty THEN
    RAISE EXCEPTION 'Invalid quantities on resubmission';
  END IF;

  UPDATE public.production_submissions SET is_current = false WHERE id = v_prev.id;

  INSERT INTO public.production_submissions (
    job_id, submission_version, submitted_by_employee_id, submitted_device_id,
    total_qty, employee_entered_qty, rejected_qty, rework_qty, remarks, is_current, idempotency_key
  ) VALUES (
    v_job.id, v_prev.submission_version + 1, v_emp_id, v_dev_id,
    p_total_qty, p_total_qty, p_rejected_qty, p_rework_qty, p_remarks, true, p_idempotency_key
  ) RETURNING id INTO v_new_id;

  UPDATE public.production_corrections
  SET revised_submission_id = v_new_id
  WHERE original_submission_id = v_prev.id AND revised_submission_id IS NULL;

  UPDATE public.production_jobs SET status = 'submitted' WHERE id = v_job.id;

  PERFORM app_private.fn_write_audit('production.resubmitted', 'production_submissions', v_new_id::TEXT,
    jsonb_build_object('prev_id', v_prev.id, 'prev_total', v_prev.total_qty),
    jsonb_build_object('new_total', p_total_qty, 'version', v_prev.submission_version + 1)
  );
  RETURN jsonb_build_object('submission_id', v_new_id, 'version', v_prev.submission_version + 1);
END;
$function$;

-- 6. Fixed fn_save_or_submit_fpi (allow trial-run FPI submission when no template is configured yet)
CREATE OR REPLACE FUNCTION public.fn_save_or_submit_fpi(
  p_idempotency_key uuid,
  p_batch_id uuid,
  p_job_id uuid,
  p_submit boolean,
  p_observations jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'app_private'
AS $function$
DECLARE
  v_emp_id UUID := app_private.current_employee_id();
  v_dev_id UUID := app_private.current_device_id();
  v_existing public.inspection_reports%ROWTYPE;
  v_batch public.production_batches%ROWTYPE;
  v_attempt_no INT;
  v_prev_id UUID;
  v_report_id UUID;
  v_report_code TEXT;
  v_param public.inspection_parameters%ROWTYPE;
  v_obs JSONB;
  v_num NUMERIC(14,4);
  v_choice TEXT;
  v_text TEXT;
  v_lower NUMERIC(14,4);
  v_upper NUMERIC(14,4);
  v_result TEXT;
  v_dev NUMERIC(14,4);
  v_has_ng BOOLEAN := false;
  v_is_complete BOOLEAN := true;
  v_new_status TEXT;
BEGIN
  IF v_emp_id IS NULL THEN
    RAISE EXCEPTION 'Authenticated employee session is required to submit FPI';
  END IF;

  SELECT * INTO v_existing FROM public.inspection_reports WHERE idempotency_key = p_idempotency_key;
  IF FOUND THEN
    RETURN jsonb_build_object(
      'inspection_report_id', v_existing.id,
      'status', v_existing.status,
      'has_mandatory_ng', v_existing.has_mandatory_ng,
      'idempotent_replay', true
    );
  END IF;

  SELECT * INTO v_batch FROM public.production_batches WHERE id = p_batch_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Batch not found'; END IF;
  IF NOT app_private.can_access_bu(v_batch.business_unit_id) THEN
    RAISE EXCEPTION 'Not authorized for this business unit';
  END IF;
  IF v_batch.inspection_status = 'approved' THEN
    RAISE EXCEPTION 'Batch % already has an approved FPI and cannot be overwritten', v_batch.display_batch_number;
  END IF;

  SELECT COALESCE(MAX(attempt_no), 0) + 1,
         (SELECT id FROM public.inspection_reports WHERE batch_id = p_batch_id ORDER BY attempt_no DESC LIMIT 1)
  INTO v_attempt_no, v_prev_id
  FROM public.inspection_reports WHERE batch_id = p_batch_id;

  v_report_code := 'FPI-' || to_char(now(), 'YYYYMMDD') || '-' || SUBSTRING(gen_random_uuid()::TEXT, 1, 6);
  INSERT INTO public.inspection_reports (
    report_code, business_unit_id, batch_id, setup_id, job_id, template_revision_id,
    attempt_no, previous_attempt_id, status, has_mandatory_ng, is_complete,
    submitted_by_employee_id, submitted_device_id, idempotency_key
  ) VALUES (
    v_report_code, v_batch.business_unit_id, v_batch.id, v_batch.setup_id, p_job_id,
    v_batch.template_revision_id, v_attempt_no, v_prev_id, 'draft', false, false,
    v_emp_id, v_dev_id, p_idempotency_key
  ) RETURNING id INTO v_report_id;

  IF v_batch.template_revision_id IS NOT NULL THEN
    FOR v_param IN
      SELECT * FROM public.inspection_parameters
      WHERE template_revision_id = v_batch.template_revision_id
      ORDER BY param_no
    LOOP
      v_obs := NULL;
      SELECT elem INTO v_obs
      FROM jsonb_array_elements(COALESCE(p_observations, '[]'::jsonb)) elem
      WHERE (elem ->> 'param_id')::UUID = v_param.id
      LIMIT 1;

      v_num := NULL; v_choice := NULL; v_text := NULL; v_result := NULL; v_dev := NULL;

      IF v_obs IS NOT NULL THEN
        IF v_param.observation_type = 'numeric' THEN
          v_num := NULLIF(v_obs ->> 'numeric_value', '')::NUMERIC(14,4);
          IF v_num IS NOT NULL AND v_param.nominal_value IS NOT NULL THEN
            v_lower := v_param.nominal_value + COALESCE(v_param.lower_tolerance, 0);
            v_upper := v_param.nominal_value + COALESCE(v_param.upper_tolerance, 0);
            IF (v_param.inclusive_bounds AND v_num >= v_lower AND v_num <= v_upper)
               OR (NOT v_param.inclusive_bounds AND v_num > v_lower AND v_num < v_upper) THEN
              v_result := 'ok';
              v_dev := 0.0000;
            ELSE
              v_result := 'ng';
              v_dev := CASE WHEN v_num > v_upper THEN v_num - v_upper ELSE v_num - v_lower END;
            END IF;
          ELSIF v_num IS NOT NULL THEN
            v_result := 'info';
          END IF;
        ELSIF v_param.observation_type IN ('ok_ng', 'yes_no', 'visual') THEN
          v_choice := UPPER(NULLIF(v_obs ->> 'choice_value', ''));
          IF v_choice IN ('OK', 'YES', 'PASS') THEN
            v_result := 'ok';
          ELSIF v_choice IN ('NG', 'NO', 'FAIL') THEN
            v_result := 'ng';
          END IF;
        ELSE
          v_text := NULLIF(v_obs ->> 'text_value', '');
          IF v_text IS NOT NULL THEN v_result := 'info'; END IF;
        END IF;
      END IF;

      IF v_param.is_mandatory AND v_result IS NULL THEN
        v_is_complete := false;
      END IF;
      IF v_param.is_mandatory AND v_result = 'ng' THEN
        v_has_ng := true;
      END IF;

      INSERT INTO public.inspection_observations (
        inspection_report_id, parameter_snapshot, numeric_value, choice_value, text_value, result, deviation_from_limit
      ) VALUES (
        v_report_id,
        jsonb_build_object(
          'param_id', v_param.id, 'param_no', v_param.param_no,
          'balloon_no', v_param.balloon_no, 'param_name', v_param.param_name,
          'observation_type', v_param.observation_type,
          'nominal_value', v_param.nominal_value,
          'lower_tolerance', v_param.lower_tolerance,
          'upper_tolerance', v_param.upper_tolerance,
          'unit', v_param.unit, 'is_ctq', v_param.is_ctq,
          'is_mandatory', v_param.is_mandatory, 'inclusive_bounds', v_param.inclusive_bounds
        ),
        v_num, v_choice, v_text, v_result, v_dev
      );
    END LOOP;
  END IF;

  IF NOT p_submit THEN
    v_new_status := 'draft';
  ELSIF v_has_ng THEN
    v_new_status := 'quality_hold';
  ELSIF NOT v_is_complete THEN
    RAISE EXCEPTION 'Cannot submit incomplete FPI without NG failure; save as draft or complete all mandatory parameters';
  ELSE
    v_new_status := 'pending_quality_approval';
  END IF;

  UPDATE public.inspection_reports
  SET status = v_new_status, has_mandatory_ng = v_has_ng, is_complete = v_is_complete
  WHERE id = v_report_id;

  UPDATE public.production_batches
  SET inspection_status = v_new_status,
      status = CASE WHEN v_new_status = 'quality_hold' THEN 'quality_hold' ELSE status END
  WHERE id = v_batch.id;

  IF v_new_status = 'quality_hold' THEN
    INSERT INTO public.quality_holds (
      business_unit_id, batch_id, setup_id, inspection_report_id, affected_qty, reason, status
    ) VALUES (
      v_batch.business_unit_id, v_batch.id, v_batch.setup_id, v_report_id, 0,
      'Mandatory parameter NG detected during FPI attempt ' || v_attempt_no, 'active'
    );
    UPDATE public.machine_setups SET setup_status = 'on_hold' WHERE id = v_batch.setup_id;
    IF p_job_id IS NOT NULL THEN
      UPDATE public.production_jobs SET status = 'on_hold' WHERE id = p_job_id AND status = 'active';
    END IF;
  END IF;

  PERFORM app_private.fn_write_audit(
    'fpi.' || v_new_status, 'inspection_reports', v_report_id::TEXT,
    NULL,
    jsonb_build_object('batch_id', v_batch.id, 'attempt_no', v_attempt_no, 'has_mandatory_ng', v_has_ng, 'is_complete', v_is_complete)
  );

  RETURN jsonb_build_object(
    'inspection_report_id', v_report_id,
    'report_code', v_report_code,
    'attempt_no', v_attempt_no,
    'status', v_new_status,
    'has_mandatory_ng', v_has_ng,
    'is_complete', v_is_complete
  );
END;
$function$;
