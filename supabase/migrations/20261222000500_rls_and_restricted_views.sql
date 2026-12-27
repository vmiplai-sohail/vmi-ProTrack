-- =============================================================================
-- VMIPL ProTrack — Migration 005: Row Level Security, Restricted Views & Grants
-- Company: Vijaya Manohar Industries Pvt. Ltd.
-- Target: PostgreSQL 15+ (Supabase)
--
-- SECURITY MODEL SUMMARY:
-- 1. Deny-by-default: RLS enabled on ALL 51 public tables; zero policies for `anon`.
-- 2. app_private schema is revoked from PUBLIC, anon, authenticated (service_role only).
-- 3. Management users authenticate via Supabase Auth (auth.uid()).
-- 4. Employees authenticate via Edge Function `employee-pin-auth`, which validates
--    device credentials + active employee + PIN hash + lockout, creates an
--    app_private.employee_sessions row, and mints a short-lived JWT carrying:
--      { "app_role": "employee", "employee_id": "<uuid>", "device_id": "<uuid>",
--        "session_id": "<uuid>" }
--    Every RLS helper re-validates that session row is still open/unexpired and
--    that the bound device is still 'authorized' and employee is still active.
-- 5. Production Supervisors and Quality Supervisors NEVER receive financial fields
--    (rates, earnings, group %, labor costs, contractor amounts) via base tables
--    OR views. Base tables with financial columns restrict SELECT strictly to
--    Plant Head / Operational Head; other roles read through dedicated views.
-- =============================================================================

-- Ensure app_private stays sealed
REVOKE ALL ON SCHEMA app_private FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA app_private TO service_role;

-- -----------------------------------------------------------------------------
-- 1. Authorization Helper Functions (in sealed app_private schema)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app_private.jwt_claims()
RETURNS JSONB
LANGUAGE sql STABLE
AS $$
  SELECT COALESCE(NULLIF(current_setting('request.jwt.claims', true), ''), '{}')::jsonb;
$$;

CREATE OR REPLACE FUNCTION app_private.is_employee_session()
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM app_private.employee_sessions s
    JOIN public.employees e ON e.id = s.employee_id
    JOIN public.registered_devices d ON d.id = s.device_id
    WHERE (app_private.jwt_claims() ->> 'app_role') = 'employee'
      AND s.id = NULLIF(app_private.jwt_claims() ->> 'session_id', '')::uuid
      AND s.employee_id = NULLIF(app_private.jwt_claims() ->> 'employee_id', '')::uuid
      AND s.device_id = NULLIF(app_private.jwt_claims() ->> 'device_id', '')::uuid
      AND s.ended_at IS NULL
      AND s.expires_at > now()
      AND e.is_active = true
      AND d.status = 'authorized'
      AND d.revoked_at IS NULL
  );
$$;

CREATE OR REPLACE FUNCTION app_private.current_employee_id()
RETURNS UUID
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private
AS $$
  SELECT CASE
    WHEN app_private.is_employee_session()
      THEN NULLIF(app_private.jwt_claims() ->> 'employee_id', '')::uuid
    ELSE NULL
  END;
$$;

CREATE OR REPLACE FUNCTION app_private.current_device_id()
RETURNS UUID
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private
AS $$
  SELECT CASE
    WHEN app_private.is_employee_session()
      THEN NULLIF(app_private.jwt_claims() ->> 'device_id', '')::uuid
    ELSE NULL
  END;
$$;

CREATE OR REPLACE FUNCTION app_private.current_management_user_id()
RETURNS UUID
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private
AS $$
  SELECT mp.id
  FROM public.management_profiles mp
  WHERE mp.id = auth.uid()
    AND mp.is_active = true;
$$;

CREATE OR REPLACE FUNCTION app_private.current_role_codes()
RETURNS TEXT[]
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private
AS $$
  SELECT CASE
    WHEN app_private.is_employee_session() THEN ARRAY['employee']::TEXT[]
    WHEN app_private.current_management_user_id() IS NOT NULL THEN (
      SELECT COALESCE(ARRAY_AGG(DISTINCT r.code), ARRAY[]::TEXT[])
      FROM public.user_business_units ubu
      JOIN public.roles r ON r.id = ubu.role_id
      WHERE ubu.user_id = auth.uid()
        AND ubu.is_active = true
    )
    ELSE ARRAY[]::TEXT[]
  END;
$$;

CREATE OR REPLACE FUNCTION app_private.is_plant_head()
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private AS $$
  SELECT 'plant_head' = ANY(app_private.current_role_codes());
$$;

CREATE OR REPLACE FUNCTION app_private.is_operational_head()
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private AS $$
  SELECT 'operational_head' = ANY(app_private.current_role_codes());
$$;

CREATE OR REPLACE FUNCTION app_private.is_production_supervisor()
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private AS $$
  SELECT 'production_supervisor' = ANY(app_private.current_role_codes());
$$;

CREATE OR REPLACE FUNCTION app_private.is_quality_supervisor()
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private AS $$
  SELECT 'quality_supervisor' = ANY(app_private.current_role_codes());
$$;

CREATE OR REPLACE FUNCTION app_private.is_management()
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private AS $$
  SELECT app_private.current_management_user_id() IS NOT NULL
    AND array_length(app_private.current_role_codes(), 1) > 0;
$$;

CREATE OR REPLACE FUNCTION app_private.can_view_financials()
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private AS $$
  SELECT app_private.is_plant_head() OR app_private.is_operational_head();
$$;

CREATE OR REPLACE FUNCTION app_private.has_permission(p_code TEXT)
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.user_business_units ubu
    JOIN public.role_permissions rp ON rp.role_id = ubu.role_id
    JOIN public.permissions p ON p.id = rp.permission_id
    WHERE ubu.user_id = app_private.current_management_user_id()
      AND ubu.is_active = true
      AND p.code = p_code
  );
$$;

-- Returns authorized business unit UUIDs for the caller.
-- Plant Head sees ALL BUs (active + inactive for history).
-- Operational Head sees ALL ACTIVE BUs.
-- Production/Quality Supervisors see ONLY assigned BUs.
-- Employees see ONLY active assigned BUs (via effective-dated employee_business_units).
CREATE OR REPLACE FUNCTION app_private.current_authorized_bu_ids()
RETURNS SETOF UUID
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private
AS $$
  -- Plant Head: all BUs
  SELECT bu.id FROM public.business_units bu
  WHERE app_private.is_plant_head()
  UNION
  -- Operational Head: active BUs
  SELECT bu.id FROM public.business_units bu
  WHERE app_private.is_operational_head() AND bu.is_active = true
  UNION
  -- Supervisors (assigned BUs; NULL means all active BUs if explicitly granted)
  SELECT COALESCE(ubu.business_unit_id, bu.id)
  FROM public.user_business_units ubu
  JOIN public.roles r ON r.id = ubu.role_id
  LEFT JOIN public.business_units bu ON ubu.business_unit_id IS NULL AND bu.is_active = true
  WHERE ubu.user_id = app_private.current_management_user_id()
    AND ubu.is_active = true
    AND r.code IN ('production_supervisor', 'quality_supervisor')
    AND COALESCE(ubu.business_unit_id, bu.id) IS NOT NULL
  UNION
  -- Employee: active assigned BUs valid today (Asia/Kolkata)
  SELECT ebu.business_unit_id
  FROM public.employee_business_units ebu
  JOIN public.business_units bu ON bu.id = ebu.business_unit_id
  WHERE ebu.employee_id = app_private.current_employee_id()
    AND ebu.is_active = true
    AND bu.is_active = true
    AND ebu.effective_from <= (now() AT TIME ZONE 'Asia/Kolkata')::date
    AND (ebu.effective_until IS NULL OR ebu.effective_until >= (now() AT TIME ZONE 'Asia/Kolkata')::date);
$$;

CREATE OR REPLACE FUNCTION app_private.can_access_bu(p_bu_id UUID)
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private AS $$
  SELECT p_bu_id IN (SELECT app_private.current_authorized_bu_ids());
$$;

-- Helper: can an employee access a specific job (starter OR frozen group member)?
CREATE OR REPLACE FUNCTION app_private.employee_owns_job(p_job_id UUID)
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.production_jobs pj
    WHERE pj.id = p_job_id
      AND pj.started_by_employee_id = app_private.current_employee_id()
  ) OR EXISTS (
    SELECT 1 FROM public.production_job_members pjm
    WHERE pjm.job_id = p_job_id
      AND pjm.employee_id = app_private.current_employee_id()
  );
$$;

-- -----------------------------------------------------------------------------
-- 2. Enable RLS on EVERY Public Table (Deny-by-Default)
-- -----------------------------------------------------------------------------
ALTER TABLE public.organization_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.business_units ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.contractors ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.employees ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.employee_business_units ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.role_permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.management_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_business_units ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.registered_devices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.device_enrollments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.device_revocations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.engineering_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.parts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.part_revisions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.operations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.part_operations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.machines ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.machine_operations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.shifts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.piece_rates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.piece_rate_revisions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.production_groups ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.group_revisions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.group_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.measuring_instruments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rejection_reasons ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rework_reasons ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inspection_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inspection_template_revisions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inspection_parameters ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.machine_setups ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.production_batches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.production_jobs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.production_job_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.production_handovers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.production_submissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.production_approvals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.production_corrections ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rejection_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rework_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inspection_reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inspection_observations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inspection_approvals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.quality_holds ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.quality_dispositions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.earning_periods ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.earning_period_closures ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.earnings_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.earnings_adjustments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.excel_import_mappings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.excel_import_batches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.synchronization_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.synchronization_conflicts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.application_settings ENABLE ROW LEVEL SECURITY;

-- -----------------------------------------------------------------------------
-- 3. Baseline Table Grants (Revoke anon completely; tight grants to authenticated)
-- -----------------------------------------------------------------------------
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC, anon;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO authenticated;

-- Explicitly revoke direct SELECT on sensitive financial & group-% tables from
-- authenticated where needed, EXCEPT via RLS policies restricted strictly to
-- Plant Head / Operational Head (note: RLS still protects rows, AND we also
-- explicitly restrict policies below so Supervisor & QC always get 0 rows!).
-- For `production_jobs`, Supervisor/QC/Employee MUST read via restricted views
-- so `rate_per_piece_snapshot` is never leaked via direct PostgREST SELECT.
REVOKE SELECT ON public.production_jobs FROM authenticated;
REVOKE SELECT ON public.production_job_members FROM authenticated;
REVOKE SELECT ON public.piece_rates FROM authenticated;
REVOKE SELECT ON public.piece_rate_revisions FROM authenticated;
REVOKE SELECT ON public.group_revisions FROM authenticated;
REVOKE SELECT ON public.group_members FROM authenticated;
REVOKE SELECT ON public.earnings_transactions FROM authenticated;
REVOKE SELECT ON public.earnings_adjustments FROM authenticated;

-- Plant Head & Operational Head read financial tables via RLS-protected views
-- (or RPCs). Direct write grants on operational/financial tables are NOT given
-- to `authenticated` — ALL state mutations go through atomic SECURITY DEFINER RPCs!

-- -----------------------------------------------------------------------------
-- 4. RLS Policies — Organization, RBAC & Devices
-- -----------------------------------------------------------------------------
CREATE POLICY org_settings_select ON public.organization_settings
  FOR SELECT TO authenticated
  USING (app_private.is_management() OR app_private.is_employee_session());
CREATE POLICY org_settings_admin ON public.organization_settings
  FOR ALL TO authenticated
  USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY bu_select ON public.business_units
  FOR SELECT TO authenticated
  USING (app_private.is_plant_head() OR id IN (SELECT app_private.current_authorized_bu_ids()));
CREATE POLICY bu_admin_write ON public.business_units
  FOR INSERT TO authenticated WITH CHECK (app_private.is_plant_head());
CREATE POLICY bu_admin_update ON public.business_units
  FOR UPDATE TO authenticated USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

-- Contractors (financial-adjacent master: Plant Head & Ops Head only; NO supervisor/QC/employee)
CREATE POLICY contractors_select ON public.contractors
  FOR SELECT TO authenticated
  USING (app_private.can_view_financials());
CREATE POLICY contractors_admin ON public.contractors
  FOR ALL TO authenticated
  USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

-- Employees: Plant Head all, Ops Head/Supervisors within BU, Employee own row only
CREATE POLICY employees_select ON public.employees
  FOR SELECT TO authenticated
  USING (
    app_private.is_plant_head()
    OR (app_private.is_management() AND app_private.can_access_bu(default_bu_id))
    OR (app_private.is_employee_session() AND id = app_private.current_employee_id())
  );
CREATE POLICY employees_admin ON public.employees
  FOR ALL TO authenticated
  USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY ebu_select ON public.employee_business_units
  FOR SELECT TO authenticated
  USING (
    app_private.is_plant_head()
    OR (app_private.is_management() AND app_private.can_access_bu(business_unit_id))
    OR (app_private.is_employee_session() AND employee_id = app_private.current_employee_id())
  );
CREATE POLICY ebu_admin ON public.employee_business_units
  FOR ALL TO authenticated
  USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY roles_select ON public.roles
  FOR SELECT TO authenticated USING (app_private.is_management());
CREATE POLICY permissions_select ON public.permissions
  FOR SELECT TO authenticated USING (app_private.is_plant_head() OR app_private.is_operational_head());
CREATE POLICY role_permissions_select ON public.role_permissions
  FOR SELECT TO authenticated USING (app_private.is_plant_head() OR app_private.is_operational_head());

CREATE POLICY mgmt_profiles_select ON public.management_profiles
  FOR SELECT TO authenticated
  USING (app_private.is_plant_head() OR id = app_private.current_management_user_id());
CREATE POLICY mgmt_profiles_admin ON public.management_profiles
  FOR ALL TO authenticated
  USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY ubu_select ON public.user_business_units
  FOR SELECT TO authenticated
  USING (app_private.is_plant_head() OR user_id = app_private.current_management_user_id());
CREATE POLICY ubu_admin ON public.user_business_units
  FOR ALL TO authenticated
  USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

-- Registered Devices & Enrollments (Plant Head manages; Ops Head read-only; Employee sees own bound device)
CREATE POLICY devices_select ON public.registered_devices
  FOR SELECT TO authenticated
  USING (
    app_private.is_plant_head()
    OR app_private.is_operational_head()
    OR (app_private.is_employee_session() AND id = app_private.current_device_id())
  );
CREATE POLICY devices_admin ON public.registered_devices
  FOR ALL TO authenticated
  USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY enrollments_admin ON public.device_enrollments
  FOR ALL TO authenticated
  USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY revocations_select ON public.device_revocations
  FOR SELECT TO authenticated
  USING (app_private.is_plant_head() OR app_private.is_operational_head());
CREATE POLICY revocations_admin ON public.device_revocations
  FOR INSERT TO authenticated WITH CHECK (app_private.is_plant_head());

-- -----------------------------------------------------------------------------
-- 5. RLS Policies — Manufacturing Masters (Non-Financial Readable by Scope)
-- -----------------------------------------------------------------------------
CREATE POLICY customers_select ON public.customers
  FOR SELECT TO authenticated
  USING (app_private.is_management() OR app_private.is_employee_session());
CREATE POLICY customers_admin ON public.customers
  FOR ALL TO authenticated
  USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY docs_select ON public.engineering_documents
  FOR SELECT TO authenticated
  USING (app_private.is_management() OR app_private.is_employee_session());
CREATE POLICY docs_admin ON public.engineering_documents
  FOR ALL TO authenticated
  USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY parts_select ON public.parts
  FOR SELECT TO authenticated
  USING (app_private.is_management() OR app_private.is_employee_session());
CREATE POLICY parts_admin ON public.parts
  FOR ALL TO authenticated
  USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY part_revs_select ON public.part_revisions
  FOR SELECT TO authenticated
  USING (app_private.is_management() OR app_private.is_employee_session());
CREATE POLICY part_revs_admin ON public.part_revisions
  FOR ALL TO authenticated
  USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY ops_select ON public.operations
  FOR SELECT TO authenticated
  USING (app_private.can_access_bu(business_unit_id));
CREATE POLICY ops_admin ON public.operations
  FOR ALL TO authenticated
  USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY part_ops_select ON public.part_operations
  FOR SELECT TO authenticated
  USING (app_private.can_access_bu(business_unit_id));
CREATE POLICY part_ops_admin ON public.part_operations
  FOR ALL TO authenticated
  USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY machines_select ON public.machines
  FOR SELECT TO authenticated
  USING (app_private.can_access_bu(business_unit_id));
CREATE POLICY machines_admin ON public.machines
  FOR ALL TO authenticated
  USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY machine_ops_select ON public.machine_operations
  FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.machines m WHERE m.id = machine_id AND app_private.can_access_bu(m.business_unit_id)));
CREATE POLICY machine_ops_admin ON public.machine_operations
  FOR ALL TO authenticated
  USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY shifts_select ON public.shifts
  FOR SELECT TO authenticated
  USING (app_private.is_management() OR app_private.is_employee_session());
CREATE POLICY shifts_admin ON public.shifts
  FOR ALL TO authenticated
  USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

-- Financial Master Policies (strictly Plant Head / Operational Head read; Plant Head write)
CREATE POLICY piece_rates_select ON public.piece_rates
  FOR SELECT TO authenticated USING (app_private.can_view_financials());
CREATE POLICY piece_rates_admin ON public.piece_rates
  FOR ALL TO authenticated USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY piece_rate_revs_select ON public.piece_rate_revisions
  FOR SELECT TO authenticated USING (app_private.can_view_financials());
CREATE POLICY piece_rate_revs_admin ON public.piece_rate_revisions
  FOR ALL TO authenticated USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY groups_select ON public.production_groups
  FOR SELECT TO authenticated
  USING (
    app_private.is_plant_head()
    OR (app_private.is_operational_head() AND app_private.can_access_bu(business_unit_id))
  );
CREATE POLICY groups_admin ON public.production_groups
  FOR ALL TO authenticated USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY group_revs_select ON public.group_revisions
  FOR SELECT TO authenticated USING (app_private.can_view_financials());
CREATE POLICY group_revs_admin ON public.group_revisions
  FOR ALL TO authenticated USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY group_members_select ON public.group_members
  FOR SELECT TO authenticated USING (app_private.can_view_financials());
CREATE POLICY group_members_admin ON public.group_members
  FOR ALL TO authenticated USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

-- Quality Masters
CREATE POLICY instruments_select ON public.measuring_instruments
  FOR SELECT TO authenticated
  USING (app_private.is_management() OR app_private.is_employee_session());
CREATE POLICY instruments_admin ON public.measuring_instruments
  FOR ALL TO authenticated USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY rej_reasons_select ON public.rejection_reasons
  FOR SELECT TO authenticated
  USING (business_unit_id IS NULL OR app_private.can_access_bu(business_unit_id));
CREATE POLICY rej_reasons_admin ON public.rejection_reasons
  FOR ALL TO authenticated USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY rew_reasons_select ON public.rework_reasons
  FOR SELECT TO authenticated
  USING (business_unit_id IS NULL OR app_private.can_access_bu(business_unit_id));
CREATE POLICY rew_reasons_admin ON public.rework_reasons
  FOR ALL TO authenticated USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY fpi_tpl_select ON public.inspection_templates
  FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.part_operations po WHERE po.id = part_operation_id AND app_private.can_access_bu(po.business_unit_id)));
CREATE POLICY fpi_tpl_admin ON public.inspection_templates
  FOR ALL TO authenticated USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY fpi_tpl_rev_select ON public.inspection_template_revisions
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.inspection_templates t
    JOIN public.part_operations po ON po.id = t.part_operation_id
    WHERE t.id = template_id AND app_private.can_access_bu(po.business_unit_id)
  ));
CREATE POLICY fpi_tpl_rev_admin ON public.inspection_template_revisions
  FOR ALL TO authenticated USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY fpi_params_select ON public.inspection_parameters
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.inspection_template_revisions r
    JOIN public.inspection_templates t ON t.id = r.template_id
    JOIN public.part_operations po ON po.id = t.part_operation_id
    WHERE r.id = template_revision_id AND app_private.can_access_bu(po.business_unit_id)
  ));
CREATE POLICY fpi_params_admin ON public.inspection_parameters
  FOR ALL TO authenticated USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

-- -----------------------------------------------------------------------------
-- 6. RLS Policies — Batches, Production & Quality Records
-- -----------------------------------------------------------------------------
CREATE POLICY setups_select ON public.machine_setups
  FOR SELECT TO authenticated
  USING (app_private.can_access_bu(business_unit_id));

CREATE POLICY batches_select ON public.production_batches
  FOR SELECT TO authenticated
  USING (app_private.can_access_bu(business_unit_id));

-- NOTE: production_jobs & production_job_members have direct SELECT revoked
-- from `authenticated`. Even if re-granted in future, RLS denies Sup/QC rows.
CREATE POLICY prod_jobs_financial_mgmt ON public.production_jobs
  FOR SELECT TO authenticated
  USING (app_private.can_view_financials() AND app_private.can_access_bu(business_unit_id));

CREATE POLICY prod_job_members_financial_mgmt ON public.production_job_members
  FOR SELECT TO authenticated
  USING (app_private.can_view_financials());

CREATE POLICY handovers_select ON public.production_handovers
  FOR SELECT TO authenticated
  USING (app_private.is_management() AND EXISTS (
    SELECT 1 FROM public.production_jobs pj
    WHERE pj.id = job_id AND app_private.can_access_bu(pj.business_unit_id)
  ));

CREATE POLICY submissions_select ON public.production_submissions
  FOR SELECT TO authenticated
  USING (
    (app_private.is_management() AND EXISTS (
      SELECT 1 FROM public.production_jobs pj
      WHERE pj.id = job_id AND app_private.can_access_bu(pj.business_unit_id)
    ))
    OR (app_private.is_employee_session() AND app_private.employee_owns_job(job_id))
  );

CREATE POLICY prod_approvals_select ON public.production_approvals
  FOR SELECT TO authenticated
  USING (
    (app_private.is_management() AND EXISTS (
      SELECT 1 FROM public.production_submissions ps
      JOIN public.production_jobs pj ON pj.id = ps.job_id
      WHERE ps.id = submission_id AND app_private.can_access_bu(pj.business_unit_id)
    ))
    OR (app_private.is_employee_session() AND EXISTS (
      SELECT 1 FROM public.production_submissions ps
      WHERE ps.id = submission_id AND app_private.employee_owns_job(ps.job_id)
    ))
  );

CREATE POLICY corrections_select ON public.production_corrections
  FOR SELECT TO authenticated
  USING (app_private.is_management() AND EXISTS (
    SELECT 1 FROM public.production_submissions ps
    JOIN public.production_jobs pj ON pj.id = ps.job_id
    WHERE ps.id = original_submission_id AND app_private.can_access_bu(pj.business_unit_id)
  ));

CREATE POLICY rej_records_select ON public.rejection_records
  FOR SELECT TO authenticated
  USING (
    (app_private.is_management() AND EXISTS (
      SELECT 1 FROM public.production_submissions ps
      JOIN public.production_jobs pj ON pj.id = ps.job_id
      WHERE ps.id = submission_id AND app_private.can_access_bu(pj.business_unit_id)
    ))
    OR (app_private.is_employee_session() AND EXISTS (
      SELECT 1 FROM public.production_submissions ps
      WHERE ps.id = submission_id AND app_private.employee_owns_job(ps.job_id)
    ))
  );

CREATE POLICY rew_records_select ON public.rework_records
  FOR SELECT TO authenticated
  USING (
    (app_private.is_management() AND EXISTS (
      SELECT 1 FROM public.production_submissions ps
      JOIN public.production_jobs pj ON pj.id = ps.job_id
      WHERE ps.id = submission_id AND app_private.can_access_bu(pj.business_unit_id)
    ))
    OR (app_private.is_employee_session() AND EXISTS (
      SELECT 1 FROM public.production_submissions ps
      WHERE ps.id = submission_id AND app_private.employee_owns_job(ps.job_id)
    ))
  );

-- Quality Inspection Records
CREATE POLICY insp_reports_select ON public.inspection_reports
  FOR SELECT TO authenticated
  USING (
    (app_private.is_management() AND app_private.can_access_bu(business_unit_id))
    OR (app_private.is_employee_session()
        AND (submitted_by_employee_id = app_private.current_employee_id()
             OR (job_id IS NOT NULL AND app_private.employee_owns_job(job_id))))
  );

CREATE POLICY insp_obs_select ON public.inspection_observations
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.inspection_reports ir
    WHERE ir.id = inspection_report_id
      AND (
        (app_private.is_management() AND app_private.can_access_bu(ir.business_unit_id))
        OR (app_private.is_employee_session()
            AND (ir.submitted_by_employee_id = app_private.current_employee_id()
                 OR (ir.job_id IS NOT NULL AND app_private.employee_owns_job(ir.job_id))))
      )
  ));

CREATE POLICY insp_approvals_select ON public.inspection_approvals
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.inspection_reports ir
    WHERE ir.id = inspection_report_id
      AND (
        (app_private.is_management() AND app_private.can_access_bu(ir.business_unit_id))
        OR (app_private.is_employee_session()
            AND (ir.submitted_by_employee_id = app_private.current_employee_id()
                 OR (ir.job_id IS NOT NULL AND app_private.employee_owns_job(ir.job_id))))
      )
  ));

CREATE POLICY qholds_select ON public.quality_holds
  FOR SELECT TO authenticated
  USING (app_private.can_access_bu(business_unit_id));

CREATE POLICY qdisp_select ON public.quality_dispositions
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.quality_holds qh
    WHERE qh.id = quality_hold_id AND app_private.can_access_bu(qh.business_unit_id)
  ));

-- -----------------------------------------------------------------------------
-- 7. RLS Policies — Financial, Audit & System Tables
-- -----------------------------------------------------------------------------
CREATE POLICY periods_select ON public.earning_periods
  FOR SELECT TO authenticated USING (app_private.can_view_financials());
CREATE POLICY period_closures_select ON public.earning_period_closures
  FOR SELECT TO authenticated USING (app_private.is_plant_head());

CREATE POLICY earnings_tx_select ON public.earnings_transactions
  FOR SELECT TO authenticated
  USING (
    app_private.can_view_financials()
    OR (app_private.is_employee_session() AND employee_id = app_private.current_employee_id())
  );

CREATE POLICY earnings_adj_select ON public.earnings_adjustments
  FOR SELECT TO authenticated
  USING (
    app_private.can_view_financials()
    OR (app_private.is_employee_session() AND employee_id = app_private.current_employee_id())
  );

CREATE POLICY notifications_select ON public.notifications
  FOR SELECT TO authenticated
  USING (
    app_private.is_plant_head()
    OR recipient_user_id = app_private.current_management_user_id()
    OR (recipient_role = ANY(app_private.current_role_codes())
        AND (business_unit_id IS NULL OR app_private.can_access_bu(business_unit_id)))
  );

-- Audit logs: Plant Head read-only (NO UPDATE / DELETE policies anywhere + trigger blocks!)
CREATE POLICY audit_select ON public.audit_events
  FOR SELECT TO authenticated USING (app_private.is_plant_head());

CREATE POLICY import_mappings_admin ON public.excel_import_mappings
  FOR ALL TO authenticated USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());
CREATE POLICY import_batches_admin ON public.excel_import_batches
  FOR ALL TO authenticated USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

CREATE POLICY sync_events_admin ON public.synchronization_events
  FOR SELECT TO authenticated USING (app_private.is_plant_head() OR app_private.is_operational_head());
CREATE POLICY sync_conflicts_admin ON public.synchronization_conflicts
  FOR SELECT TO authenticated USING (app_private.is_plant_head() OR app_private.is_operational_head());

CREATE POLICY app_settings_select ON public.application_settings
  FOR SELECT TO authenticated USING (app_private.is_management());
CREATE POLICY app_settings_admin ON public.application_settings
  FOR ALL TO authenticated USING (app_private.is_plant_head()) WITH CHECK (app_private.is_plant_head());

-- -----------------------------------------------------------------------------
-- 8. Six Restricted Role-Specific Views (STRICT ZERO FINANCIAL LEAKAGE!)
-- Views are owned by migration role and internally enforce role + BU + employee
-- filters so base financial tables stay revoked from `authenticated`.
-- -----------------------------------------------------------------------------

-- 8.1 Production Supervisor View — ZERO financial fields (no rate, no earnings, no group %)
CREATE OR REPLACE VIEW public.v_supervisor_production_jobs AS
SELECT
  pj.id AS job_id,
  pj.job_code,
  pj.business_unit_id,
  bu.name AS business_unit_name,
  pb.id AS batch_id,
  pb.display_batch_number,
  pb.inspection_status AS fpi_status,
  pb.status AS batch_status,
  m.id AS machine_id,
  m.machine_number,
  p.id AS part_id,
  p.part_number,
  p.part_name,
  o.id AS operation_id,
  o.operation_code,
  o.operation_name,
  sh.code AS shift_code,
  pj.shift_date,
  pj.job_type,
  pj.started_by_employee_id,
  e.employee_code AS starter_employee_code,
  e.full_name AS starter_employee_name,
  (SELECT COUNT(*) FROM public.production_job_members pjm WHERE pjm.job_id = pj.id) AS group_member_count,
  pj.started_at,
  pj.ended_at,
  pj.status AS job_status,
  ps.id AS current_submission_id,
  ps.submission_version,
  ps.total_qty,
  ps.accepted_qty,
  ps.rejected_qty,
  ps.rework_qty,
  ps.remarks AS submission_remarks,
  ps.exception_flags,
  ps.submitted_at,
  pa.decision AS approval_decision,
  pa.remarks AS approval_remarks,
  pa.decided_at AS approval_decided_at
FROM public.production_jobs pj
JOIN public.business_units bu ON bu.id = pj.business_unit_id
JOIN public.production_batches pb ON pb.id = pj.batch_id
JOIN public.machines m ON m.id = pj.machine_id
JOIN public.parts p ON p.id = pj.part_id
JOIN public.operations o ON o.id = pj.operation_id
JOIN public.shifts sh ON sh.id = pj.shift_id
JOIN public.employees e ON e.id = pj.started_by_employee_id
LEFT JOIN public.production_submissions ps ON ps.job_id = pj.id AND ps.is_current = true
LEFT JOIN public.production_approvals pa ON pa.submission_id = ps.id
WHERE (app_private.is_production_supervisor() OR app_private.is_operational_head() OR app_private.is_plant_head())
  AND app_private.can_access_bu(pj.business_unit_id);

-- 8.2 Quality Supervisor Inspection Queue View — ZERO financial fields
CREATE OR REPLACE VIEW public.v_quality_inspection_queue AS
SELECT
  ir.id AS inspection_report_id,
  ir.report_code,
  ir.business_unit_id,
  bu.name AS business_unit_name,
  ir.batch_id,
  pb.display_batch_number,
  ir.setup_id,
  ir.job_id,
  ir.attempt_no,
  ir.previous_attempt_id,
  ir.status AS inspection_status,
  ir.has_mandatory_ng,
  ir.is_complete,
  ir.submitted_at,
  m.machine_number,
  p.part_number,
  p.part_name,
  pb.drawing_revision,
  o.operation_code,
  o.operation_name,
  e.employee_code AS submitted_by_code,
  e.full_name AS submitted_by_name,
  EXTRACT(EPOCH FROM (now() - ir.submitted_at))::INT / 60 AS waiting_minutes,
  ia.decision AS quality_decision,
  ia.remarks AS quality_remarks,
  ia.decided_at AS quality_decided_at,
  qh.id AS active_hold_id,
  qh.affected_qty AS hold_affected_qty,
  qh.reason AS hold_reason
FROM public.inspection_reports ir
JOIN public.business_units bu ON bu.id = ir.business_unit_id
JOIN public.production_batches pb ON pb.id = ir.batch_id
JOIN public.machine_setups ms ON ms.id = ir.setup_id
JOIN public.machines m ON m.id = ms.machine_id
JOIN public.parts p ON p.id = ms.part_id
JOIN public.operations o ON o.id = ms.operation_id
JOIN public.employees e ON e.id = ir.submitted_by_employee_id
LEFT JOIN public.inspection_approvals ia ON ia.inspection_report_id = ir.id
LEFT JOIN public.quality_holds qh ON qh.inspection_report_id = ir.id AND qh.status = 'active'
WHERE (app_private.is_quality_supervisor() OR app_private.is_operational_head() OR app_private.is_plant_head())
  AND app_private.can_access_bu(ir.business_unit_id);

-- 8.3 Employee Own Production View (only caller's individual or group-member jobs)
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
  COALESCE(pjm.percentage_bps_snapshot, 10000) AS my_share_bps,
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
LEFT JOIN public.production_submissions ps ON ps.job_id = pj.id AND ps.is_current = true
LEFT JOIN public.production_approvals pa ON pa.submission_id = ps.id
WHERE app_private.is_employee_session()
  AND (pj.started_by_employee_id = app_private.current_employee_id()
       OR pjm.employee_id IS NOT NULL);

-- 8.4 Employee Own Earnings View (NEVER reveals another employee's financial share)
CREATE OR REPLACE VIEW public.v_employee_own_earnings AS
SELECT
  et.id AS transaction_id,
  et.job_id,
  pj.job_code,
  pb.display_batch_number,
  et.shift_date,
  et.business_unit_id,
  bu.name AS business_unit_name,
  m.machine_number,
  p.part_number,
  o.operation_name,
  et.job_type,
  et.original_qty,
  et.rework_qty,
  et.rework_amount,
  et.rate_per_piece,
  et.share_percentage_bps,
  et.amount AS my_earnings_amount,
  et.state,
  et.posted_at
FROM public.earnings_transactions et
JOIN public.production_jobs pj ON pj.id = et.job_id
JOIN public.production_batches pb ON pb.id = pj.batch_id
JOIN public.business_units bu ON bu.id = et.business_unit_id
JOIN public.machines m ON m.id = pj.machine_id
JOIN public.parts p ON p.id = pj.part_id
JOIN public.operations o ON o.id = pj.operation_id
WHERE app_private.is_employee_session()
  AND et.employee_id = app_private.current_employee_id();

-- 8.5 Operational Financial Summary View (Plant Head & Operational Head ONLY)
-- Strictly separates Approved, Pending Approval, Quality Hold, Combined Pending+Hold, Returned, Adjusted!
CREATE OR REPLACE VIEW public.v_operational_financial_summary AS
SELECT
  et.business_unit_id,
  bu.name AS business_unit_name,
  et.shift_date,
  et.earning_period_id,
  COALESCE(SUM(et.amount) FILTER (WHERE et.state IN ('approved', 'period_locked')), 0.00)::NUMERIC(14,2) AS approved_amount,
  COALESCE(SUM(et.amount) FILTER (WHERE et.state IN ('pending_quality_approval', 'pending_production_approval', 'pending_both_approvals')), 0.00)::NUMERIC(14,2) AS pending_approval_amount,
  COALESCE(SUM(et.amount) FILTER (WHERE et.state = 'quality_hold'), 0.00)::NUMERIC(14,2) AS quality_hold_amount,
  COALESCE(SUM(et.amount) FILTER (WHERE et.state IN ('pending_quality_approval', 'pending_production_approval', 'pending_both_approvals', 'quality_hold')), 0.00)::NUMERIC(14,2) AS combined_pending_and_hold_amount,
  COALESCE(SUM(et.amount) FILTER (WHERE et.state = 'returned_for_correction'), 0.00)::NUMERIC(14,2) AS returned_amount,
  COUNT(*) FILTER (WHERE et.state = 'returned_for_correction') AS returned_count,
  COALESCE(SUM(et.amount) FILTER (WHERE et.state = 'adjusted'), 0.00)::NUMERIC(14,2) AS adjusted_amount
FROM public.earnings_transactions et
JOIN public.business_units bu ON bu.id = et.business_unit_id
WHERE app_private.can_view_financials()
  AND app_private.can_access_bu(et.business_unit_id)
GROUP BY et.business_unit_id, bu.name, et.shift_date, et.earning_period_id;

-- 8.6 Plant Head Dashboard Summary View (Plant Head ONLY)
CREATE OR REPLACE VIEW public.v_plant_head_dashboard AS
SELECT
  bu.id AS business_unit_id,
  bu.name AS business_unit_name,
  bu.is_active,
  (SELECT COUNT(DISTINCT m.id) FROM public.machines m WHERE m.business_unit_id = bu.id AND m.is_active) AS total_machines,
  (SELECT COUNT(DISTINCT pj.machine_id) FROM public.production_jobs pj WHERE pj.business_unit_id = bu.id AND pj.status IN ('active', 'on_hold')) AS active_machines,
  (SELECT COUNT(*) FROM public.production_jobs pj WHERE pj.business_unit_id = bu.id AND pj.status IN ('active', 'on_hold')) AS active_jobs,
  -- Unique active workers counts individual starters + all group members distinctly!
  (SELECT COUNT(DISTINCT w.emp_id) FROM (
      SELECT pj.started_by_employee_id AS emp_id
      FROM public.production_jobs pj
      WHERE pj.business_unit_id = bu.id AND pj.status IN ('active', 'on_hold') AND pj.job_type = 'individual'
      UNION
      SELECT pjm.employee_id AS emp_id
      FROM public.production_jobs pj
      JOIN public.production_job_members pjm ON pjm.job_id = pj.id
      WHERE pj.business_unit_id = bu.id AND pj.status IN ('active', 'on_hold') AND pj.job_type = 'group'
  ) w) AS unique_active_workers,
  (SELECT COUNT(*) FROM public.inspection_reports ir WHERE ir.business_unit_id = bu.id AND ir.status IN ('pending_quality_approval', 'reinspection_required')) AS pending_fpi_count,
  (SELECT COUNT(*) FROM public.production_jobs pj WHERE pj.business_unit_id = bu.id AND pj.status = 'submitted') AS pending_prod_approvals,
  (SELECT COUNT(*) FROM public.quality_holds qh WHERE qh.business_unit_id = bu.id AND qh.status = 'active') AS active_quality_holds,
  COALESCE((SELECT SUM(et.amount) FROM public.earnings_transactions et WHERE et.business_unit_id = bu.id AND et.state IN ('approved', 'period_locked')), 0.00)::NUMERIC(14,2) AS cumulative_approved_earnings,
  COALESCE((SELECT SUM(et.amount) FROM public.earnings_transactions et WHERE et.business_unit_id = bu.id AND et.state IN ('pending_quality_approval', 'pending_production_approval', 'pending_both_approvals')), 0.00)::NUMERIC(14,2) AS pending_approval_earnings,
  COALESCE((SELECT SUM(et.amount) FROM public.earnings_transactions et WHERE et.business_unit_id = bu.id AND et.state = 'quality_hold'), 0.00)::NUMERIC(14,2) AS quality_hold_earnings,
  COALESCE((SELECT SUM(et.amount) FROM public.earnings_transactions et WHERE et.business_unit_id = bu.id AND et.state = 'returned_for_correction'), 0.00)::NUMERIC(14,2) AS returned_earnings,
  (SELECT COUNT(*) FROM public.registered_devices rd WHERE rd.business_unit_id = bu.id AND rd.status = 'authorized') AS authorized_devices
FROM public.business_units bu
WHERE app_private.is_plant_head();

-- Explicit view grants (revoked from PUBLIC/anon)
REVOKE ALL ON public.v_supervisor_production_jobs FROM PUBLIC, anon;
REVOKE ALL ON public.v_quality_inspection_queue FROM PUBLIC, anon;
REVOKE ALL ON public.v_employee_own_production FROM PUBLIC, anon;
REVOKE ALL ON public.v_employee_own_earnings FROM PUBLIC, anon;
REVOKE ALL ON public.v_operational_financial_summary FROM PUBLIC, anon;
REVOKE ALL ON public.v_plant_head_dashboard FROM PUBLIC, anon;

GRANT SELECT ON public.v_supervisor_production_jobs TO authenticated;
GRANT SELECT ON public.v_quality_inspection_queue TO authenticated;
GRANT SELECT ON public.v_employee_own_production TO authenticated;
GRANT SELECT ON public.v_employee_own_earnings TO authenticated;
GRANT SELECT ON public.v_operational_financial_summary TO authenticated;
GRANT SELECT ON public.v_plant_head_dashboard TO authenticated;

-- -----------------------------------------------------------------------------
-- 9. Private Storage Buckets Policies (Drawings & SOPs ONLY — ZERO photo buckets)
-- -----------------------------------------------------------------------------
DROP POLICY IF EXISTS eng_docs_read ON storage.objects;
CREATE POLICY eng_docs_read ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id IN ('engineering-drawings', 'sop-documents')
    AND (app_private.is_management() OR app_private.is_employee_session())
  );

DROP POLICY IF EXISTS eng_docs_write ON storage.objects;
CREATE POLICY eng_docs_write ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id IN ('engineering-drawings', 'sop-documents')
    AND app_private.is_plant_head()
  );

DROP POLICY IF EXISTS eng_docs_delete ON storage.objects;
CREATE POLICY eng_docs_delete ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id IN ('engineering-drawings', 'sop-documents')
    AND app_private.is_plant_head()
  );
