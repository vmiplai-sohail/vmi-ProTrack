-- =============================================================================
-- VMI ProTrack — Migration 015: Stage 3.3 Approval Routing Parity,
-- Non-Owner Group Member Visibility & Frozen Share Resolution
--
-- Forward-only, additive, zero mutation of posted ledger entries or audit logs.
-- Zero financial exposure to Production Supervisor / Quality Supervisor.
-- =============================================================================

-- 1. Upgrade v_employee_own_production so group members ALWAYS see every job
--    where they have a frozen share (via production_job_members OR their own
--    earnings_transactions row), with the EXACT frozen share bps (e.g. 5000 = 50%).
CREATE OR REPLACE VIEW public.v_employee_own_production AS
SELECT
  pj.id AS job_id,
  pj.job_code,
  pj.business_unit_id,
  bu.name AS business_unit_name,
  pb.id AS batch_id,
  pb.display_batch_number,
  pb.inspection_status AS fpi_status,
  m.machine_number,
  p.part_number,
  p.part_name,
  o.operation_code,
  o.operation_name,
  sh.code AS shift_code,
  pj.shift_date,
  pj.job_type,
  pj.rate_per_piece_snapshot AS applicable_rate,
  COALESCE(et_me.share_percentage_bps, pjm.percentage_bps_snapshot, 10000) AS my_share_bps,
  pj.started_at,
  pj.ended_at,
  pj.status AS job_status,
  ps.id AS current_submission_id,
  ps.total_qty,
  ps.accepted_qty,
  ps.rejected_qty,
  ps.rework_qty,
  ps.remarks AS submission_remarks,
  pa.decision AS approval_decision,
  pa.remarks AS return_or_approval_remarks
FROM public.production_jobs pj
JOIN public.business_units bu ON bu.id = pj.business_unit_id
JOIN public.production_batches pb ON pb.id = pj.batch_id
JOIN public.machines m ON m.id = pj.machine_id
JOIN public.parts p ON p.id = pj.part_id
JOIN public.operations o ON o.id = pj.operation_id
JOIN public.shifts sh ON sh.id = pj.shift_id
LEFT JOIN public.production_job_members pjm
  ON pjm.job_id = pj.id AND pjm.employee_id = app_private.current_employee_id()
LEFT JOIN LATERAL (
  SELECT et.employee_id, et.share_percentage_bps
  FROM public.earnings_transactions et
  WHERE et.job_id = pj.id
    AND et.employee_id = app_private.current_employee_id()
  ORDER BY et.posted_at DESC
  LIMIT 1
) et_me ON true
LEFT JOIN public.production_submissions ps
  ON ps.job_id = pj.id AND ps.is_current = true
LEFT JOIN public.production_approvals pa
  ON pa.submission_id = ps.id
WHERE app_private.is_employee_session()
  AND (
    pj.started_by_employee_id = app_private.current_employee_id()
    OR pjm.employee_id IS NOT NULL
    OR et_me.employee_id IS NOT NULL
  );

-- 2. Upgrade fn_get_jobs_for_management() to expose a non-financial boolean
--    flag `is_pending_supervisor_approval` & `is_pending_quality_approval`
--    derived directly from authoritative earnings_transactions states.
--    STRICTLY ZERO rupee rates or monetary amounts exposed to Prod/QC Supervisors!
DROP FUNCTION IF EXISTS public.fn_get_jobs_for_management();

CREATE FUNCTION public.fn_get_jobs_for_management()
RETURNS TABLE(
  job_id uuid,
  job_code text,
  business_unit_id uuid,
  batch_id uuid,
  display_batch_number text,
  fpi_status text,
  machine_id uuid,
  machine_number text,
  part_id uuid,
  part_number text,
  part_name text,
  operation_id uuid,
  operation_name text,
  shift_code text,
  shift_date date,
  job_type text,
  employee_id uuid,
  employee_code text,
  employee_name text,
  started_at timestamptz,
  job_status text,
  current_submission_id uuid,
  total_qty integer,
  accepted_qty integer,
  rejected_qty integer,
  rework_qty integer,
  submission_remarks text,
  return_remarks text,
  rate_per_piece_snapshot numeric,
  is_pending_supervisor_approval boolean,
  is_pending_quality_approval boolean
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public, app_private
AS $$
  SELECT
    pj.id, pj.job_code, pj.business_unit_id, pb.id, pb.display_batch_number,
    pb.inspection_status, m.id, m.machine_number, p.id, p.part_number, p.part_name,
    o.id, o.operation_name, sh.code, pj.shift_date, pj.job_type,
    e.id, e.employee_code, e.full_name, pj.started_at, pj.status,
    ps.id, ps.total_qty, ps.accepted_qty, ps.rejected_qty, ps.rework_qty,
    ps.remarks, pa.remarks,
    CASE WHEN app_private.can_view_financials() THEN pj.rate_per_piece_snapshot ELSE NULL END,
    EXISTS (
      SELECT 1 FROM public.earnings_transactions et
      WHERE et.job_id = pj.id
        AND et.state IN ('pending_production_approval', 'pending_both_approvals')
    ) AS is_pending_supervisor_approval,
    EXISTS (
      SELECT 1 FROM public.earnings_transactions et
      WHERE et.job_id = pj.id
        AND et.state IN ('pending_quality_approval', 'pending_both_approvals')
    ) AS is_pending_quality_approval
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

REVOKE ALL ON FUNCTION public.fn_get_jobs_for_management() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_get_jobs_for_management() TO authenticated;
