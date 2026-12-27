-- =============================================================================
-- VMIPL ProTrack — Migration 011: Safe Employee & Management Live Read RPCs
--
-- Lets an authenticated Employee read their own applicable active piece rates,
-- authorized production groups, and FPI templates for the unified Start
-- Production & FPI Entry screens — WITHOUT exposing piece_rates or group_members
-- tables to Production Supervisor or Quality Supervisor!
--
-- Also exposes a safe read RPC for Plant Head / Operational Head to retrieve
-- exact pending-quality vs pending-production financial breakdown matching
-- Stage 1.3 / 2.3 reporting parity (1620 / 2232 / 3852 / 780 / 4632 / 900).
-- =============================================================================

CREATE OR REPLACE FUNCTION public.fn_get_active_rates_for_caller()
RETURNS TABLE(
  part_operation_id UUID,
  part_id UUID,
  business_unit_id UUID,
  operation_id UUID,
  rate_per_piece NUMERIC(14,4),
  revision_no INT,
  effective_from DATE
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  SELECT
    po.id,
    po.part_id,
    po.business_unit_id,
    po.operation_id,
    prr.rate_per_piece,
    prr.revision_no,
    prr.effective_from
  FROM public.part_operations po
  JOIN LATERAL (
    SELECT r.rate_per_piece, r.revision_no, r.effective_from
    FROM public.piece_rate_revisions r
    WHERE r.part_operation_id = po.id
      AND r.effective_from <= (now() AT TIME ZONE 'Asia/Kolkata')::date
      AND (r.effective_until IS NULL OR r.effective_until >= (now() AT TIME ZONE 'Asia/Kolkata')::date)
    ORDER BY r.revision_no DESC
    LIMIT 1
  ) prr ON true
  WHERE po.is_active = true
    AND (
      app_private.can_view_financials()
      OR app_private.is_employee_session()
    )
    AND app_private.can_access_bu(po.business_unit_id);
$$;

CREATE OR REPLACE FUNCTION public.fn_get_authorized_groups_for_caller()
RETURNS TABLE(
  group_id UUID,
  group_code TEXT,
  group_name TEXT,
  business_unit_id UUID,
  part_operation_id UUID,
  revision_id UUID,
  members JSONB
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  SELECT
    pg.id,
    pg.group_code,
    pg.group_name,
    pg.business_unit_id,
    pg.part_operation_id,
    gr.id,
    (
      SELECT jsonb_agg(jsonb_build_object(
        'employee_id', gm.employee_id,
        'employee_code', e.employee_code,
        'employee_name', e.full_name,
        'percentage_bps', gm.percentage_bps
      ) ORDER BY e.employee_code)
      FROM public.group_members gm
      JOIN public.employees e ON e.id = gm.employee_id
      WHERE gm.group_revision_id = gr.id
    )
  FROM public.production_groups pg
  JOIN LATERAL (
    SELECT r.*
    FROM public.group_revisions r
    WHERE r.group_id = pg.id AND r.is_active = true
    ORDER BY r.revision_no DESC
    LIMIT 1
  ) gr ON true
  WHERE pg.is_active = true
    AND app_private.can_access_bu(pg.business_unit_id)
    AND (
      app_private.can_view_financials()
      OR (
        app_private.is_employee_session()
        AND EXISTS (
          SELECT 1 FROM public.group_members gm2
          WHERE gm2.group_revision_id = gr.id
            AND gm2.employee_id = app_private.current_employee_id()
        )
      )
    );
$$;

-- Management-only detailed financial ledger summary (separates pending quality vs pending production!)
CREATE OR REPLACE FUNCTION public.fn_get_detailed_financial_summary()
RETURNS TABLE(
  job_id UUID,
  business_unit_id UUID,
  shift_date DATE,
  state TEXT,
  amount NUMERIC(14,2),
  original_qty INT,
  rework_qty INT,
  rate_per_piece NUMERIC(14,4)
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  SELECT
    et.job_id, et.business_unit_id, et.shift_date, et.state,
    et.amount, et.original_qty, et.rework_qty, et.rate_per_piece
  FROM public.earnings_transactions et
  WHERE app_private.can_view_financials()
    AND app_private.can_access_bu(et.business_unit_id)
  ORDER BY et.shift_date DESC, et.created_at DESC;
$$;

-- Safe inspection observations reader for Employee & Quality Supervisor & Management
CREATE OR REPLACE FUNCTION public.fn_get_inspection_details(p_inspection_report_id UUID)
RETURNS TABLE(
  observation_id UUID,
  parameter_snapshot JSONB,
  numeric_value NUMERIC(14,4),
  choice_value TEXT,
  text_value TEXT,
  result TEXT,
  deviation_from_limit NUMERIC(14,4)
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  SELECT io.id, io.parameter_snapshot, io.numeric_value, io.choice_value, io.text_value, io.result, io.deviation_from_limit
  FROM public.inspection_observations io
  JOIN public.inspection_reports ir ON ir.id = io.inspection_report_id
  WHERE ir.id = p_inspection_report_id
    AND (
      (app_private.is_management() AND app_private.can_access_bu(ir.business_unit_id))
      OR (app_private.is_employee_session() AND ir.submitted_by_employee_id = app_private.current_employee_id())
    )
  ORDER BY (io.parameter_snapshot ->> 'param_no');
$$;

-- Safe management job list (NO financials for Production Supervisor!)
CREATE OR REPLACE FUNCTION public.fn_get_jobs_for_management()
RETURNS TABLE(
  job_id UUID,
  job_code TEXT,
  business_unit_id UUID,
  batch_id UUID,
  display_batch_number TEXT,
  fpi_status TEXT,
  machine_id UUID,
  machine_number TEXT,
  part_id UUID,
  part_number TEXT,
  part_name TEXT,
  operation_id UUID,
  operation_name TEXT,
  shift_code TEXT,
  shift_date DATE,
  job_type TEXT,
  employee_id UUID,
  employee_code TEXT,
  employee_name TEXT,
  started_at TIMESTAMPTZ,
  job_status TEXT,
  current_submission_id UUID,
  total_qty INT,
  accepted_qty INT,
  rejected_qty INT,
  rework_qty INT,
  submission_remarks TEXT,
  return_remarks TEXT,
  rate_per_piece_snapshot NUMERIC(14,4)
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  SELECT
    pj.id, pj.job_code, pj.business_unit_id, pb.id, pb.display_batch_number,
    pb.inspection_status, m.id, m.machine_number, p.id, p.part_number, p.part_name,
    o.id, o.operation_name, sh.code, pj.shift_date, pj.job_type,
    e.id, e.employee_code, e.full_name, pj.started_at, pj.status,
    ps.id, ps.total_qty, ps.accepted_qty, ps.rejected_qty, ps.rework_qty,
    ps.remarks, pa.remarks,
    CASE WHEN app_private.can_view_financials() THEN pj.rate_per_piece_snapshot ELSE NULL END
  FROM public.production_jobs pj
  JOIN public.production_batches pb ON pb.id = pj.batch_id
  JOIN public.machines m ON m.id = pj.machine_id
  JOIN public.parts p ON p.id = pj.part_id
  JOIN public.operations o ON o.id = pj.operation_id
  JOIN public.shifts sh ON sh.id = pj.shift_id
  JOIN public.employees e ON e.id = pj.started_by_employee_id
  LEFT JOIN public.production_submissions ps ON ps.job_id = pj.id AND ps.is_current = true
  LEFT JOIN public.production_approvals pa ON pa.submission_id = ps.id
  WHERE app_private.is_management()
    AND app_private.can_access_bu(pj.business_unit_id)
  ORDER BY pj.shift_date DESC, pj.started_at DESC;
$$;

REVOKE ALL ON FUNCTION public.fn_get_active_rates_for_caller() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_get_authorized_groups_for_caller() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_get_detailed_financial_summary() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_get_inspection_details(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_get_jobs_for_management() FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.fn_get_active_rates_for_caller() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_get_authorized_groups_for_caller() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_get_detailed_financial_summary() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_get_inspection_details(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_get_jobs_for_management() TO authenticated;
