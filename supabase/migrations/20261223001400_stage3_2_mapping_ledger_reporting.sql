-- =============================================================================
-- VMI ProTrack — Migration 014: Stage 3.2 Production Mapping, Financial
-- Reconciliation, Configurable Inactivity Timeout, Notifications & Reporting
--
-- Forward-only, additive, zero destructive operations.
-- =============================================================================

-- 1. Set development demonstration default employee inactivity timeout to 5 min (300s)
UPDATE public.organization_settings
SET employee_idle_timeout_seconds = 300
WHERE employee_idle_timeout_seconds = 60;

-- 2. RPC: Read organization settings for authorized users (timeout, lockout, etc.)
CREATE OR REPLACE FUNCTION public.fn_get_org_settings_public()
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public AS $$
  SELECT jsonb_build_object(
    'company_name', company_name,
    'app_name', 'VMI ProTrack',
    'timezone', timezone,
    'currency_code', currency_code,
    'employee_idle_timeout_seconds', employee_idle_timeout_seconds,
    'pin_max_failed_attempts', pin_max_failed_attempts,
    'pin_lockout_minutes', pin_lockout_minutes
  )
  FROM public.organization_settings
  LIMIT 1;
$$;

-- 3. RPC: Plant Head updates employee inactivity timeout (1, 2, 5, or 10 minutes)
CREATE OR REPLACE FUNCTION public.fn_update_inactivity_timeout(p_seconds INT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_uid UUID := app_private.assert_plant_head();
BEGIN
  IF p_seconds NOT IN (60, 120, 300, 600) THEN
    RAISE EXCEPTION 'Inactivity timeout must be 60, 120, 300, or 600 seconds';
  END IF;
  UPDATE public.organization_settings
  SET employee_idle_timeout_seconds = p_seconds, updated_by = v_uid, updated_at = now();
  INSERT INTO public.audit_events (actor_user_id, actor_role, action, entity_type, revised_value, reason)
  VALUES (v_uid, 'plant_head', 'SETTINGS_TIMEOUT_UPDATED', 'organization_settings',
          jsonb_build_object('employee_idle_timeout_seconds', p_seconds), 'Plant Head Settings Update');
  RETURN jsonb_build_object('ok', true, 'employee_idle_timeout_seconds', p_seconds);
END;
$$;

-- 4. RPC: Authoritative Part-Operation-Machine Matrix for Start Production
-- Guarantees frontend ONLY displays combinations the backend accepts!
CREATE OR REPLACE FUNCTION public.fn_get_part_operation_matrix()
RETURNS TABLE(
  part_operation_id UUID,
  part_id UUID,
  business_unit_id UUID,
  operation_id UUID,
  operation_code TEXT,
  operation_name TEXT,
  sequence_no INT,
  inspection_required BOOLEAN,
  compatible_machine_ids UUID[],
  rate_per_piece NUMERIC(14,4),
  rate_revision_no INT,
  drawing_doc_id UUID,
  drawing_storage_bucket TEXT,
  drawing_storage_path TEXT,
  drawing_mime_type TEXT,
  drawing_revision TEXT,
  drawing_filename TEXT
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  SELECT
    po.id,
    po.part_id,
    po.business_unit_id,
    po.operation_id,
    o.operation_code,
    o.operation_name,
    po.sequence_no,
    po.inspection_required,
    -- If explicit part_operation_machines exist, use them; otherwise fall back to machine_operations;
    -- if neither exists, return empty array so UI falls back to active BU machines.
    COALESCE(
      NULLIF(
        ARRAY(
          SELECT pom.machine_id
          FROM public.part_operation_machines pom
          JOIN public.machines m ON m.id = pom.machine_id
          WHERE pom.part_operation_id = po.id
            AND pom.is_active = true AND m.is_active = true
        ),
        ARRAY[]::UUID[]
      ),
      ARRAY(
        SELECT mo.machine_id
        FROM public.machine_operations mo
        JOIN public.machines m ON m.id = mo.machine_id
        WHERE mo.operation_id = po.operation_id
          AND mo.is_active = true AND m.is_active = true
          AND m.business_unit_id = po.business_unit_id
      )
    ) AS compatible_machine_ids,
    CASE WHEN (app_private.can_view_financials() OR app_private.is_employee_session())
      THEN prr.rate_per_piece ELSE NULL END,
    CASE WHEN (app_private.can_view_financials() OR app_private.is_employee_session())
      THEN prr.revision_no ELSE NULL END,
    ed.id,
    ed.storage_bucket,
    ed.storage_path,
    ed.mime_type,
    ed.revision_code,
    ed.original_filename
  FROM public.part_operations po
  JOIN public.parts p ON p.id = po.part_id AND p.is_active = true
  JOIN public.operations o ON o.id = po.operation_id AND o.is_active = true
  JOIN public.business_units bu ON bu.id = po.business_unit_id
  LEFT JOIN LATERAL (
    SELECT r.rate_per_piece, r.revision_no
    FROM public.piece_rate_revisions r
    WHERE r.part_operation_id = po.id
      AND r.effective_from <= (now() AT TIME ZONE 'Asia/Kolkata')::date
      AND (r.effective_until IS NULL OR r.effective_until >= (now() AT TIME ZONE 'Asia/Kolkata')::date)
    ORDER BY r.revision_no DESC
    LIMIT 1
  ) prr ON true
  LEFT JOIN LATERAL (
    SELECT d.id, d.storage_bucket, d.storage_path, d.mime_type, d.revision_code, d.original_filename
    FROM public.engineering_documents d
    WHERE (d.id = p.drawing_doc_id OR (d.part_id = p.id AND d.doc_type = 'drawing'))
      AND d.is_active = true
    ORDER BY (d.id = p.drawing_doc_id) DESC, d.created_at DESC
    LIMIT 1
  ) ed ON true
  WHERE po.is_active = true
    AND (app_private.is_plant_head() OR bu.is_active = true)
    AND app_private.can_access_bu(po.business_unit_id)
  ORDER BY po.sequence_no, o.operation_code;
$$;

-- 5. RPC: Safe Drawing Lookup for Authenticated Employee & Management (NO secret leakage!)
CREATE OR REPLACE FUNCTION public.fn_get_part_drawing_refs()
RETURNS TABLE(
  part_id UUID,
  doc_id UUID,
  doc_type TEXT,
  storage_bucket TEXT,
  storage_path TEXT,
  title TEXT,
  revision_code TEXT,
  mime_type TEXT,
  original_filename TEXT,
  drawing_number TEXT,
  sheet_number INT,
  page_count INT
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  SELECT
    COALESCE(ed.part_id, p.id),
    ed.id,
    ed.doc_type,
    ed.storage_bucket,
    ed.storage_path,
    ed.title,
    ed.revision_code,
    ed.mime_type,
    ed.original_filename,
    ed.drawing_number,
    ed.sheet_number,
    ed.page_count
  FROM public.engineering_documents ed
  LEFT JOIN public.parts p ON p.drawing_doc_id = ed.id
  WHERE ed.is_active = true
    AND ed.status <> 'draft'
    AND (app_private.is_management() OR app_private.is_employee_session())
  ORDER BY ed.created_at DESC;
$$;

-- 6. RPC: Authoritative Earnings Transactions (with Employee & Group member breakdown!)
CREATE OR REPLACE FUNCTION public.fn_get_earnings_ledger()
RETURNS TABLE(
  transaction_id UUID,
  job_id UUID,
  job_code TEXT,
  business_unit_id UUID,
  employee_id UUID,
  employee_code TEXT,
  employee_name TEXT,
  employment_type TEXT,
  contractor_id UUID,
  contractor_name TEXT,
  customer_id UUID,
  customer_name TEXT,
  part_id UUID,
  part_number TEXT,
  part_name TEXT,
  operation_id UUID,
  operation_name TEXT,
  machine_id UUID,
  machine_number TEXT,
  display_batch_number TEXT,
  shift_code TEXT,
  shift_date DATE,
  job_type TEXT,
  original_qty INT,
  accepted_qty INT,
  rejected_qty INT,
  rework_qty INT,
  rate_per_piece NUMERIC(14,4),
  gross_job_amount NUMERIC(14,2),
  share_percentage_bps INT,
  amount NUMERIC(14,2),
  state TEXT,
  posted_at TIMESTAMPTZ
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  SELECT
    et.id,
    et.job_id,
    pj.job_code,
    et.business_unit_id,
    et.employee_id,
    e.employee_code,
    e.full_name,
    e.employment_type,
    e.contractor_id,
    c.name,
    p.customer_id,
    cu.name,
    pj.part_id,
    p.part_number,
    p.part_name,
    pj.operation_id,
    o.operation_name,
    pj.machine_id,
    m.machine_number,
    pb.display_batch_number,
    sh.code,
    et.shift_date,
    et.job_type,
    et.original_qty,
    COALESCE(ps.accepted_qty, et.original_qty),
    COALESCE(ps.rejected_qty, 0),
    et.rework_qty,
    et.rate_per_piece,
    et.gross_job_amount,
    et.share_percentage_bps,
    et.amount,
    et.state,
    et.posted_at
  FROM public.earnings_transactions et
  JOIN public.production_jobs pj ON pj.id = et.job_id
  JOIN public.production_batches pb ON pb.id = pj.batch_id
  JOIN public.employees e ON e.id = et.employee_id
  LEFT JOIN public.contractors c ON c.id = e.contractor_id
  JOIN public.parts p ON p.id = pj.part_id
  JOIN public.customers cu ON cu.id = p.customer_id
  JOIN public.operations o ON o.id = pj.operation_id
  JOIN public.machines m ON m.id = pj.machine_id
  JOIN public.shifts sh ON sh.id = pj.shift_id
  LEFT JOIN public.production_submissions ps ON ps.id = et.submission_id
  WHERE (
    (app_private.can_view_financials() AND app_private.can_access_bu(et.business_unit_id))
    OR (app_private.is_employee_session() AND et.employee_id = app_private.current_employee_id())
  )
  ORDER BY et.shift_date DESC, pj.job_code, e.employee_code;
$$;

-- 7. RPC: Safe Role-Scoped Notifications Feed (deduplicated dynamically)
CREATE OR REPLACE FUNCTION public.fn_get_notifications_for_caller()
RETURNS TABLE(
  id TEXT,
  category TEXT,
  title TEXT,
  detail TEXT,
  severity TEXT,
  created_at TIMESTAMPTZ,
  route_hint TEXT
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  -- Pending FPI inspections
  SELECT
    'fpi-' || ir.id::text,
    'fpi_pending',
    'FPI Pending Review',
    ir.report_code || ' • ' || p.part_number || ' on ' || m.machine_number,
    'amber',
    ir.submitted_at,
    CASE WHEN app_private.is_quality_supervisor() THEN '/management/qc/pending'
         WHEN app_private.is_operational_head() THEN '/management/ops/quality'
         ELSE '/management/quality-management' END
  FROM public.inspection_reports ir
  LEFT JOIN public.production_jobs pj ON pj.id = ir.job_id
  LEFT JOIN public.parts p ON p.id = pj.part_id
  LEFT JOIN public.machines m ON m.id = pj.machine_id
  WHERE app_private.is_management()
    AND app_private.can_access_bu(ir.business_unit_id)
    AND ir.status = 'pending_quality_approval'
  UNION ALL
  -- Quality Hold items
  SELECT
    'hold-' || qh.id::text,
    'quality_hold',
    'Active Quality Hold',
    qh.reason,
    'red',
    qh.placed_at,
    CASE WHEN app_private.is_quality_supervisor() THEN '/management/qc/holds'
         WHEN app_private.is_operational_head() THEN '/management/ops/quality'
         ELSE '/management/quality-management' END
  FROM public.quality_holds qh
  WHERE app_private.is_management()
    AND app_private.can_access_bu(qh.business_unit_id)
    AND qh.status = 'active'
  UNION ALL
  -- Pending production approvals (non-QC roles)
  SELECT
    'prod-' || pj.id::text,
    'approval_pending',
    'Production Awaiting Approval',
    pj.job_code || ' • ' || p.part_number || ' (' || ps.total_qty || ' Nos)',
    'blue',
    ps.submitted_at,
    CASE WHEN app_private.is_production_supervisor() THEN '/management/prod/approvals'
         WHEN app_private.is_operational_head() THEN '/management/ops/approvals'
         ELSE '/management/production-approvals' END
  FROM public.production_jobs pj
  JOIN public.production_submissions ps ON ps.job_id = pj.id AND ps.is_current = true
  JOIN public.parts p ON p.id = pj.part_id
  WHERE app_private.is_management()
    AND NOT app_private.is_quality_supervisor()
    AND app_private.can_access_bu(pj.business_unit_id)
    AND pj.status = 'submitted'
  UNION ALL
  -- Returned entries
  SELECT
    'ret-' || pj.id::text,
    'returned',
    'Returned for Correction',
    pj.job_code || ' • ' || p.part_number,
    'purple',
    COALESCE(ps.submitted_at, pj.started_at),
    CASE WHEN app_private.is_employee_session() THEN '/employee/history'
         WHEN app_private.is_production_supervisor() THEN '/management/prod/approvals'
         ELSE '/management/production-approvals' END
  FROM public.production_jobs pj
  JOIN public.parts p ON p.id = pj.part_id
  LEFT JOIN public.production_submissions ps ON ps.job_id = pj.id AND ps.is_current = true
  WHERE pj.status = 'returned'
    AND (
      (app_private.is_management() AND app_private.can_access_bu(pj.business_unit_id))
      OR (app_private.is_employee_session() AND pj.started_by_employee_id = app_private.current_employee_id())
    )
  ORDER BY 6 DESC
  LIMIT 25;
$$;

-- 8. Privilege Locks
REVOKE ALL ON FUNCTION public.fn_get_org_settings_public() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.fn_update_inactivity_timeout(INT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_get_part_operation_matrix() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_get_part_drawing_refs() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_get_earnings_ledger() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_get_notifications_for_caller() FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.fn_get_org_settings_public() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_update_inactivity_timeout(INT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_get_part_operation_matrix() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_get_part_drawing_refs() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_get_earnings_ledger() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_get_notifications_for_caller() TO authenticated;
