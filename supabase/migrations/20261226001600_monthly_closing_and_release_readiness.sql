-- =============================================================================
-- VMI ProTrack — Migration 016: Monthly Earnings Closing Summary RPC
--
-- Forward-only, additive, zero destructive operations.
-- Reuses existing earning_periods, earning_period_closures,
-- fn_close_earning_period, and fn_reopen_earning_period.
-- =============================================================================

CREATE OR REPLACE FUNCTION public.fn_get_monthly_closing_summary(
  p_year INT,
  p_month INT
)
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private
AS $$
DECLARE
  v_start DATE;
  v_end DATE;
  v_period public.earning_periods%ROWTYPE;
  v_closed_by_name TEXT;
  v_approved_direct NUMERIC(14,2) := 0;
  v_approved_contract NUMERIC(14,2) := 0;
  v_pending_qc_count INT := 0;
  v_pending_qc_amt NUMERIC(14,2) := 0;
  v_pending_sup_count INT := 0;
  v_pending_sup_amt NUMERIC(14,2) := 0;
  v_hold_count INT := 0;
  v_hold_amt NUMERIC(14,2) := 0;
  v_returned_count INT := 0;
  v_returned_amt NUMERIC(14,2) := 0;
  v_active_jobs_count INT := 0;
  v_blocking_count INT := 0;
  v_approved_count INT := 0;
  v_periods JSONB;
  v_history JSONB;
BEGIN
  IF NOT app_private.is_plant_head() THEN
    RAISE EXCEPTION 'Only Plant Head can view monthly earnings closing';
  END IF;
  IF p_year < 2024 OR p_year > 2100 OR p_month < 1 OR p_month > 12 THEN
    RAISE EXCEPTION 'Invalid year or month: %-%.', p_year, p_month;
  END IF;

  v_start := make_date(p_year, p_month, 1);
  v_end := (v_start + INTERVAL '1 month' - INTERVAL '1 day')::DATE;

  SELECT * INTO v_period
  FROM public.earning_periods
  WHERE year = p_year AND month = p_month;

  IF FOUND AND v_period.closed_by IS NOT NULL THEN
    SELECT full_name INTO v_closed_by_name
    FROM public.management_profiles
    WHERE id = v_period.closed_by;
  END IF;

  SELECT
    COALESCE(SUM(CASE WHEN et.state IN ('approved','adjusted','period_locked') AND e.employment_type <> 'contract' THEN et.amount ELSE 0 END), 0),
    COALESCE(SUM(CASE WHEN et.state IN ('approved','adjusted','period_locked') AND e.employment_type = 'contract' THEN et.amount ELSE 0 END), 0),
    COUNT(*) FILTER (WHERE et.state IN ('approved','adjusted','period_locked')),
    COUNT(*) FILTER (WHERE et.state IN ('pending_quality_approval','pending_both_approvals')),
    COALESCE(SUM(CASE WHEN et.state IN ('pending_quality_approval','pending_both_approvals') THEN et.amount ELSE 0 END), 0),
    COUNT(*) FILTER (WHERE et.state = 'pending_production_approval'),
    COALESCE(SUM(CASE WHEN et.state = 'pending_production_approval' THEN et.amount ELSE 0 END), 0),
    COUNT(*) FILTER (WHERE et.state = 'quality_hold'),
    COALESCE(SUM(CASE WHEN et.state = 'quality_hold' THEN et.amount ELSE 0 END), 0),
    COUNT(*) FILTER (WHERE et.state = 'returned_for_correction'),
    COALESCE(SUM(CASE WHEN et.state = 'returned_for_correction' THEN et.amount ELSE 0 END), 0),
    COUNT(*) FILTER (WHERE et.state NOT IN ('approved','adjusted','period_locked'))
  INTO
    v_approved_direct, v_approved_contract, v_approved_count,
    v_pending_qc_count, v_pending_qc_amt,
    v_pending_sup_count, v_pending_sup_amt,
    v_hold_count, v_hold_amt,
    v_returned_count, v_returned_amt,
    v_blocking_count
  FROM public.earnings_transactions et
  JOIN public.employees e ON e.id = et.employee_id
  WHERE et.shift_date BETWEEN v_start AND v_end;

  SELECT COUNT(*) INTO v_active_jobs_count
  FROM public.production_jobs
  WHERE shift_date BETWEEN v_start AND v_end
    AND status = 'active';

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id', ep.id,
    'year', ep.year,
    'month', ep.month,
    'status', ep.status,
    'closed_at', ep.closed_at
  ) ORDER BY ep.year DESC, ep.month DESC), '[]'::jsonb)
  INTO v_periods
  FROM public.earning_periods ep;

  IF v_period.id IS NOT NULL THEN
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'id', c.id,
      'action', c.action,
      'performed_by_name', COALESCE(mp.full_name, 'Plant Head'),
      'reason', c.reason,
      'performed_at', c.performed_at
    ) ORDER BY c.performed_at DESC), '[]'::jsonb)
    INTO v_history
    FROM public.earning_period_closures c
    LEFT JOIN public.management_profiles mp ON mp.id = c.performed_by
    WHERE c.earning_period_id = v_period.id;
  ELSE
    v_history := '[]'::jsonb;
  END IF;

  RETURN jsonb_build_object(
    'period_exists', (v_period.id IS NOT NULL),
    'earning_period_id', v_period.id,
    'year', p_year,
    'month', p_month,
    'start_date', v_start,
    'end_date', v_end,
    'status', COALESCE(v_period.status, 'open'),
    'closed_by_name', v_closed_by_name,
    'closed_at', v_period.closed_at,
    'approved_direct', v_approved_direct,
    'approved_contract', v_approved_contract,
    'approved_total', v_approved_direct + v_approved_contract,
    'approved_count', v_approved_count,
    'pending_qc_count', v_pending_qc_count,
    'pending_qc_amount', v_pending_qc_amt,
    'pending_supervisor_count', v_pending_sup_count,
    'pending_supervisor_amount', v_pending_sup_amt,
    'quality_hold_count', v_hold_count,
    'quality_hold_amount', v_hold_amt,
    'returned_count', v_returned_count,
    'returned_amount', v_returned_amt,
    'active_jobs_count', v_active_jobs_count,
    'blocking_count', v_blocking_count,
    'can_close', (v_period.id IS NOT NULL AND COALESCE(v_period.status, 'open') <> 'closed' AND v_blocking_count = 0),
    'periods', v_periods,
    'history', v_history
  );
END;
$$;

REVOKE ALL ON FUNCTION public.fn_get_monthly_closing_summary(INT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_get_monthly_closing_summary(INT, INT) TO authenticated;
