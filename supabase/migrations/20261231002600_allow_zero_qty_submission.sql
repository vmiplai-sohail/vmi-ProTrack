-- ============================================================================
-- Migration 026: Allow Zero-Quantity Production Submission (Temporary Rule)
-- ============================================================================
-- Per owner instruction: allow production submission and resubmission even
-- when total part count (total_qty) is 0 (with rejected_qty=0, rework_qty=0).
-- Negative quantities and (rejected_qty + rework_qty) > total_qty remain
-- strictly blocked.
-- ============================================================================

-- 1. Relax CHECK constraints from > 0 to >= 0
ALTER TABLE public.production_submissions
  DROP CONSTRAINT IF EXISTS production_submissions_total_qty_check;
ALTER TABLE public.production_submissions
  ADD CONSTRAINT production_submissions_total_qty_check CHECK (total_qty >= 0);

ALTER TABLE public.earnings_transactions
  DROP CONSTRAINT IF EXISTS earnings_transactions_original_qty_check;
ALTER TABLE public.earnings_transactions
  ADD CONSTRAINT earnings_transactions_original_qty_check CHECK (original_qty >= 0);

-- 2. Update fn_submit_production to allow p_total_qty = 0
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

  IF p_total_qty < 0 OR p_rejected_qty < 0 OR p_rework_qty < 0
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

-- 3. Update fn_resubmit_production to allow p_total_qty = 0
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
  IF p_total_qty < 0 OR p_rejected_qty < 0 OR p_rework_qty < 0 OR (p_rejected_qty + p_rework_qty) > p_total_qty THEN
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
