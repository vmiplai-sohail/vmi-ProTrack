-- ============================================================================
-- Migration 024: Trial-Run Approval Clearance for Zero-Template FPI Batches
-- ============================================================================
-- When a batch has NO FPI template configured yet (template_revision_id IS NULL,
-- e.g., initial trial run), production approval immediately clears earnings to
-- 'approved' (posted_at = now()) instead of leaving them stuck indefinitely in
-- 'pending_quality_approval'.
-- Active Quality Holds and real FPI-template-backed batches remain strictly gated!
-- ============================================================================

CREATE OR REPLACE FUNCTION public.fn_decide_production(
  p_submission_id uuid,
  p_remarks text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'app_private'
AS $function$
DECLARE
  v_user_id UUID := app_private.current_management_user_id();
  v_sub public.production_submissions%ROWTYPE;
  v_job public.production_jobs%ROWTYPE;
  v_batch public.production_batches%ROWTYPE;
  v_period_id UUID;
  v_gross_paise BIGINT;
  v_hold_active BOOLEAN;
  v_tx_state TEXT;
  v_share RECORD;
  v_posted_count INT := 0;
BEGIN
  IF v_user_id IS NULL OR NOT (app_private.is_production_supervisor() OR app_private.is_operational_head() OR app_private.is_plant_head()) THEN
    RAISE EXCEPTION 'Only Production Supervisor, Operational Head, or Plant Head can approve production quantities';
  END IF;

  SELECT * INTO v_sub FROM public.production_submissions WHERE id = p_submission_id FOR UPDATE;
  IF NOT FOUND OR NOT v_sub.is_current THEN
    RAISE EXCEPTION 'Current production submission not found';
  END IF;

  IF EXISTS (SELECT 1 FROM public.production_approvals WHERE submission_id = p_submission_id) THEN
    RAISE EXCEPTION 'Submission already decided (duplicate approval prevented)';
  END IF;

  SELECT * INTO v_job FROM public.production_jobs WHERE id = v_sub.job_id FOR UPDATE;
  IF NOT app_private.can_access_bu(v_job.business_unit_id) THEN
    RAISE EXCEPTION 'Not authorized for this business unit';
  END IF;

  SELECT * INTO v_batch FROM public.production_batches WHERE id = v_job.batch_id FOR SHARE;
  v_period_id := app_private.fn_ensure_open_earning_period(v_job.shift_date);

  INSERT INTO public.production_approvals (submission_id, decision, decided_by, remarks)
  VALUES (v_sub.id, 'approved', v_user_id, p_remarks);

  UPDATE public.production_jobs SET status = 'approved' WHERE id = v_job.id;

  SELECT EXISTS (
    SELECT 1 FROM public.quality_holds qh
    WHERE qh.batch_id = v_batch.id AND qh.status = 'active'
  ) INTO v_hold_active;

  IF v_hold_active THEN
    v_tx_state := 'quality_hold';
  ELSIF v_batch.inspection_status = 'approved' OR v_batch.template_revision_id IS NULL THEN
    -- Clear immediately when FPI is approved OR no FPI template exists yet (trial run).
    v_tx_state := 'approved';
  ELSE
    v_tx_state := 'pending_quality_approval';
  END IF;

  v_gross_paise := ROUND(v_sub.total_qty::NUMERIC * v_job.rate_per_piece_snapshot * 100)::BIGINT;

  IF v_job.job_type = 'individual' THEN
    INSERT INTO public.earnings_transactions (
      submission_id, job_id, employee_id, business_unit_id, earning_period_id,
      shift_date, job_type, original_qty, rework_qty, rework_amount,
      rate_per_piece, gross_job_amount, share_percentage_bps, amount, state,
      idempotency_key, posted_at
    ) VALUES (
      v_sub.id, v_job.id, v_job.started_by_employee_id, v_job.business_unit_id, v_period_id,
      v_job.shift_date, 'individual', v_sub.total_qty, v_sub.rework_qty, 0.00,
      v_job.rate_per_piece_snapshot, (v_gross_paise::NUMERIC / 100.00)::NUMERIC(14,2),
      10000, (v_gross_paise::NUMERIC / 100.00)::NUMERIC(14,2), v_tx_state,
      v_sub.id::TEXT || ':' || v_job.started_by_employee_id::TEXT,
      CASE WHEN v_tx_state = 'approved' THEN now() ELSE NULL END
    ) ON CONFLICT (submission_id, employee_id) DO NOTHING;
    v_posted_count := 1;
  ELSE
    FOR v_share IN SELECT * FROM app_private.fn_calculate_group_shares_paise(v_gross_paise, v_job.id)
    LOOP
      INSERT INTO public.earnings_transactions (
        submission_id, job_id, employee_id, business_unit_id, earning_period_id,
        shift_date, job_type, original_qty, rework_qty, rework_amount,
        rate_per_piece, gross_job_amount, share_percentage_bps, amount, state,
        idempotency_key, posted_at
      ) VALUES (
        v_sub.id, v_job.id, v_share.employee_id, v_job.business_unit_id, v_period_id,
        v_job.shift_date, 'group', v_sub.total_qty, v_sub.rework_qty, 0.00,
        v_job.rate_per_piece_snapshot, (v_gross_paise::NUMERIC / 100.00)::NUMERIC(14,2),
        v_share.share_bps, (v_share.allocated_paise::NUMERIC / 100.00)::NUMERIC(14,2), v_tx_state,
        v_sub.id::TEXT || ':' || v_share.employee_id::TEXT,
        CASE WHEN v_tx_state = 'approved' THEN now() ELSE NULL END
      ) ON CONFLICT (submission_id, employee_id) DO NOTHING;
      v_posted_count := v_posted_count + 1;
    END LOOP;
  END IF;

  PERFORM app_private.fn_write_audit(
    'production.approved', 'production_submissions', v_sub.id::TEXT,
    NULL,
    jsonb_build_object('job_id', v_job.id, 'total_qty', v_sub.total_qty, 'earnings_state', v_tx_state, 'ledger_rows', v_posted_count),
    p_remarks
  );

  IF app_private.can_view_financials() THEN
    RETURN jsonb_build_object(
      'submission_id', v_sub.id, 'status', 'approved',
      'earnings_state', v_tx_state, 'ledger_rows', v_posted_count,
      'gross_job_amount', (v_gross_paise::NUMERIC / 100.00)::NUMERIC(14,2)
    );
  ELSE
    RETURN jsonb_build_object(
      'submission_id', v_sub.id, 'status', 'approved',
      'quality_clearance_status', v_tx_state
    );
  END IF;
END;
$function$;
