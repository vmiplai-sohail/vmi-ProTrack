-- =============================================================================
-- VMIPL ProTrack — Migration 012: Stage 3 Master Data Management, Drawings,
-- Interactive Balloons, Readiness, Excel Import Staging & Atomic Master RPCs
--
-- Forward-only, additive, zero destructive operations.
-- Preserves all 15 baseline demonstration jobs, 5 exact business units,
-- RLS financial isolation, and existing migrations 001–011.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Update Private Engineering Drawing Bucket MIME Types (NO photography!)
-- -----------------------------------------------------------------------------
UPDATE storage.buckets
SET
  allowed_mime_types = ARRAY[
    'application/pdf',
    'image/png',
    'image/jpeg',
    'image/webp',
    'image/vnd.dwg',
    'image/dxf'
  ],
  file_size_limit = 26214400 -- 25 MB for high-resolution engineering drawings
WHERE id = 'engineering-drawings';

-- Keep engineering-drawings and sop-documents strictly PRIVATE
UPDATE storage.buckets
SET public = false
WHERE id IN ('engineering-drawings', 'sop-documents');

-- -----------------------------------------------------------------------------
-- 2. Additive Columns on Existing Master & Import Tables
-- -----------------------------------------------------------------------------
ALTER TABLE public.business_units
  ADD COLUMN IF NOT EXISTS remarks TEXT;

ALTER TABLE public.contractors
  ADD COLUMN IF NOT EXISTS email TEXT,
  ADD COLUMN IF NOT EXISTS remarks TEXT;

ALTER TABLE public.customers
  ADD COLUMN IF NOT EXISTS remarks TEXT;

ALTER TABLE public.parts
  ADD COLUMN IF NOT EXISTS remarks TEXT;

ALTER TABLE public.engineering_documents
  ADD COLUMN IF NOT EXISTS doc_code TEXT,
  ADD COLUMN IF NOT EXISTS customer_id UUID REFERENCES public.customers(id) ON DELETE RESTRICT,
  ADD COLUMN IF NOT EXISTS part_id UUID REFERENCES public.parts(id) ON DELETE RESTRICT,
  ADD COLUMN IF NOT EXISTS operation_id UUID REFERENCES public.operations(id) ON DELETE RESTRICT,
  ADD COLUMN IF NOT EXISTS drawing_number TEXT,
  ADD COLUMN IF NOT EXISTS sheet_number INT NOT NULL DEFAULT 1,
  ADD COLUMN IF NOT EXISTS page_count INT NOT NULL DEFAULT 1,
  ADD COLUMN IF NOT EXISTS effective_from DATE,
  ADD COLUMN IF NOT EXISTS original_filename TEXT,
  ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'active'
    CHECK (status IN ('draft', 'active', 'superseded', 'archived')),
  ADD COLUMN IF NOT EXISTS remarks TEXT;

CREATE INDEX IF NOT EXISTS idx_eng_docs_part ON public.engineering_documents(part_id, is_active);
CREATE INDEX IF NOT EXISTS idx_eng_docs_drg_rev ON public.engineering_documents(drawing_number, revision_code);

ALTER TABLE public.part_operations
  ADD COLUMN IF NOT EXISTS effective_from DATE,
  ADD COLUMN IF NOT EXISTS effective_until DATE,
  ADD COLUMN IF NOT EXISTS fpi_template_id UUID REFERENCES public.inspection_templates(id) ON DELETE SET NULL;

ALTER TABLE public.measuring_instruments
  ADD COLUMN IF NOT EXISTS instrument_type TEXT,
  ADD COLUMN IF NOT EXISTS measuring_range TEXT,
  ADD COLUMN IF NOT EXISTS least_count TEXT,
  ADD COLUMN IF NOT EXISTS unit TEXT;

ALTER TABLE public.rejection_reasons
  ADD COLUMN IF NOT EXISTS operation_id UUID REFERENCES public.operations(id) ON DELETE SET NULL;

ALTER TABLE public.rework_reasons
  ADD COLUMN IF NOT EXISTS operation_id UUID REFERENCES public.operations(id) ON DELETE SET NULL;

ALTER TABLE public.inspection_templates
  ADD COLUMN IF NOT EXISTS description TEXT;

ALTER TABLE public.inspection_template_revisions
  ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'published'
    CHECK (status IN ('draft', 'published', 'superseded')),
  ADD COLUMN IF NOT EXISTS published_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS published_by UUID REFERENCES public.management_profiles(id);

ALTER TABLE public.inspection_parameters
  ADD COLUMN IF NOT EXISTS sequence_no INT NOT NULL DEFAULT 10,
  ADD COLUMN IF NOT EXISTS min_limit NUMERIC(14, 4),
  ADD COLUMN IF NOT EXISTS max_limit NUMERIC(14, 4),
  ADD COLUMN IF NOT EXISTS tolerance_mode TEXT NOT NULL DEFAULT 'bilateral'
    CHECK (tolerance_mode IN ('bilateral', 'unilateral', 'min_only', 'max_only', 'direct_limits', 'attribute')),
  ADD COLUMN IF NOT EXISTS drawing_page INT NOT NULL DEFAULT 1,
  ADD COLUMN IF NOT EXISTS drawing_filename TEXT;

ALTER TABLE public.excel_import_batches
  ADD COLUMN IF NOT EXISTS batch_code TEXT UNIQUE,
  ADD COLUMN IF NOT EXISTS workbook_version TEXT,
  ADD COLUMN IF NOT EXISTS import_mode TEXT NOT NULL DEFAULT 'complete_workbook',
  ADD COLUMN IF NOT EXISTS worksheets_processed JSONB NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS skipped_count INT NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS summary_json JSONB,
  ADD COLUMN IF NOT EXISTS error_report_json JSONB,
  ADD COLUMN IF NOT EXISTS reversed_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS reversed_by UUID REFERENCES public.management_profiles(id),
  ADD COLUMN IF NOT EXISTS reversal_reason TEXT,
  ADD COLUMN IF NOT EXISTS idempotency_key UUID UNIQUE;

ALTER TABLE public.excel_import_mappings
  ADD COLUMN IF NOT EXISTS sheet_name TEXT,
  ADD COLUMN IF NOT EXISTS header_row INT NOT NULL DEFAULT 1,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT now();

-- -----------------------------------------------------------------------------
-- 3. New Stage 3 Normalized Tables
-- -----------------------------------------------------------------------------

-- Explicit Part-Operation -> Eligible Machine Mapping (Excel Sheet 11)
CREATE TABLE IF NOT EXISTS public.part_operation_machines (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  part_operation_id UUID NOT NULL REFERENCES public.part_operations(id) ON DELETE CASCADE,
  machine_id UUID NOT NULL REFERENCES public.machines(id) ON DELETE RESTRICT,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (part_operation_id, machine_id)
);

CREATE INDEX IF NOT EXISTS idx_pom_part_op ON public.part_operation_machines(part_operation_id) WHERE is_active;

-- Interactive Drawing Balloons (Normalized 0..1 coordinates, separate from drawing file!)
CREATE TABLE IF NOT EXISTS public.drawing_balloons (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  drawing_doc_id UUID NOT NULL REFERENCES public.engineering_documents(id) ON DELETE RESTRICT,
  drawing_revision TEXT NOT NULL,
  template_revision_id UUID REFERENCES public.inspection_template_revisions(id) ON DELETE SET NULL,
  parameter_id UUID REFERENCES public.inspection_parameters(id) ON DELETE SET NULL,
  balloon_no TEXT NOT NULL,
  page_no INT NOT NULL DEFAULT 1 CHECK (page_no >= 1),
  balloon_x NUMERIC(8, 6) NOT NULL CHECK (balloon_x BETWEEN 0 AND 1),
  balloon_y NUMERIC(8, 6) NOT NULL CHECK (balloon_y BETWEEN 0 AND 1),
  anchor_x NUMERIC(8, 6) NOT NULL CHECK (anchor_x BETWEEN 0 AND 1),
  anchor_y NUMERIC(8, 6) NOT NULL CHECK (anchor_y BETWEEN 0 AND 1),
  radius_norm NUMERIC(6, 5) NOT NULL DEFAULT 0.018 CHECK (radius_norm > 0 AND radius_norm <= 0.1),
  is_ctq BOOLEAN NOT NULL DEFAULT false,
  status TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'published')),
  label_hint TEXT,
  created_by UUID REFERENCES public.management_profiles(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (drawing_doc_id, drawing_revision, page_no, balloon_no)
);

CREATE INDEX IF NOT EXISTS idx_balloons_doc ON public.drawing_balloons(drawing_doc_id, drawing_revision, page_no);
CREATE INDEX IF NOT EXISTS idx_balloons_param ON public.drawing_balloons(parameter_id);

-- Master Record Change History (supports modification history & controlled reversal)
CREATE TABLE IF NOT EXISTS public.master_change_log (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  import_batch_id UUID REFERENCES public.excel_import_batches(id) ON DELETE SET NULL,
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  entity_code TEXT,
  action TEXT NOT NULL CHECK (action IN ('insert', 'update', 'activate', 'deactivate', 'reverse')),
  previous_value JSONB,
  revised_value JSONB,
  changed_by UUID REFERENCES public.management_profiles(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_mcl_entity ON public.master_change_log(entity_type, entity_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_mcl_batch ON public.master_change_log(import_batch_id);

-- Staging Preview Table for Excel Imports
CREATE TABLE IF NOT EXISTS public.excel_import_staging (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  import_batch_id UUID REFERENCES public.excel_import_batches(id) ON DELETE CASCADE,
  sheet_name TEXT NOT NULL,
  row_no INT NOT NULL,
  action TEXT NOT NULL CHECK (action IN ('insert', 'update', 'skip', 'error')),
  payload JSONB NOT NULL,
  errors JSONB NOT NULL DEFAULT '[]'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Proposed Management Accounts / Supervisor Mappings from Excel (NO auto privilege escalation!)
CREATE TABLE IF NOT EXISTS public.proposed_management_accounts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  import_batch_id UUID REFERENCES public.excel_import_batches(id) ON DELETE SET NULL,
  full_name TEXT NOT NULL,
  email TEXT NOT NULL,
  designation TEXT,
  proposed_role TEXT NOT NULL,
  proposed_bu_name TEXT,
  effective_from DATE,
  effective_until DATE,
  entry_type TEXT NOT NULL DEFAULT 'user' CHECK (entry_type IN ('user', 'supervisor_mapping')),
  status TEXT NOT NULL DEFAULT 'pending_review'
    CHECK (status IN ('pending_review', 'approved', 'rejected')),
  review_notes TEXT,
  reviewed_by UUID REFERENCES public.management_profiles(id),
  reviewed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- -----------------------------------------------------------------------------
-- 4. Enable RLS & Lock Down All New Tables
-- -----------------------------------------------------------------------------
ALTER TABLE public.part_operation_machines ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.drawing_balloons ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.master_change_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.excel_import_staging ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.proposed_management_accounts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS pom_select ON public.part_operation_machines;
CREATE POLICY pom_select ON public.part_operation_machines
  FOR SELECT TO authenticated
  USING (app_private.is_management() OR app_private.is_employee_session());

DROP POLICY IF EXISTS pom_admin ON public.part_operation_machines;
CREATE POLICY pom_admin ON public.part_operation_machines
  FOR ALL TO authenticated
  USING (app_private.is_plant_head())
  WITH CHECK (app_private.is_plant_head());

DROP POLICY IF EXISTS balloons_select ON public.drawing_balloons;
CREATE POLICY balloons_select ON public.drawing_balloons
  FOR SELECT TO authenticated
  USING (app_private.is_management() OR app_private.is_employee_session());

DROP POLICY IF EXISTS balloons_admin ON public.drawing_balloons;
CREATE POLICY balloons_admin ON public.drawing_balloons
  FOR ALL TO authenticated
  USING (app_private.is_plant_head())
  WITH CHECK (app_private.is_plant_head());

DROP POLICY IF EXISTS mcl_select ON public.master_change_log;
CREATE POLICY mcl_select ON public.master_change_log
  FOR SELECT TO authenticated
  USING (app_private.is_plant_head());

DROP POLICY IF EXISTS eis_admin ON public.excel_import_staging;
CREATE POLICY eis_admin ON public.excel_import_staging
  FOR ALL TO authenticated
  USING (app_private.is_plant_head())
  WITH CHECK (app_private.is_plant_head());

DROP POLICY IF EXISTS pma_admin ON public.proposed_management_accounts;
CREATE POLICY pma_admin ON public.proposed_management_accounts
  FOR ALL TO authenticated
  USING (app_private.is_plant_head())
  WITH CHECK (app_private.is_plant_head());

GRANT SELECT, INSERT, UPDATE, DELETE ON public.part_operation_machines TO authenticated, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.drawing_balloons TO authenticated, service_role;
GRANT SELECT, INSERT ON public.master_change_log TO authenticated, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.excel_import_staging TO authenticated, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.proposed_management_accounts TO authenticated, service_role;

-- -----------------------------------------------------------------------------
-- 5. Helper: Plant Head Assertion & Change Logger
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION app_private.assert_plant_head()
RETURNS UUID LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_uid UUID;
BEGIN
  IF NOT app_private.is_plant_head() THEN
    RAISE EXCEPTION 'Forbidden: Plant Head authorization required for master data changes';
  END IF;
  v_uid := app_private.current_management_user_id();
  RETURN v_uid;
END;
$$;

-- -----------------------------------------------------------------------------
-- 6. RPC: PIN Setup Pending Employees (NO hashes or PINs ever returned!)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_get_pin_setup_pending_employees()
RETURNS TABLE(
  employee_id UUID,
  employee_code TEXT,
  full_name TEXT,
  default_bu_id UUID,
  employment_type TEXT,
  is_active BOOLEAN,
  has_pin BOOLEAN,
  is_locked BOOLEAN,
  pin_updated_at TIMESTAMPTZ
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  SELECT
    e.id,
    e.employee_code,
    e.full_name,
    e.default_bu_id,
    e.employment_type,
    e.is_active,
    (ea.employee_id IS NOT NULL) AS has_pin,
    COALESCE(ea.locked_until > now(), false) AS is_locked,
    ea.pin_updated_at
  FROM public.employees e
  LEFT JOIN app_private.employee_authentication ea ON ea.employee_id = e.id
  WHERE app_private.is_plant_head()
  ORDER BY e.employee_code;
$$;

-- -----------------------------------------------------------------------------
-- 7. RPC: Master Data Readiness Summary (GREEN / AMBER / RED)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_get_master_readiness()
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_today DATE := (now() AT TIME ZONE 'Asia/Kolkata')::date;
  v_res JSONB;
BEGIN
  IF NOT (app_private.is_plant_head() OR app_private.is_operational_head()) THEN
    RAISE EXCEPTION 'Forbidden: authorized management access required';
  END IF;

  SELECT jsonb_build_object(
    'active_employees', (SELECT count(*) FROM public.employees WHERE is_active),
    'inactive_employees', (SELECT count(*) FROM public.employees WHERE NOT is_active),
    'employees_pending_pin', (
      SELECT count(*) FROM public.employees e
      LEFT JOIN app_private.employee_authentication ea ON ea.employee_id = e.id
      WHERE e.is_active AND ea.employee_id IS NULL
    ),
    'employees_without_bu', (
      SELECT count(*) FROM public.employees e
      WHERE e.is_active AND NOT EXISTS (
        SELECT 1 FROM public.employee_business_units ebu
        WHERE ebu.employee_id = e.id AND ebu.is_active
      )
    ),
    'contract_without_contractor', (
      SELECT count(*) FROM public.employees e
      WHERE e.is_active AND e.employment_type = 'contract' AND e.contractor_id IS NULL
    ),
    'active_customers', (SELECT count(*) FROM public.customers WHERE is_active),
    'active_contractors', (SELECT count(*) FROM public.contractors WHERE is_active),
    'active_parts', (SELECT count(*) FROM public.parts WHERE is_active),
    'inactive_parts', (SELECT count(*) FROM public.parts WHERE NOT is_active),
    'parts_without_operations', (
      SELECT count(*) FROM public.parts p
      WHERE p.is_active AND NOT EXISTS (
        SELECT 1 FROM public.part_operations po WHERE po.part_id = p.id AND po.is_active
      )
    ),
    'operations_without_machines', (
      SELECT count(*) FROM public.operations o
      WHERE o.is_active AND NOT EXISTS (
        SELECT 1 FROM public.machine_operations mo
        JOIN public.machines m ON m.id = mo.machine_id
        WHERE mo.operation_id = o.id AND mo.is_active AND m.is_active
      )
    ),
    'part_ops_without_rate', (
      SELECT count(*) FROM public.part_operations po
      JOIN public.parts p ON p.id = po.part_id
      WHERE po.is_active AND p.is_active AND NOT EXISTS (
        SELECT 1 FROM public.piece_rate_revisions prr
        WHERE prr.part_operation_id = po.id
          AND prr.effective_from <= v_today
          AND (prr.effective_until IS NULL OR prr.effective_until >= v_today)
      )
    ),
    'part_ops_without_fpi', (
      SELECT count(*) FROM public.part_operations po
      JOIN public.parts p ON p.id = po.part_id
      WHERE po.is_active AND p.is_active AND po.inspection_required AND NOT EXISTS (
        SELECT 1 FROM public.inspection_templates it
        JOIN public.inspection_template_revisions itr ON itr.template_id = it.id
        WHERE it.part_operation_id = po.id AND it.is_active AND itr.status = 'published'
      )
    ),
    'parts_without_drawing', (
      SELECT count(*) FROM public.parts p
      WHERE p.is_active AND p.drawing_doc_id IS NULL AND NOT EXISTS (
        SELECT 1 FROM public.engineering_documents ed
        WHERE ed.part_id = p.id AND ed.doc_type = 'drawing' AND ed.is_active
      )
    ),
    'invalid_groups', (
      SELECT count(*) FROM public.production_groups pg
      WHERE pg.is_active AND NOT EXISTS (
        SELECT 1 FROM public.group_revisions gr
        WHERE gr.group_id = pg.id AND gr.is_active AND gr.total_percentage_bps = 10000
      )
    ),
    'upcoming_rate_expirations', (
      SELECT count(*) FROM public.piece_rate_revisions prr
      WHERE prr.effective_until IS NOT NULL
        AND prr.effective_until BETWEEN v_today AND (v_today + INTERVAL '30 days')::date
    ),
    'active_machines', (SELECT count(*) FROM public.machines m JOIN public.business_units bu ON bu.id = m.business_unit_id WHERE m.is_active AND bu.is_active),
    'total_machines', (SELECT count(*) FROM public.machines),
    'active_operations', (SELECT count(*) FROM public.operations WHERE is_active),
    'active_groups', (SELECT count(*) FROM public.production_groups WHERE is_active),
    'total_piece_rates', (SELECT count(*) FROM public.piece_rate_revisions),
    'total_fpi_templates', (SELECT count(*) FROM public.inspection_templates WHERE is_active),
    'total_instruments', (SELECT count(*) FROM public.measuring_instruments WHERE is_active),
    'total_rejection_reasons', (SELECT count(*) FROM public.rejection_reasons WHERE is_active),
    'total_rework_reasons', (SELECT count(*) FROM public.rework_reasons WHERE is_active),
    'total_drawings', (SELECT count(*) FROM public.engineering_documents WHERE doc_type = 'drawing' AND is_active),
    'total_sops', (SELECT count(*) FROM public.engineering_documents WHERE doc_type = 'sop' AND is_active),
    'pending_proposed_mgmt', (SELECT count(*) FROM public.proposed_management_accounts WHERE status = 'pending_review'),
    'generated_at', now()
  ) INTO v_res;

  RETURN v_res;
END;
$$;

-- -----------------------------------------------------------------------------
-- 8. RPC: Full Authorized Stage 3 Master Snapshot (For UI & Round-Trip Export)
-- Strictly hides piece_rates & group % from Production / Quality Supervisors!
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_stage3_get_master_snapshot()
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_fin BOOLEAN := app_private.can_view_financials();
  v_is_ph BOOLEAN := app_private.is_plant_head();
  v_res JSONB;
BEGIN
  IF NOT (app_private.is_management() OR app_private.is_employee_session()) THEN
    RAISE EXCEPTION 'Forbidden: authentication required';
  END IF;

  SELECT jsonb_build_object(
    'business_units', COALESCE((
      SELECT jsonb_agg(to_jsonb(bu) ORDER BY bu.name)
      FROM public.business_units bu
    ), '[]'::jsonb),
    'contractors', COALESCE((
      SELECT jsonb_agg(to_jsonb(c) ORDER BY c.code)
      FROM public.contractors c
    ), '[]'::jsonb),
    'customers', COALESCE((
      SELECT jsonb_agg(to_jsonb(cu) ORDER BY cu.code)
      FROM public.customers cu
    ), '[]'::jsonb),
    'shifts', COALESCE((
      SELECT jsonb_agg(to_jsonb(s) ORDER BY s.code)
      FROM public.shifts s
    ), '[]'::jsonb),
    'employees', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', e.id, 'employee_code', e.employee_code, 'full_name', e.full_name,
          'category', e.category, 'employment_type', e.employment_type,
          'contractor_id', e.contractor_id, 'default_bu_id', e.default_bu_id,
          'designation', e.designation, 'is_active', e.is_active,
          'joining_date', e.joining_date,
          'has_pin', CASE WHEN v_is_ph THEN EXISTS (
            SELECT 1 FROM app_private.employee_authentication ea WHERE ea.employee_id = e.id
          ) ELSE NULL END,
          'updated_at', e.updated_at
        ) ORDER BY e.employee_code
      )
      FROM public.employees e
      WHERE v_is_ph OR app_private.is_operational_head() OR e.id = app_private.current_employee_id()
         OR app_private.can_access_bu(e.default_bu_id)
    ), '[]'::jsonb),
    'employee_business_units', COALESCE((
      SELECT jsonb_agg(to_jsonb(ebu) ORDER BY ebu.effective_from DESC)
      FROM public.employee_business_units ebu
      WHERE v_is_ph OR app_private.is_operational_head() OR ebu.employee_id = app_private.current_employee_id()
    ), '[]'::jsonb),
    'parts', COALESCE((
      SELECT jsonb_agg(to_jsonb(p) ORDER BY p.part_number)
      FROM public.parts p
    ), '[]'::jsonb),
    'operations', COALESCE((
      SELECT jsonb_agg(to_jsonb(o) ORDER BY o.operation_code)
      FROM public.operations o
    ), '[]'::jsonb),
    'machines', COALESCE((
      SELECT jsonb_agg(to_jsonb(m) ORDER BY m.machine_number)
      FROM public.machines m
    ), '[]'::jsonb),
    'machine_operations', COALESCE((
      SELECT jsonb_agg(to_jsonb(mo))
      FROM public.machine_operations mo
    ), '[]'::jsonb),
    'part_operations', COALESCE((
      SELECT jsonb_agg(to_jsonb(po) ORDER BY po.sequence_no)
      FROM public.part_operations po
    ), '[]'::jsonb),
    'part_operation_machines', COALESCE((
      SELECT jsonb_agg(to_jsonb(pom))
      FROM public.part_operation_machines pom
    ), '[]'::jsonb),
    'piece_rates', CASE WHEN v_fin THEN COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', prr.id, 'piece_rate_id', prr.piece_rate_id,
          'part_operation_id', prr.part_operation_id,
          'rate_per_piece', prr.rate_per_piece,
          'payment_unit', prr.payment_unit,
          'revision_no', prr.revision_no,
          'effective_from', prr.effective_from,
          'effective_until', prr.effective_until,
          'reason', prr.reason,
          'created_at', prr.created_at
        ) ORDER BY prr.effective_from DESC, prr.revision_no DESC
      )
      FROM public.piece_rate_revisions prr
    ), '[]'::jsonb) ELSE '[]'::jsonb END,
    'production_groups', COALESCE((
      SELECT jsonb_agg(to_jsonb(pg) ORDER BY pg.group_code)
      FROM public.production_groups pg
      WHERE v_fin OR app_private.can_access_bu(pg.business_unit_id)
    ), '[]'::jsonb),
    'group_revisions', CASE WHEN v_fin THEN COALESCE((
      SELECT jsonb_agg(
        to_jsonb(gr) || jsonb_build_object(
          'members', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
              'employee_id', gm.employee_id,
              'employee_code', e.employee_code,
              'employee_name', e.full_name,
              'percentage_bps', gm.percentage_bps
            ) ORDER BY e.employee_code)
            FROM public.group_members gm
            JOIN public.employees e ON e.id = gm.employee_id
            WHERE gm.group_revision_id = gr.id
          ), '[]'::jsonb)
        ) ORDER BY gr.revision_no DESC
      )
      FROM public.group_revisions gr
    ), '[]'::jsonb) ELSE '[]'::jsonb END,
    'measuring_instruments', COALESCE((
      SELECT jsonb_agg(to_jsonb(mi) ORDER BY mi.code)
      FROM public.measuring_instruments mi
    ), '[]'::jsonb),
    'rejection_reasons', COALESCE((
      SELECT jsonb_agg(to_jsonb(rr) ORDER BY rr.code)
      FROM public.rejection_reasons rr
    ), '[]'::jsonb),
    'rework_reasons', COALESCE((
      SELECT jsonb_agg(to_jsonb(rw) ORDER BY rw.code)
      FROM public.rework_reasons rw
    ), '[]'::jsonb),
    'engineering_documents', COALESCE((
      SELECT jsonb_agg(to_jsonb(ed) ORDER BY ed.created_at DESC)
      FROM public.engineering_documents ed
    ), '[]'::jsonb),
    'drawing_balloons', COALESCE((
      SELECT jsonb_agg(to_jsonb(db) ORDER BY db.page_no, db.balloon_no)
      FROM public.drawing_balloons db
    ), '[]'::jsonb),
    'inspection_templates', COALESCE((
      SELECT jsonb_agg(to_jsonb(it) ORDER BY it.template_code)
      FROM public.inspection_templates it
    ), '[]'::jsonb),
    'inspection_template_revisions', COALESCE((
      SELECT jsonb_agg(to_jsonb(itr) ORDER BY itr.revision_no DESC)
      FROM public.inspection_template_revisions itr
    ), '[]'::jsonb),
    'inspection_parameters', COALESCE((
      SELECT jsonb_agg(to_jsonb(ip) ORDER BY ip.sequence_no, ip.param_no)
      FROM public.inspection_parameters ip
    ), '[]'::jsonb),
    'import_batches', CASE WHEN v_is_ph THEN COALESCE((
      SELECT jsonb_agg(to_jsonb(ib) ORDER BY ib.created_at DESC)
      FROM (SELECT * FROM public.excel_import_batches ORDER BY created_at DESC LIMIT 100) ib
    ), '[]'::jsonb) ELSE '[]'::jsonb END,
    'proposed_management_accounts', CASE WHEN v_is_ph THEN COALESCE((
      SELECT jsonb_agg(to_jsonb(pm) ORDER BY pm.created_at DESC)
      FROM public.proposed_management_accounts pm
    ), '[]'::jsonb) ELSE '[]'::jsonb END,
    'import_mappings', CASE WHEN v_is_ph THEN COALESCE((
      SELECT jsonb_agg(to_jsonb(im) ORDER BY im.created_at DESC)
      FROM public.excel_import_mappings im
    ), '[]'::jsonb) ELSE '[]'::jsonb END
  ) INTO v_res;

  RETURN v_res;
END;
$$;

-- -----------------------------------------------------------------------------
-- 9. Individual Master Upsert RPCs (Plant Head Only + Audited!)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_upsert_master_record(
  p_master TEXT,
  p_data JSONB
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_uid UUID := app_private.assert_plant_head();
  v_id UUID;
  v_bu_id UUID;
  v_cust_id UUID;
  v_part_id UUID;
  v_op_id UUID;
  v_contr_id UUID;
  v_po_id UUID;
  v_pr_id UUID;
  v_prev JSONB;
  v_rev INT;
  v_action TEXT := 'insert';
  v_eff_from DATE;
  v_eff_until DATE;
BEGIN
  CASE p_master
    WHEN 'business_unit' THEN
      v_id := NULLIF(p_data->>'id','')::uuid;
      IF v_id IS NULL THEN
        RAISE EXCEPTION 'Business units cannot be arbitrarily created; edit one of the 5 approved units.';
      END IF;
      SELECT to_jsonb(bu) INTO v_prev FROM public.business_units bu WHERE id = v_id;
      IF v_prev IS NULL THEN RAISE EXCEPTION 'Business unit not found'; END IF;
      UPDATE public.business_units
      SET code = NULLIF(trim(COALESCE(p_data->>'code', code)), ''),
          remarks = COALESCE(p_data->>'remarks', remarks),
          updated_by = v_uid, updated_at = now()
      WHERE id = v_id;
      v_action := 'update';

    WHEN 'contractor' THEN
      SELECT id, to_jsonb(c) INTO v_id, v_prev FROM public.contractors c
      WHERE (p_data->>'id' IS NOT NULL AND id = (p_data->>'id')::uuid)
         OR code = trim(p_data->>'code')
      LIMIT 1;
      IF v_id IS NULL THEN
        INSERT INTO public.contractors (code, name, contact_person, phone, email, remarks, is_active)
        VALUES (
          trim(p_data->>'code'), trim(p_data->>'name'),
          NULLIF(trim(p_data->>'contact_person'),''), NULLIF(trim(p_data->>'phone'),''),
          NULLIF(trim(p_data->>'email'),''), NULLIF(trim(p_data->>'remarks'),''),
          COALESCE((p_data->>'is_active')::boolean, true)
        ) RETURNING id INTO v_id;
      ELSE
        UPDATE public.contractors
        SET code = COALESCE(NULLIF(trim(p_data->>'code'),''), code),
            name = COALESCE(NULLIF(trim(p_data->>'name'),''), name),
            contact_person = CASE WHEN p_data ? 'contact_person' THEN NULLIF(trim(p_data->>'contact_person'),'') ELSE contact_person END,
            phone = CASE WHEN p_data ? 'phone' THEN NULLIF(trim(p_data->>'phone'),'') ELSE phone END,
            email = CASE WHEN p_data ? 'email' THEN NULLIF(trim(p_data->>'email'),'') ELSE email END,
            remarks = CASE WHEN p_data ? 'remarks' THEN NULLIF(trim(p_data->>'remarks'),'') ELSE remarks END,
            is_active = COALESCE((p_data->>'is_active')::boolean, is_active),
            updated_at = now()
        WHERE id = v_id;
        v_action := 'update';
      END IF;

    WHEN 'customer' THEN
      SELECT id, to_jsonb(c) INTO v_id, v_prev FROM public.customers c
      WHERE (p_data->>'id' IS NOT NULL AND id = (p_data->>'id')::uuid)
         OR code = trim(p_data->>'code')
      LIMIT 1;
      IF v_id IS NULL THEN
        INSERT INTO public.customers (code, name, remarks, is_active)
        VALUES (
          trim(p_data->>'code'), trim(p_data->>'name'),
          NULLIF(trim(p_data->>'remarks'),''),
          COALESCE((p_data->>'is_active')::boolean, true)
        ) RETURNING id INTO v_id;
      ELSE
        UPDATE public.customers
        SET code = COALESCE(NULLIF(trim(p_data->>'code'),''), code),
            name = COALESCE(NULLIF(trim(p_data->>'name'),''), name),
            remarks = CASE WHEN p_data ? 'remarks' THEN NULLIF(trim(p_data->>'remarks'),'') ELSE remarks END,
            is_active = COALESCE((p_data->>'is_active')::boolean, is_active),
            updated_at = now()
        WHERE id = v_id;
        v_action := 'update';
      END IF;

    WHEN 'employee' THEN
      v_bu_id := NULLIF(p_data->>'default_bu_id','')::uuid;
      IF v_bu_id IS NULL AND p_data->>'default_bu_name' IS NOT NULL THEN
        SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(trim(p_data->>'default_bu_name'));
      END IF;
      IF v_bu_id IS NULL THEN RAISE EXCEPTION 'Valid default business unit is required'; END IF;

      IF lower(COALESCE(p_data->>'employment_type', 'direct')) = 'contract' THEN
        v_contr_id := NULLIF(p_data->>'contractor_id','')::uuid;
        IF v_contr_id IS NULL AND NULLIF(trim(p_data->>'contractor_code'),'') IS NOT NULL THEN
          SELECT id INTO v_contr_id FROM public.contractors WHERE code = trim(p_data->>'contractor_code');
        END IF;
        IF v_contr_id IS NULL THEN RAISE EXCEPTION 'Contract employee requires a valid contractor'; END IF;
      ELSE
        v_contr_id := NULL;
      END IF;

      SELECT id, to_jsonb(e) INTO v_id, v_prev FROM public.employees e
      WHERE (p_data->>'id' IS NOT NULL AND id = (p_data->>'id')::uuid)
         OR employee_code = trim(p_data->>'employee_code')
      LIMIT 1;

      IF v_id IS NULL THEN
        INSERT INTO public.employees (
          employee_code, full_name, category, employment_type, contractor_id,
          default_bu_id, designation, is_active, joining_date, created_by
        ) VALUES (
          trim(p_data->>'employee_code'), trim(p_data->>'full_name'),
          NULLIF(trim(p_data->>'category'),''),
          lower(COALESCE(p_data->>'employment_type','direct')),
          v_contr_id, v_bu_id,
          NULLIF(trim(p_data->>'designation'),''),
          COALESCE((p_data->>'is_active')::boolean, true),
          NULLIF(p_data->>'joining_date','')::date,
          v_uid
        ) RETURNING id INTO v_id;
        INSERT INTO public.employee_business_units (employee_id, business_unit_id, is_active)
        VALUES (v_id, v_bu_id, true)
        ON CONFLICT DO NOTHING;
      ELSE
        UPDATE public.employees
        SET employee_code = COALESCE(NULLIF(trim(p_data->>'employee_code'),''), employee_code),
            full_name = COALESCE(NULLIF(trim(p_data->>'full_name'),''), full_name),
            category = CASE WHEN p_data ? 'category' THEN NULLIF(trim(p_data->>'category'),'') ELSE category END,
            employment_type = lower(COALESCE(NULLIF(p_data->>'employment_type',''), employment_type)),
            contractor_id = v_contr_id,
            default_bu_id = v_bu_id,
            designation = CASE WHEN p_data ? 'designation' THEN NULLIF(trim(p_data->>'designation'),'') ELSE designation END,
            is_active = COALESCE((p_data->>'is_active')::boolean, is_active),
            joining_date = CASE WHEN p_data ? 'joining_date' THEN NULLIF(p_data->>'joining_date','')::date ELSE joining_date END,
            updated_at = now()
        WHERE id = v_id;
        v_action := 'update';
      END IF;

      -- Sync optional authorized BU list
      IF p_data ? 'authorized_bu_ids' AND jsonb_typeof(p_data->'authorized_bu_ids') = 'array' THEN
        UPDATE public.employee_business_units SET is_active = false WHERE employee_id = v_id;
        INSERT INTO public.employee_business_units (employee_id, business_unit_id, is_active)
        SELECT v_id, (val)::uuid, true
        FROM jsonb_array_elements_text(p_data->'authorized_bu_ids') AS val
        ON CONFLICT (employee_id, business_unit_id, effective_from)
        DO UPDATE SET is_active = true;
      END IF;

    WHEN 'shift' THEN
      UPDATE public.shifts
      SET name = COALESCE(NULLIF(trim(p_data->>'name'),''), name),
          is_active = COALESCE((p_data->>'is_active')::boolean, is_active)
      WHERE code = upper(trim(p_data->>'code'))
      RETURNING id INTO v_id;
      IF v_id IS NULL THEN RAISE EXCEPTION 'Shift not found (only DAY and NIGHT shifts are supported)'; END IF;
      v_action := 'update';

    WHEN 'operation' THEN
      v_bu_id := NULLIF(p_data->>'business_unit_id','')::uuid;
      IF v_bu_id IS NULL THEN RAISE EXCEPTION 'Business unit required for operation'; END IF;
      SELECT id, to_jsonb(o) INTO v_id, v_prev FROM public.operations o
      WHERE (p_data->>'id' IS NOT NULL AND id = (p_data->>'id')::uuid)
         OR (business_unit_id = v_bu_id AND operation_code = trim(p_data->>'operation_code'))
      LIMIT 1;
      IF v_id IS NULL THEN
        INSERT INTO public.operations (operation_code, operation_name, business_unit_id, description, is_active)
        VALUES (
          trim(p_data->>'operation_code'), trim(p_data->>'operation_name'),
          v_bu_id, NULLIF(trim(p_data->>'description'),''),
          COALESCE((p_data->>'is_active')::boolean, true)
        ) RETURNING id INTO v_id;
      ELSE
        UPDATE public.operations
        SET operation_code = COALESCE(NULLIF(trim(p_data->>'operation_code'),''), operation_code),
            operation_name = COALESCE(NULLIF(trim(p_data->>'operation_name'),''), operation_name),
            description = CASE WHEN p_data ? 'description' THEN NULLIF(trim(p_data->>'description'),'') ELSE description END,
            is_active = COALESCE((p_data->>'is_active')::boolean, is_active),
            updated_at = now()
        WHERE id = v_id;
        v_action := 'update';
      END IF;

    WHEN 'machine' THEN
      v_bu_id := NULLIF(p_data->>'business_unit_id','')::uuid;
      IF v_bu_id IS NULL THEN RAISE EXCEPTION 'Business unit required for machine'; END IF;
      SELECT id, to_jsonb(m) INTO v_id, v_prev FROM public.machines m
      WHERE (p_data->>'id' IS NOT NULL AND id = (p_data->>'id')::uuid)
         OR machine_number = trim(p_data->>'machine_number')
      LIMIT 1;
      IF v_id IS NULL THEN
        INSERT INTO public.machines (machine_number, machine_name, business_unit_id, machine_type, is_active)
        VALUES (
          trim(p_data->>'machine_number'), trim(p_data->>'machine_name'),
          v_bu_id, NULLIF(trim(p_data->>'machine_type'),''),
          COALESCE((p_data->>'is_active')::boolean, true)
        ) RETURNING id INTO v_id;
      ELSE
        UPDATE public.machines
        SET machine_number = COALESCE(NULLIF(trim(p_data->>'machine_number'),''), machine_number),
            machine_name = COALESCE(NULLIF(trim(p_data->>'machine_name'),''), machine_name),
            business_unit_id = v_bu_id,
            machine_type = CASE WHEN p_data ? 'machine_type' THEN NULLIF(trim(p_data->>'machine_type'),'') ELSE machine_type END,
            is_active = COALESCE((p_data->>'is_active')::boolean, is_active),
            updated_at = now()
        WHERE id = v_id;
        v_action := 'update';
      END IF;
      IF p_data ? 'operation_ids' AND jsonb_typeof(p_data->'operation_ids') = 'array' THEN
        DELETE FROM public.machine_operations WHERE machine_id = v_id;
        INSERT INTO public.machine_operations (machine_id, operation_id, is_active)
        SELECT v_id, (val)::uuid, true FROM jsonb_array_elements_text(p_data->'operation_ids') AS val
        ON CONFLICT DO NOTHING;
      END IF;

    WHEN 'part' THEN
      v_cust_id := NULLIF(p_data->>'customer_id','')::uuid;
      IF v_cust_id IS NULL THEN RAISE EXCEPTION 'Customer required for part'; END IF;
      SELECT id, to_jsonb(p) INTO v_id, v_prev FROM public.parts p
      WHERE (p_data->>'id' IS NOT NULL AND id = (p_data->>'id')::uuid)
         OR part_number = trim(p_data->>'part_number')
      LIMIT 1;
      IF v_id IS NULL THEN
        INSERT INTO public.parts (
          part_number, part_name, description, customer_id,
          drawing_number, current_revision, remarks, is_active
        ) VALUES (
          trim(p_data->>'part_number'), trim(p_data->>'part_name'),
          NULLIF(trim(p_data->>'description'),''), v_cust_id,
          NULLIF(trim(p_data->>'drawing_number'),''),
          COALESCE(NULLIF(trim(p_data->>'current_revision'),''), 'R01'),
          NULLIF(trim(p_data->>'remarks'),''),
          COALESCE((p_data->>'is_active')::boolean, true)
        ) RETURNING id INTO v_id;
      ELSE
        UPDATE public.parts
        SET part_number = COALESCE(NULLIF(trim(p_data->>'part_number'),''), part_number),
            part_name = COALESCE(NULLIF(trim(p_data->>'part_name'),''), part_name),
            description = CASE WHEN p_data ? 'description' THEN NULLIF(trim(p_data->>'description'),'') ELSE description END,
            customer_id = v_cust_id,
            drawing_number = CASE WHEN p_data ? 'drawing_number' THEN NULLIF(trim(p_data->>'drawing_number'),'') ELSE drawing_number END,
            current_revision = COALESCE(NULLIF(trim(p_data->>'current_revision'),''), current_revision),
            remarks = CASE WHEN p_data ? 'remarks' THEN NULLIF(trim(p_data->>'remarks'),'') ELSE remarks END,
            is_active = COALESCE((p_data->>'is_active')::boolean, is_active),
            updated_at = now()
        WHERE id = v_id;
        v_action := 'update';
      END IF;

    WHEN 'part_operation' THEN
      v_part_id := (p_data->>'part_id')::uuid;
      v_bu_id := (p_data->>'business_unit_id')::uuid;
      v_op_id := (p_data->>'operation_id')::uuid;
      INSERT INTO public.part_operations (
        part_id, business_unit_id, operation_id, sequence_no,
        inspection_required, effective_from, effective_until, is_active
      ) VALUES (
        v_part_id, v_bu_id, v_op_id,
        COALESCE((p_data->>'sequence_no')::int, 10),
        COALESCE((p_data->>'inspection_required')::boolean, true),
        NULLIF(p_data->>'effective_from','')::date,
        NULLIF(p_data->>'effective_until','')::date,
        COALESCE((p_data->>'is_active')::boolean, true)
      )
      ON CONFLICT (part_id, business_unit_id, operation_id)
      DO UPDATE SET
        sequence_no = EXCLUDED.sequence_no,
        inspection_required = EXCLUDED.inspection_required,
        effective_from = COALESCE(EXCLUDED.effective_from, part_operations.effective_from),
        effective_until = EXCLUDED.effective_until,
        is_active = EXCLUDED.is_active,
        updated_at = now()
      RETURNING id INTO v_id;

      IF p_data ? 'machine_ids' AND jsonb_typeof(p_data->'machine_ids') = 'array' THEN
        DELETE FROM public.part_operation_machines WHERE part_operation_id = v_id;
        INSERT INTO public.part_operation_machines (part_operation_id, machine_id, is_active)
        SELECT v_id, (val)::uuid, true FROM jsonb_array_elements_text(p_data->'machine_ids') AS val
        ON CONFLICT DO NOTHING;
      END IF;
      v_action := 'update';

    WHEN 'piece_rate' THEN
      v_po_id := (p_data->>'part_operation_id')::uuid;
      v_eff_from := COALESCE(NULLIF(p_data->>'effective_from','')::date, (now() AT TIME ZONE 'Asia/Kolkata')::date);
      v_eff_until := NULLIF(p_data->>'effective_until','')::date;
      IF (p_data->>'rate_per_piece')::numeric <= 0 THEN
        RAISE EXCEPTION 'Piece rate must be strictly greater than zero';
      END IF;
      INSERT INTO public.piece_rates (part_operation_id, is_active)
      VALUES (v_po_id, true)
      ON CONFLICT (part_operation_id) DO UPDATE SET is_active = true
      RETURNING id INTO v_pr_id;

      -- Close prior open-ended revision cleanly if new effective_from is strictly after it
      UPDATE public.piece_rate_revisions
      SET effective_until = v_eff_from - 1
      WHERE part_operation_id = v_po_id
        AND effective_until IS NULL
        AND effective_from < v_eff_from;

      SELECT COALESCE(MAX(revision_no), 0) + 1 INTO v_rev
      FROM public.piece_rate_revisions WHERE piece_rate_id = v_pr_id;

      INSERT INTO public.piece_rate_revisions (
        piece_rate_id, part_operation_id, rate_per_piece, payment_unit,
        revision_no, effective_from, effective_until, reason, created_by, approved_by
      ) VALUES (
        v_pr_id, v_po_id, (p_data->>'rate_per_piece')::numeric(14,4), 'PER_NOS',
        v_rev, v_eff_from, v_eff_until,
        COALESCE(NULLIF(trim(p_data->>'reason'),''), 'Plant Head rate update'),
        v_uid, v_uid
      ) RETURNING id INTO v_id;

    WHEN 'instrument' THEN
      SELECT id, to_jsonb(mi) INTO v_id, v_prev FROM public.measuring_instruments mi
      WHERE (p_data->>'id' IS NOT NULL AND id = (p_data->>'id')::uuid)
         OR code = trim(p_data->>'code')
      LIMIT 1;
      IF v_id IS NULL THEN
        INSERT INTO public.measuring_instruments (
          code, name, instrument_type, measuring_range, least_count, unit, calibration_due_date, is_active
        ) VALUES (
          trim(p_data->>'code'), trim(p_data->>'name'),
          NULLIF(trim(p_data->>'instrument_type'),''), NULLIF(trim(p_data->>'measuring_range'),''),
          NULLIF(trim(p_data->>'least_count'),''), NULLIF(trim(p_data->>'unit'),''),
          NULLIF(p_data->>'calibration_due_date','')::date,
          COALESCE((p_data->>'is_active')::boolean, true)
        ) RETURNING id INTO v_id;
      ELSE
        UPDATE public.measuring_instruments
        SET name = COALESCE(NULLIF(trim(p_data->>'name'),''), name),
            instrument_type = CASE WHEN p_data ? 'instrument_type' THEN NULLIF(trim(p_data->>'instrument_type'),'') ELSE instrument_type END,
            measuring_range = CASE WHEN p_data ? 'measuring_range' THEN NULLIF(trim(p_data->>'measuring_range'),'') ELSE measuring_range END,
            least_count = CASE WHEN p_data ? 'least_count' THEN NULLIF(trim(p_data->>'least_count'),'') ELSE least_count END,
            unit = CASE WHEN p_data ? 'unit' THEN NULLIF(trim(p_data->>'unit'),'') ELSE unit END,
            calibration_due_date = CASE WHEN p_data ? 'calibration_due_date' THEN NULLIF(p_data->>'calibration_due_date','')::date ELSE calibration_due_date END,
            is_active = COALESCE((p_data->>'is_active')::boolean, is_active)
        WHERE id = v_id;
        v_action := 'update';
      END IF;

    WHEN 'rejection_reason' THEN
      SELECT id, to_jsonb(r) INTO v_id, v_prev FROM public.rejection_reasons r
      WHERE (p_data->>'id' IS NOT NULL AND id = (p_data->>'id')::uuid)
         OR code = trim(p_data->>'code')
      LIMIT 1;
      IF v_id IS NULL THEN
        INSERT INTO public.rejection_reasons (code, reason_text, business_unit_id, operation_id, is_active)
        VALUES (
          trim(p_data->>'code'), trim(p_data->>'reason_text'),
          NULLIF(p_data->>'business_unit_id','')::uuid,
          NULLIF(p_data->>'operation_id','')::uuid,
          COALESCE((p_data->>'is_active')::boolean, true)
        ) RETURNING id INTO v_id;
      ELSE
        UPDATE public.rejection_reasons
        SET reason_text = COALESCE(NULLIF(trim(p_data->>'reason_text'),''), reason_text),
            business_unit_id = NULLIF(p_data->>'business_unit_id','')::uuid,
            operation_id = NULLIF(p_data->>'operation_id','')::uuid,
            is_active = COALESCE((p_data->>'is_active')::boolean, is_active)
        WHERE id = v_id;
        v_action := 'update';
      END IF;

    WHEN 'rework_reason' THEN
      SELECT id, to_jsonb(r) INTO v_id, v_prev FROM public.rework_reasons r
      WHERE (p_data->>'id' IS NOT NULL AND id = (p_data->>'id')::uuid)
         OR code = trim(p_data->>'code')
      LIMIT 1;
      IF v_id IS NULL THEN
        INSERT INTO public.rework_reasons (code, reason_text, business_unit_id, operation_id, is_active)
        VALUES (
          trim(p_data->>'code'), trim(p_data->>'reason_text'),
          NULLIF(p_data->>'business_unit_id','')::uuid,
          NULLIF(p_data->>'operation_id','')::uuid,
          COALESCE((p_data->>'is_active')::boolean, true)
        ) RETURNING id INTO v_id;
      ELSE
        UPDATE public.rework_reasons
        SET reason_text = COALESCE(NULLIF(trim(p_data->>'reason_text'),''), reason_text),
            business_unit_id = NULLIF(p_data->>'business_unit_id','')::uuid,
            operation_id = NULLIF(p_data->>'operation_id','')::uuid,
            is_active = COALESCE((p_data->>'is_active')::boolean, is_active)
        WHERE id = v_id;
        v_action := 'update';
      END IF;

    ELSE
      RAISE EXCEPTION 'Unsupported master entity: %', p_master;
  END CASE;

  INSERT INTO public.master_change_log (entity_type, entity_id, entity_code, action, previous_value, revised_value, changed_by)
  VALUES (p_master, v_id::text, COALESCE(p_data->>'code', p_data->>'employee_code', p_data->>'part_number', p_data->>'machine_number'), v_action, v_prev, p_data, v_uid);

  INSERT INTO public.audit_events (actor_user_id, actor_role, action, entity_type, entity_id, previous_value, revised_value, reason)
  VALUES (v_uid, 'plant_head', upper(p_master || '_' || v_action), p_master, v_id::text, v_prev, p_data, COALESCE(p_data->>'reason', 'Master Data Management'));

  RETURN jsonb_build_object('id', v_id, 'action', v_action);
END;
$$;

-- -----------------------------------------------------------------------------
-- 10. RPC: Upsert Production Group with Strict 100.00% (10000 bps) Validation
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_upsert_production_group(p_data JSONB)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_uid UUID := app_private.assert_plant_head();
  v_group_id UUID;
  v_rev_id UUID;
  v_rev_no INT;
  v_sum INT := 0;
  v_member JSONB;
  v_first_emp UUID;
BEGIN
  IF p_data->'members' IS NULL OR jsonb_array_length(p_data->'members') = 0 THEN
    RAISE EXCEPTION 'At least one group member is required';
  END IF;

  SELECT COALESCE(SUM((m->>'percentage_bps')::int), 0) INTO v_sum
  FROM jsonb_array_elements(p_data->'members') AS m;
  IF v_sum <> 10000 THEN
    RAISE EXCEPTION 'Group percentage distribution must equal exactly 100.00%% (10000 bps); got % bps', v_sum;
  END IF;

  SELECT id INTO v_group_id FROM public.production_groups
  WHERE group_code = trim(p_data->>'group_code');

  IF v_group_id IS NULL THEN
    INSERT INTO public.production_groups (group_code, group_name, business_unit_id, part_operation_id, is_active)
    VALUES (
      trim(p_data->>'group_code'),
      trim(p_data->>'group_name'),
      (p_data->>'business_unit_id')::uuid,
      NULLIF(p_data->>'part_operation_id','')::uuid,
      COALESCE((p_data->>'is_active')::boolean, true)
    ) RETURNING id INTO v_group_id;
  ELSE
    UPDATE public.production_groups
    SET group_name = COALESCE(NULLIF(trim(p_data->>'group_name'),''), group_name),
        business_unit_id = COALESCE(NULLIF(p_data->>'business_unit_id','')::uuid, business_unit_id),
        part_operation_id = NULLIF(p_data->>'part_operation_id','')::uuid,
        is_active = COALESCE((p_data->>'is_active')::boolean, is_active),
        updated_at = now()
    WHERE id = v_group_id;
  END IF;

  SELECT COALESCE(MAX(revision_no), 0) + 1 INTO v_rev_no
  FROM public.group_revisions WHERE group_id = v_group_id;

  v_first_emp := ((p_data->'members'->0)->>'employee_id')::uuid;

  INSERT INTO public.group_revisions (
    group_id, revision_no, effective_from, effective_until,
    designated_submitter_employee_id, total_percentage_bps, is_active, created_by
  ) VALUES (
    v_group_id, v_rev_no,
    COALESCE(NULLIF(p_data->>'effective_from','')::date, (now() AT TIME ZONE 'Asia/Kolkata')::date),
    NULLIF(p_data->>'effective_until','')::date,
    COALESCE(NULLIF(p_data->>'designated_submitter_employee_id','')::uuid, v_first_emp),
    10000, true, v_uid
  ) RETURNING id INTO v_rev_id;

  FOR v_member IN SELECT * FROM jsonb_array_elements(p_data->'members') LOOP
    INSERT INTO public.group_members (group_revision_id, employee_id, percentage_bps)
    VALUES (v_rev_id, (v_member->>'employee_id')::uuid, (v_member->>'percentage_bps')::int);
  END LOOP;

  INSERT INTO public.audit_events (actor_user_id, actor_role, action, entity_type, entity_id, revised_value, reason)
  VALUES (v_uid, 'plant_head', 'GROUP_UPSERT', 'production_group', v_group_id::text, p_data, 'Group Distribution Update');

  RETURN jsonb_build_object('group_id', v_group_id, 'revision_id', v_rev_id, 'revision_no', v_rev_no);
END;
$$;

-- -----------------------------------------------------------------------------
-- 11. RPC: Upsert FPI Template + Revision + Parameters (Draft or Published)
-- Never overwrites historical published/used inspection templates!
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_upsert_fpi_template_with_params(p_data JSONB)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_uid UUID := app_private.assert_plant_head();
  v_tmpl_id UUID;
  v_rev_id UUID;
  v_rev_no INT;
  v_status TEXT := COALESCE(p_data->>'status', 'draft');
  v_p JSONB;
  v_used BOOLEAN := false;
BEGIN
  IF v_status NOT IN ('draft', 'published') THEN
    RAISE EXCEPTION 'Template status must be draft or published';
  END IF;

  SELECT id INTO v_tmpl_id FROM public.inspection_templates
  WHERE template_code = trim(p_data->>'template_code');

  IF v_tmpl_id IS NULL THEN
    INSERT INTO public.inspection_templates (template_code, part_operation_id, title, description, is_active)
    VALUES (
      trim(p_data->>'template_code'),
      (p_data->>'part_operation_id')::uuid,
      trim(p_data->>'title'),
      NULLIF(trim(p_data->>'description'),''),
      COALESCE((p_data->>'is_active')::boolean, true)
    ) RETURNING id INTO v_tmpl_id;
  ELSE
    UPDATE public.inspection_templates
    SET title = COALESCE(NULLIF(trim(p_data->>'title'),''), title),
        description = CASE WHEN p_data ? 'description' THEN NULLIF(trim(p_data->>'description'),'') ELSE description END,
        is_active = COALESCE((p_data->>'is_active')::boolean, is_active)
    WHERE id = v_tmpl_id;
  END IF;

  v_rev_id := NULLIF(p_data->>'template_revision_id','')::uuid;
  IF v_rev_id IS NOT NULL THEN
    SELECT EXISTS (SELECT 1 FROM public.inspection_reports WHERE template_revision_id = v_rev_id)
      INTO v_used;
    IF v_used THEN
      -- Protect historical inspections: always fork a new revision!
      v_rev_id := NULL;
    END IF;
  END IF;

  IF v_rev_id IS NULL THEN
    SELECT COALESCE(MAX(revision_no), 0) + 1 INTO v_rev_no
    FROM public.inspection_template_revisions WHERE template_id = v_tmpl_id;

    INSERT INTO public.inspection_template_revisions (
      template_id, revision_no, drawing_revision, drawing_doc_id,
      effective_from, is_active, status, created_by,
      published_at, published_by
    ) VALUES (
      v_tmpl_id, v_rev_no,
      COALESCE(NULLIF(trim(p_data->>'drawing_revision'),''), 'R01'),
      NULLIF(p_data->>'drawing_doc_id','')::uuid,
      COALESCE(NULLIF(p_data->>'effective_from','')::date, (now() AT TIME ZONE 'Asia/Kolkata')::date),
      true, v_status, v_uid,
      CASE WHEN v_status = 'published' THEN now() ELSE NULL END,
      CASE WHEN v_status = 'published' THEN v_uid ELSE NULL END
    ) RETURNING id INTO v_rev_id;
  ELSE
    UPDATE public.inspection_template_revisions
    SET drawing_revision = COALESCE(NULLIF(trim(p_data->>'drawing_revision'),''), drawing_revision),
        drawing_doc_id = COALESCE(NULLIF(p_data->>'drawing_doc_id','')::uuid, drawing_doc_id),
        status = v_status,
        published_at = CASE WHEN v_status = 'published' THEN COALESCE(published_at, now()) ELSE published_at END,
        published_by = CASE WHEN v_status = 'published' THEN COALESCE(published_by, v_uid) ELSE published_by END
    WHERE id = v_rev_id
    RETURNING revision_no INTO v_rev_no;
    DELETE FROM public.inspection_parameters WHERE template_revision_id = v_rev_id;
  END IF;

  IF p_data ? 'parameters' AND jsonb_typeof(p_data->'parameters') = 'array' THEN
    FOR v_p IN SELECT * FROM jsonb_array_elements(p_data->'parameters') LOOP
      INSERT INTO public.inspection_parameters (
        template_revision_id, sequence_no, param_no, balloon_no, param_name,
        observation_type, tolerance_mode, nominal_value, lower_tolerance, upper_tolerance,
        min_limit, max_limit, unit, instrument_id, inspection_method,
        is_ctq, is_mandatory, decimal_precision, drawing_page, drawing_filename, remarks
      ) VALUES (
        v_rev_id,
        COALESCE((v_p->>'sequence_no')::int, 10),
        trim(v_p->>'param_no'),
        NULLIF(trim(v_p->>'balloon_no'),''),
        trim(v_p->>'param_name'),
        COALESCE(v_p->>'observation_type', 'numeric'),
        COALESCE(v_p->>'tolerance_mode', 'bilateral'),
        NULLIF(v_p->>'nominal_value','')::numeric(14,4),
        NULLIF(v_p->>'lower_tolerance','')::numeric(14,4),
        NULLIF(v_p->>'upper_tolerance','')::numeric(14,4),
        NULLIF(v_p->>'min_limit','')::numeric(14,4),
        NULLIF(v_p->>'max_limit','')::numeric(14,4),
        NULLIF(trim(v_p->>'unit'),''),
        NULLIF(v_p->>'instrument_id','')::uuid,
        NULLIF(trim(v_p->>'inspection_method'),''),
        COALESCE((v_p->>'is_ctq')::boolean, false),
        COALESCE((v_p->>'is_mandatory')::boolean, true),
        COALESCE((v_p->>'decimal_precision')::int, 2),
        COALESCE((v_p->>'drawing_page')::int, 1),
        NULLIF(trim(v_p->>'drawing_filename'),''),
        NULLIF(trim(v_p->>'remarks'),'')
      );
    END LOOP;
  END IF;

  INSERT INTO public.audit_events (actor_user_id, actor_role, action, entity_type, entity_id, revised_value, reason)
  VALUES (v_uid, 'plant_head', 'FPI_TEMPLATE_UPSERT', 'inspection_template', v_tmpl_id::text, p_data, 'FPI Template Configuration');

  RETURN jsonb_build_object('template_id', v_tmpl_id, 'template_revision_id', v_rev_id, 'revision_no', v_rev_no, 'status', v_status);
END;
$$;

-- -----------------------------------------------------------------------------
-- 12. RPC: Save Drawing Metadata & Interactive Normalized Balloons
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_save_drawing_metadata(p_data JSONB)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_uid UUID := app_private.assert_plant_head();
  v_doc_id UUID;
BEGIN
  INSERT INTO public.engineering_documents (
    doc_type, doc_code, storage_bucket, storage_path, title, revision_code,
    mime_type, size_bytes, customer_id, part_id, operation_id,
    drawing_number, sheet_number, page_count, effective_from, original_filename,
    is_active, status, remarks, uploaded_by
  ) VALUES (
    COALESCE(p_data->>'doc_type', 'drawing'),
    NULLIF(trim(p_data->>'doc_code'),''),
    COALESCE(p_data->>'storage_bucket', 'engineering-drawings'),
    trim(p_data->>'storage_path'),
    trim(p_data->>'title'),
    COALESCE(NULLIF(trim(p_data->>'revision_code'),''), 'R01'),
    COALESCE(p_data->>'mime_type', 'image/png'),
    GREATEST(1, COALESCE((p_data->>'size_bytes')::bigint, 1)),
    NULLIF(p_data->>'customer_id','')::uuid,
    NULLIF(p_data->>'part_id','')::uuid,
    NULLIF(p_data->>'operation_id','')::uuid,
    NULLIF(trim(p_data->>'drawing_number'),''),
    COALESCE((p_data->>'sheet_number')::int, 1),
    COALESCE((p_data->>'page_count')::int, 1),
    NULLIF(p_data->>'effective_from','')::date,
    NULLIF(trim(p_data->>'original_filename'),''),
    COALESCE((p_data->>'is_active')::boolean, true),
    COALESCE(p_data->>'status', 'active'),
    NULLIF(trim(p_data->>'remarks'),''),
    v_uid
  )
  ON CONFLICT (storage_bucket, storage_path)
  DO UPDATE SET
    title = EXCLUDED.title,
    revision_code = EXCLUDED.revision_code,
    part_id = COALESCE(EXCLUDED.part_id, engineering_documents.part_id),
    operation_id = COALESCE(EXCLUDED.operation_id, engineering_documents.operation_id),
    drawing_number = COALESCE(EXCLUDED.drawing_number, engineering_documents.drawing_number),
    sheet_number = EXCLUDED.sheet_number,
    page_count = EXCLUDED.page_count,
    is_active = EXCLUDED.is_active,
    status = EXCLUDED.status,
    remarks = COALESCE(EXCLUDED.remarks, engineering_documents.remarks)
  RETURNING id INTO v_doc_id;

  IF (p_data->>'set_as_part_primary')::boolean IS TRUE AND NULLIF(p_data->>'part_id','') IS NOT NULL THEN
    IF COALESCE(p_data->>'doc_type', 'drawing') = 'drawing' THEN
      UPDATE public.parts
      SET drawing_doc_id = v_doc_id,
          drawing_number = COALESCE(NULLIF(trim(p_data->>'drawing_number'),''), drawing_number),
          current_revision = COALESCE(NULLIF(trim(p_data->>'revision_code'),''), current_revision),
          updated_at = now()
      WHERE id = (p_data->>'part_id')::uuid;
    ELSE
      UPDATE public.parts SET sop_doc_id = v_doc_id, updated_at = now()
      WHERE id = (p_data->>'part_id')::uuid;
    END IF;
  END IF;

  INSERT INTO public.audit_events (actor_user_id, actor_role, action, entity_type, entity_id, revised_value, reason)
  VALUES (v_uid, 'plant_head', 'DRAWING_METADATA_SAVED', 'engineering_document', v_doc_id::text, p_data, 'Engineering Document Upload');

  RETURN jsonb_build_object('id', v_doc_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_save_drawing_balloons(
  p_drawing_doc_id UUID,
  p_drawing_revision TEXT,
  p_page_no INT,
  p_balloons JSONB,
  p_status TEXT DEFAULT 'draft'
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_uid UUID := app_private.assert_plant_head();
  v_b JSONB;
  v_count INT := 0;
BEGIN
  IF p_status NOT IN ('draft', 'published') THEN
    RAISE EXCEPTION 'Invalid balloon status: %', p_status;
  END IF;

  DELETE FROM public.drawing_balloons
  WHERE drawing_doc_id = p_drawing_doc_id
    AND drawing_revision = p_drawing_revision
    AND page_no = p_page_no;

  FOR v_b IN SELECT * FROM jsonb_array_elements(COALESCE(p_balloons, '[]'::jsonb)) LOOP
    INSERT INTO public.drawing_balloons (
      drawing_doc_id, drawing_revision, template_revision_id, parameter_id,
      balloon_no, page_no, balloon_x, balloon_y, anchor_x, anchor_y,
      radius_norm, is_ctq, status, label_hint, created_by
    ) VALUES (
      p_drawing_doc_id,
      p_drawing_revision,
      NULLIF(v_b->>'template_revision_id','')::uuid,
      NULLIF(v_b->>'parameter_id','')::uuid,
      trim(v_b->>'balloon_no'),
      p_page_no,
      (v_b->>'balloon_x')::numeric(8,6),
      (v_b->>'balloon_y')::numeric(8,6),
      (v_b->>'anchor_x')::numeric(8,6),
      (v_b->>'anchor_y')::numeric(8,6),
      COALESCE((v_b->>'radius_norm')::numeric(6,5), 0.018),
      COALESCE((v_b->>'is_ctq')::boolean, false),
      p_status,
      NULLIF(trim(v_b->>'label_hint'),''),
      v_uid
    );
    v_count := v_count + 1;
  END LOOP;

  INSERT INTO public.audit_events (actor_user_id, actor_role, action, entity_type, entity_id, revised_value, reason)
  VALUES (v_uid, 'plant_head', 'BALLOONS_' || upper(p_status), 'drawing_balloons', p_drawing_doc_id::text,
          jsonb_build_object('revision', p_drawing_revision, 'page_no', p_page_no, 'count', v_count),
          'Interactive Balloon Editor');

  RETURN jsonb_build_object('saved', v_count, 'status', p_status);
END;
$$;

-- -----------------------------------------------------------------------------
-- 13. RPC: Atomic Transactional Master Workbook Import Commit
-- Processes ALL sheets in strict dependency order inside ONE transaction!
-- Any error rolls back the entire batch — zero partial corruption.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_commit_master_import_batch(p_payload JSONB)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_uid UUID := app_private.assert_plant_head();
  v_idem UUID := NULLIF(p_payload->>'idempotency_key','')::uuid;
  v_mode TEXT := COALESCE(p_payload->>'import_mode', 'insert_and_update');
  v_batch_id UUID;
  v_batch_code TEXT;
  v_inserted INT := 0;
  v_updated INT := 0;
  v_skipped INT := 0;
  v_row JSONB;
  v_tmp JSONB;
  v_bu_id UUID;
  v_cust_id UUID;
  v_part_id UUID;
  v_op_id UUID;
  v_po_id UUID;
  v_mach_id UUID;
  v_emp_id UUID;
  v_contr_id UUID;
  v_sheets JSONB := COALESCE(p_payload->'worksheets_processed', '[]'::jsonb);
  v_errors INT := 0;
BEGIN
  IF v_idem IS NOT NULL THEN
    SELECT id, batch_code INTO v_batch_id, v_batch_code
    FROM public.excel_import_batches WHERE idempotency_key = v_idem;
    IF v_batch_id IS NOT NULL THEN
      RETURN jsonb_build_object('idempotent_replay', true, 'batch_id', v_batch_id, 'batch_code', v_batch_code);
    END IF;
  END IF;

  v_batch_code := 'IMP-' || to_char(now() AT TIME ZONE 'Asia/Kolkata', 'YYYYMMDD-HH24MISS') || '-' || substr(gen_random_uuid()::text, 1, 4);

  INSERT INTO public.excel_import_batches (
    batch_code, target_master, filename, worksheet_name, workbook_version,
    import_mode, worksheets_processed, header_row, total_rows, status,
    imported_by, idempotency_key
  ) VALUES (
    v_batch_code,
    COALESCE(p_payload->>'target_master', 'COMPLETE_WORKBOOK'),
    COALESCE(p_payload->>'filename', 'VMIPL_ProTrack_Master_Data.xlsx'),
    COALESCE(p_payload->>'worksheet_name', 'ALL_SHEETS'),
    COALESCE(p_payload->>'workbook_version', '1.0'),
    v_mode, v_sheets,
    COALESCE((p_payload->>'header_row')::int, 1),
    COALESCE((p_payload->>'total_rows')::int, 0),
    'committed', v_uid, v_idem
  ) RETURNING id INTO v_batch_id;

  -- 1. Business Units (NEVER auto-activate inactive business units via Excel!)
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'business_units', '[]'::jsonb)) LOOP
    UPDATE public.business_units
    SET code = COALESCE(NULLIF(trim(v_row->>'code'),''), code),
        remarks = COALESCE(NULLIF(trim(v_row->>'remarks'),''), remarks),
        updated_by = v_uid, updated_at = now()
    WHERE lower(name) = lower(trim(v_row->>'name'));
    IF FOUND THEN v_updated := v_updated + 1; ELSE v_skipped := v_skipped + 1; END IF;
  END LOOP;

  -- 2. Contractors
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'contractors', '[]'::jsonb)) LOOP
    SELECT id INTO v_contr_id FROM public.contractors WHERE code = trim(v_row->>'code');
    IF v_contr_id IS NULL THEN
      IF v_mode = 'update_only' THEN v_skipped := v_skipped + 1; CONTINUE; END IF;
      INSERT INTO public.contractors (code, name, contact_person, phone, email, remarks, is_active)
      VALUES (trim(v_row->>'code'), trim(v_row->>'name'),
        NULLIF(trim(v_row->>'contact_person'),''), NULLIF(trim(v_row->>'phone'),''),
        NULLIF(trim(v_row->>'email'),''), NULLIF(trim(v_row->>'remarks'),''),
        lower(COALESCE(v_row->>'status','active')) <> 'inactive')
      RETURNING id INTO v_contr_id;
      INSERT INTO public.master_change_log (import_batch_id, entity_type, entity_id, entity_code, action, revised_value, changed_by)
      VALUES (v_batch_id, 'contractor', v_contr_id::text, trim(v_row->>'code'), 'insert', v_row, v_uid);
      v_inserted := v_inserted + 1;
    ELSIF v_mode = 'insert_only' THEN
      v_skipped := v_skipped + 1;
    ELSE
      UPDATE public.contractors
      SET name = COALESCE(NULLIF(trim(v_row->>'name'),''), name),
          contact_person = COALESCE(NULLIF(trim(v_row->>'contact_person'),''), contact_person),
          phone = COALESCE(NULLIF(trim(v_row->>'phone'),''), phone),
          email = COALESCE(NULLIF(trim(v_row->>'email'),''), email),
          is_active = CASE WHEN NULLIF(trim(v_row->>'status'),'') IS NOT NULL THEN lower(v_row->>'status') <> 'inactive' ELSE is_active END,
          updated_at = now()
      WHERE id = v_contr_id;
      v_updated := v_updated + 1;
    END IF;
  END LOOP;

  -- 3. Employees (TEXT code preserves leading zeros; ZERO PIN import!)
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'employees', '[]'::jsonb)) LOOP
    SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(trim(v_row->>'default_bu')) OR lower(code) = lower(trim(v_row->>'default_bu'));
    IF v_bu_id IS NULL THEN RAISE EXCEPTION 'Employee % references unknown Business Unit: %', v_row->>'employee_code', v_row->>'default_bu'; END IF;
    v_contr_id := NULL;
    IF lower(COALESCE(v_row->>'employment_type','direct')) = 'contract' THEN
      SELECT id INTO v_contr_id FROM public.contractors WHERE code = trim(v_row->>'contractor_code');
      IF v_contr_id IS NULL THEN RAISE EXCEPTION 'Contract employee % references unknown Contractor Code: %', v_row->>'employee_code', v_row->>'contractor_code'; END IF;
    END IF;
    SELECT id INTO v_emp_id FROM public.employees WHERE employee_code = trim(v_row->>'employee_code');
    IF v_emp_id IS NULL THEN
      IF v_mode = 'update_only' THEN v_skipped := v_skipped + 1; CONTINUE; END IF;
      INSERT INTO public.employees (employee_code, full_name, category, employment_type, contractor_id, default_bu_id, designation, joining_date, is_active, created_by)
      VALUES (trim(v_row->>'employee_code'), trim(v_row->>'full_name'),
        NULLIF(trim(v_row->>'category'),''), lower(COALESCE(v_row->>'employment_type','direct')),
        v_contr_id, v_bu_id, NULLIF(trim(v_row->>'designation'),''),
        NULLIF(trim(v_row->>'joining_date'),'')::date,
        lower(COALESCE(v_row->>'status','active')) <> 'inactive', v_uid)
      RETURNING id INTO v_emp_id;
      INSERT INTO public.employee_business_units (employee_id, business_unit_id, is_active)
      VALUES (v_emp_id, v_bu_id, true) ON CONFLICT DO NOTHING;
      INSERT INTO public.master_change_log (import_batch_id, entity_type, entity_id, entity_code, action, revised_value, changed_by)
      VALUES (v_batch_id, 'employee', v_emp_id::text, trim(v_row->>'employee_code'), 'insert', v_row, v_uid);
      v_inserted := v_inserted + 1;
    ELSIF v_mode = 'insert_only' THEN
      v_skipped := v_skipped + 1;
    ELSE
      UPDATE public.employees
      SET full_name = COALESCE(NULLIF(trim(v_row->>'full_name'),''), full_name),
          category = COALESCE(NULLIF(trim(v_row->>'category'),''), category),
          designation = COALESCE(NULLIF(trim(v_row->>'designation'),''), designation),
          default_bu_id = v_bu_id,
          contractor_id = v_contr_id,
          is_active = CASE WHEN NULLIF(trim(v_row->>'status'),'') IS NOT NULL THEN lower(v_row->>'status') <> 'inactive' ELSE is_active END,
          updated_at = now()
      WHERE id = v_emp_id;
      v_updated := v_updated + 1;
    END IF;
  END LOOP;

  -- 4. Employee BU Mapping
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'employee_bu_mappings', '[]'::jsonb)) LOOP
    SELECT id INTO v_emp_id FROM public.employees WHERE employee_code = trim(v_row->>'employee_code');
    SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(trim(v_row->>'business_unit')) OR lower(code) = lower(trim(v_row->>'business_unit'));
    IF v_emp_id IS NULL OR v_bu_id IS NULL THEN
      RAISE EXCEPTION 'Employee BU Mapping error: emp=% bu=%', v_row->>'employee_code', v_row->>'business_unit';
    END IF;
    INSERT INTO public.employee_business_units (employee_id, business_unit_id, effective_from, effective_until, is_active)
    VALUES (v_emp_id, v_bu_id,
      COALESCE(NULLIF(trim(v_row->>'effective_from'),'')::date, (now() AT TIME ZONE 'Asia/Kolkata')::date),
      NULLIF(trim(v_row->>'effective_until'),'')::date,
      lower(COALESCE(v_row->>'status','active')) <> 'inactive')
    ON CONFLICT (employee_id, business_unit_id, effective_from)
    DO UPDATE SET effective_until = EXCLUDED.effective_until, is_active = EXCLUDED.is_active;
    v_inserted := v_inserted + 1;
  END LOOP;

  -- 5. Customers
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'customers', '[]'::jsonb)) LOOP
    SELECT id INTO v_cust_id FROM public.customers WHERE code = trim(v_row->>'code');
    IF v_cust_id IS NULL THEN
      IF v_mode = 'update_only' THEN v_skipped := v_skipped + 1; CONTINUE; END IF;
      INSERT INTO public.customers (code, name, remarks, is_active)
      VALUES (trim(v_row->>'code'), trim(v_row->>'name'),
        NULLIF(trim(v_row->>'remarks'),''),
        lower(COALESCE(v_row->>'status','active')) <> 'inactive')
      RETURNING id INTO v_cust_id;
      INSERT INTO public.master_change_log (import_batch_id, entity_type, entity_id, entity_code, action, revised_value, changed_by)
      VALUES (v_batch_id, 'customer', v_cust_id::text, trim(v_row->>'code'), 'insert', v_row, v_uid);
      v_inserted := v_inserted + 1;
    ELSIF v_mode = 'insert_only' THEN
      v_skipped := v_skipped + 1;
    ELSE
      UPDATE public.customers
      SET name = COALESCE(NULLIF(trim(v_row->>'name'),''), name),
          is_active = CASE WHEN NULLIF(trim(v_row->>'status'),'') IS NOT NULL THEN lower(v_row->>'status') <> 'inactive' ELSE is_active END,
          updated_at = now()
      WHERE id = v_cust_id;
      v_updated := v_updated + 1;
    END IF;
  END LOOP;

  -- 6. Parts
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'parts', '[]'::jsonb)) LOOP
    SELECT id INTO v_cust_id FROM public.customers WHERE code = trim(v_row->>'customer_code');
    IF v_cust_id IS NULL THEN RAISE EXCEPTION 'Part % references unknown Customer Code: %', v_row->>'part_number', v_row->>'customer_code'; END IF;
    SELECT id INTO v_part_id FROM public.parts WHERE part_number = trim(v_row->>'part_number');
    IF v_part_id IS NULL THEN
      IF v_mode = 'update_only' THEN v_skipped := v_skipped + 1; CONTINUE; END IF;
      INSERT INTO public.parts (part_number, part_name, description, customer_id, drawing_number, current_revision, is_active)
      VALUES (trim(v_row->>'part_number'), trim(v_row->>'part_name'),
        NULLIF(trim(v_row->>'description'),''), v_cust_id,
        NULLIF(trim(v_row->>'drawing_number'),''),
        COALESCE(NULLIF(trim(v_row->>'drawing_revision'),''), 'R01'),
        lower(COALESCE(v_row->>'status','active')) <> 'inactive')
      RETURNING id INTO v_part_id;
      INSERT INTO public.master_change_log (import_batch_id, entity_type, entity_id, entity_code, action, revised_value, changed_by)
      VALUES (v_batch_id, 'part', v_part_id::text, trim(v_row->>'part_number'), 'insert', v_row, v_uid);
      v_inserted := v_inserted + 1;
    ELSIF v_mode = 'insert_only' THEN
      v_skipped := v_skipped + 1;
    ELSE
      UPDATE public.parts
      SET part_name = COALESCE(NULLIF(trim(v_row->>'part_name'),''), part_name),
          description = COALESCE(NULLIF(trim(v_row->>'description'),''), description),
          drawing_number = COALESCE(NULLIF(trim(v_row->>'drawing_number'),''), drawing_number),
          current_revision = COALESCE(NULLIF(trim(v_row->>'drawing_revision'),''), current_revision),
          is_active = CASE WHEN NULLIF(trim(v_row->>'status'),'') IS NOT NULL THEN lower(v_row->>'status') <> 'inactive' ELSE is_active END,
          updated_at = now()
      WHERE id = v_part_id;
      v_updated := v_updated + 1;
    END IF;
  END LOOP;

  -- 7. Operations
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'operations', '[]'::jsonb)) LOOP
    SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(trim(v_row->>'business_unit')) OR lower(code) = lower(trim(v_row->>'business_unit'));
    IF v_bu_id IS NULL THEN RAISE EXCEPTION 'Operation % references unknown BU: %', v_row->>'operation_code', v_row->>'business_unit'; END IF;
    SELECT id INTO v_op_id FROM public.operations WHERE business_unit_id = v_bu_id AND operation_code = trim(v_row->>'operation_code');
    IF v_op_id IS NULL THEN
      IF v_mode = 'update_only' THEN v_skipped := v_skipped + 1; CONTINUE; END IF;
      INSERT INTO public.operations (operation_code, operation_name, business_unit_id, description, is_active)
      VALUES (trim(v_row->>'operation_code'), trim(v_row->>'operation_name'), v_bu_id,
        NULLIF(trim(v_row->>'description'),''), lower(COALESCE(v_row->>'status','active')) <> 'inactive')
      RETURNING id INTO v_op_id;
      INSERT INTO public.master_change_log (import_batch_id, entity_type, entity_id, entity_code, action, revised_value, changed_by)
      VALUES (v_batch_id, 'operation', v_op_id::text, trim(v_row->>'operation_code'), 'insert', v_row, v_uid);
      v_inserted := v_inserted + 1;
    ELSIF v_mode = 'insert_only' THEN
      v_skipped := v_skipped + 1;
    ELSE
      UPDATE public.operations
      SET operation_name = COALESCE(NULLIF(trim(v_row->>'operation_name'),''), operation_name),
          description = COALESCE(NULLIF(trim(v_row->>'description'),''), description),
          is_active = CASE WHEN NULLIF(trim(v_row->>'status'),'') IS NOT NULL THEN lower(v_row->>'status') <> 'inactive' ELSE is_active END,
          updated_at = now()
      WHERE id = v_op_id;
      v_updated := v_updated + 1;
    END IF;
  END LOOP;

  -- 8. Machines
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'machines', '[]'::jsonb)) LOOP
    SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(trim(v_row->>'business_unit')) OR lower(code) = lower(trim(v_row->>'business_unit'));
    IF v_bu_id IS NULL THEN RAISE EXCEPTION 'Machine % references unknown BU: %', v_row->>'machine_code', v_row->>'business_unit'; END IF;
    SELECT id INTO v_mach_id FROM public.machines WHERE machine_number = trim(v_row->>'machine_code');
    IF v_mach_id IS NULL THEN
      IF v_mode = 'update_only' THEN v_skipped := v_skipped + 1; CONTINUE; END IF;
      INSERT INTO public.machines (machine_number, machine_name, business_unit_id, machine_type, is_active)
      VALUES (trim(v_row->>'machine_code'), trim(v_row->>'machine_name'), v_bu_id,
        NULLIF(trim(v_row->>'machine_type'),''), lower(COALESCE(v_row->>'status','active')) <> 'inactive')
      RETURNING id INTO v_mach_id;
      INSERT INTO public.master_change_log (import_batch_id, entity_type, entity_id, entity_code, action, revised_value, changed_by)
      VALUES (v_batch_id, 'machine', v_mach_id::text, trim(v_row->>'machine_code'), 'insert', v_row, v_uid);
      v_inserted := v_inserted + 1;
    ELSIF v_mode = 'insert_only' THEN
      v_skipped := v_skipped + 1;
    ELSE
      UPDATE public.machines
      SET machine_name = COALESCE(NULLIF(trim(v_row->>'machine_name'),''), machine_name),
          machine_type = COALESCE(NULLIF(trim(v_row->>'machine_type'),''), machine_type),
          is_active = CASE WHEN NULLIF(trim(v_row->>'status'),'') IS NOT NULL THEN lower(v_row->>'status') <> 'inactive' ELSE is_active END,
          updated_at = now()
      WHERE id = v_mach_id;
      v_updated := v_updated + 1;
    END IF;
  END LOOP;

  -- 9. Machine Operations
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'machine_operations', '[]'::jsonb)) LOOP
    SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(trim(v_row->>'business_unit')) OR lower(code) = lower(trim(v_row->>'business_unit'));
    SELECT id INTO v_mach_id FROM public.machines WHERE machine_number = trim(v_row->>'machine_code');
    SELECT id INTO v_op_id FROM public.operations WHERE business_unit_id = v_bu_id AND operation_code = trim(v_row->>'operation_code');
    IF v_mach_id IS NULL OR v_op_id IS NULL THEN
      RAISE EXCEPTION 'Machine Operation mapping error: machine=% op=%', v_row->>'machine_code', v_row->>'operation_code';
    END IF;
    INSERT INTO public.machine_operations (machine_id, operation_id, is_active)
    VALUES (v_mach_id, v_op_id, lower(COALESCE(v_row->>'status','active')) <> 'inactive')
    ON CONFLICT (machine_id, operation_id) DO UPDATE SET is_active = EXCLUDED.is_active;
    v_inserted := v_inserted + 1;
  END LOOP;

  -- 10. Part Operations
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'part_operations', '[]'::jsonb)) LOOP
    SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(trim(v_row->>'business_unit')) OR lower(code) = lower(trim(v_row->>'business_unit'));
    SELECT id INTO v_part_id FROM public.parts WHERE part_number = trim(v_row->>'part_number');
    SELECT id INTO v_op_id FROM public.operations WHERE business_unit_id = v_bu_id AND operation_code = trim(v_row->>'operation_code');
    IF v_part_id IS NULL OR v_op_id IS NULL THEN
      RAISE EXCEPTION 'Part Operation error: part=% op=%', v_row->>'part_number', v_row->>'operation_code';
    END IF;
    INSERT INTO public.part_operations (part_id, business_unit_id, operation_id, sequence_no, effective_from, effective_until, is_active)
    VALUES (v_part_id, v_bu_id, v_op_id,
      COALESCE(NULLIF(trim(v_row->>'sequence_no'),'')::int, 10),
      NULLIF(trim(v_row->>'effective_from'),'')::date,
      NULLIF(trim(v_row->>'effective_until'),'')::date,
      lower(COALESCE(v_row->>'status','active')) <> 'inactive')
    ON CONFLICT (part_id, business_unit_id, operation_id)
    DO UPDATE SET sequence_no = EXCLUDED.sequence_no, is_active = EXCLUDED.is_active, updated_at = now();
    v_inserted := v_inserted + 1;
  END LOOP;

  -- 11. Part Machine Mapping
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'part_machine_mappings', '[]'::jsonb)) LOOP
    SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(trim(v_row->>'business_unit')) OR lower(code) = lower(trim(v_row->>'business_unit'));
    SELECT id INTO v_part_id FROM public.parts WHERE part_number = trim(v_row->>'part_number');
    SELECT id INTO v_op_id FROM public.operations WHERE business_unit_id = v_bu_id AND operation_code = trim(v_row->>'operation_code');
    SELECT id INTO v_mach_id FROM public.machines WHERE machine_number = trim(v_row->>'machine_code');
    SELECT id INTO v_po_id FROM public.part_operations WHERE part_id = v_part_id AND business_unit_id = v_bu_id AND operation_id = v_op_id;
    IF v_po_id IS NULL OR v_mach_id IS NULL THEN
      RAISE EXCEPTION 'Part Machine Mapping error: part=% op=% machine=%', v_row->>'part_number', v_row->>'operation_code', v_row->>'machine_code';
    END IF;
    INSERT INTO public.part_operation_machines (part_operation_id, machine_id, is_active)
    VALUES (v_po_id, v_mach_id, lower(COALESCE(v_row->>'status','active')) <> 'inactive')
    ON CONFLICT (part_operation_id, machine_id) DO UPDATE SET is_active = EXCLUDED.is_active;
    v_inserted := v_inserted + 1;
  END LOOP;

  -- 12. Piece Rates (effective-dated revision; never recalculates history!)
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'piece_rates', '[]'::jsonb)) LOOP
    SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(trim(v_row->>'business_unit')) OR lower(code) = lower(trim(v_row->>'business_unit'));
    SELECT id INTO v_part_id FROM public.parts WHERE part_number = trim(v_row->>'part_number');
    SELECT id INTO v_op_id FROM public.operations WHERE business_unit_id = v_bu_id AND operation_code = trim(v_row->>'operation_code');
    SELECT id INTO v_po_id FROM public.part_operations WHERE part_id = v_part_id AND business_unit_id = v_bu_id AND operation_id = v_op_id;
    IF v_po_id IS NULL THEN
      RAISE EXCEPTION 'Piece Rate references unmapped Part-Operation: part=% op=%', v_row->>'part_number', v_row->>'operation_code';
    END IF;
    -- Skip exact unchanged current rate so round-trip re-upload creates 0 dupes!
    IF EXISTS (
      SELECT 1 FROM public.piece_rate_revisions prr
      WHERE prr.part_operation_id = v_po_id
        AND prr.rate_per_piece = (v_row->>'rate_per_piece')::numeric(14,4)
        AND prr.effective_from = COALESCE(NULLIF(trim(v_row->>'effective_from'),'')::date, prr.effective_from)
    ) THEN
      v_skipped := v_skipped + 1;
      CONTINUE;
    END IF;
    v_tmp := public.fn_upsert_master_record('piece_rate', jsonb_build_object(
      'part_operation_id', v_po_id,
      'rate_per_piece', v_row->>'rate_per_piece',
      'effective_from', v_row->>'effective_from',
      'effective_until', v_row->>'effective_until',
      'reason', COALESCE(NULLIF(trim(v_row->>'reason'),''), 'Excel Batch ' || v_batch_code)
    ));
    v_inserted := v_inserted + 1;
  END LOOP;

  -- 13. Instruments
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'measuring_instruments', '[]'::jsonb)) LOOP
    v_tmp := public.fn_upsert_master_record('instrument', jsonb_build_object(
      'code', v_row->>'code', 'name', v_row->>'name',
      'instrument_type', v_row->>'instrument_type',
      'measuring_range', v_row->>'measuring_range',
      'least_count', v_row->>'least_count', 'unit', v_row->>'unit',
      'calibration_due_date', v_row->>'calibration_due_date',
      'is_active', lower(COALESCE(v_row->>'status','active')) <> 'inactive'
    ));
    IF (v_tmp->>'action') = 'insert' THEN v_inserted := v_inserted + 1; ELSE v_updated := v_updated + 1; END IF;
  END LOOP;

  -- 14. Rejection & Rework Reasons
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'rejection_reasons', '[]'::jsonb)) LOOP
    SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(trim(v_row->>'business_unit')) OR lower(code) = lower(trim(v_row->>'business_unit'));
    v_tmp := public.fn_upsert_master_record('rejection_reason', jsonb_build_object(
      'code', v_row->>'code', 'reason_text', v_row->>'reason_text',
      'business_unit_id', v_bu_id, 'is_active', lower(COALESCE(v_row->>'status','active')) <> 'inactive'
    ));
    IF (v_tmp->>'action') = 'insert' THEN v_inserted := v_inserted + 1; ELSE v_updated := v_updated + 1; END IF;
  END LOOP;

  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'rework_reasons', '[]'::jsonb)) LOOP
    SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(trim(v_row->>'business_unit')) OR lower(code) = lower(trim(v_row->>'business_unit'));
    v_tmp := public.fn_upsert_master_record('rework_reason', jsonb_build_object(
      'code', v_row->>'code', 'reason_text', v_row->>'reason_text',
      'business_unit_id', v_bu_id, 'is_active', lower(COALESCE(v_row->>'status','active')) <> 'inactive'
    ));
    IF (v_tmp->>'action') = 'insert' THEN v_inserted := v_inserted + 1; ELSE v_updated := v_updated + 1; END IF;
  END LOOP;

  -- 15. Production Groups (already validated to sum to 100.00%!)
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'production_groups', '[]'::jsonb)) LOOP
    SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(trim(v_row->>'business_unit')) OR lower(code) = lower(trim(v_row->>'business_unit'));
    v_po_id := NULL;
    IF NULLIF(trim(v_row->>'part_number'),'') IS NOT NULL AND NULLIF(trim(v_row->>'operation_code'),'') IS NOT NULL THEN
      SELECT po.id INTO v_po_id
      FROM public.part_operations po
      JOIN public.parts p ON p.id = po.part_id
      JOIN public.operations o ON o.id = po.operation_id
      WHERE p.part_number = trim(v_row->>'part_number')
        AND o.operation_code = trim(v_row->>'operation_code')
        AND po.business_unit_id = v_bu_id
      LIMIT 1;
    END IF;
    v_tmp := public.fn_upsert_production_group(jsonb_build_object(
      'group_code', v_row->>'group_code',
      'group_name', v_row->>'group_name',
      'business_unit_id', v_bu_id,
      'part_operation_id', v_po_id,
      'effective_from', v_row->>'effective_from',
      'effective_until', v_row->>'effective_until',
      'is_active', lower(COALESCE(v_row->>'status','active')) <> 'inactive',
      'members', (
        SELECT jsonb_agg(jsonb_build_object(
          'employee_id', e.id,
          'percentage_bps', (m->>'percentage_bps')::int
        ))
        FROM jsonb_array_elements(v_row->'members') AS m
        JOIN public.employees e ON e.employee_code = trim(m->>'employee_code')
      )
    ));
    v_inserted := v_inserted + 1;
  END LOOP;

  -- 15b. FPI Templates & Parameters
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'fpi_templates', '[]'::jsonb)) LOOP
    SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(trim(v_row->>'business_unit')) OR lower(code) = lower(trim(v_row->>'business_unit'));
    SELECT id INTO v_part_id FROM public.parts WHERE part_number = trim(v_row->>'part_number');
    SELECT id INTO v_op_id FROM public.operations WHERE business_unit_id = v_bu_id AND operation_code = trim(v_row->>'operation_code');
    SELECT id INTO v_po_id FROM public.part_operations WHERE part_id = v_part_id AND business_unit_id = v_bu_id AND operation_id = v_op_id;
    IF v_po_id IS NULL THEN
      RAISE EXCEPTION 'FPI Template % references unmapped Part-Operation: part=% op=%', v_row->>'template_code', v_row->>'part_number', v_row->>'operation_code';
    END IF;
    v_tmp := public.fn_upsert_fpi_template_with_params(jsonb_build_object(
      'template_code', v_row->>'template_code',
      'part_operation_id', v_po_id,
      'title', COALESCE(NULLIF(trim(v_row->>'template_name'),''), v_row->>'template_code'),
      'drawing_revision', COALESCE(NULLIF(trim(v_row->>'drawing_revision'),''), 'R01'),
      'effective_from', v_row->>'effective_date',
      'status', CASE WHEN lower(COALESCE(v_row->>'status','published')) = 'draft' THEN 'draft' ELSE 'published' END,
      'parameters', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
          'sequence_no', COALESCE((pm->>'sequence_no')::int, 10),
          'param_no', pm->>'param_code',
          'balloon_no', pm->>'balloon_no',
          'param_name', pm->>'param_name',
          'observation_type', COALESCE(NULLIF(lower(pm->>'inspection_type'),''), 'numeric'),
          'tolerance_mode', COALESCE(NULLIF(pm->>'tolerance_mode',''), 'bilateral'),
          'nominal_value', pm->>'nominal_value',
          'lower_tolerance', pm->>'lower_tolerance',
          'upper_tolerance', pm->>'upper_tolerance',
          'min_limit', pm->>'min_limit',
          'max_limit', pm->>'max_limit',
          'unit', pm->>'unit',
          'decimal_precision', COALESCE(NULLIF(pm->>'decimal_precision','')::int, 2),
          'instrument_id', (SELECT mi.id FROM public.measuring_instruments mi WHERE mi.code = trim(pm->>'instrument_code') LIMIT 1),
          'inspection_method', pm->>'instructions',
          'is_ctq', lower(COALESCE(pm->>'ctq','no')) IN ('yes','true','1','y'),
          'is_mandatory', lower(COALESCE(pm->>'mandatory','yes')) NOT IN ('no','false','0','n'),
          'drawing_page', COALESCE(NULLIF(pm->>'drawing_page','')::int, 1),
          'drawing_filename', pm->>'drawing_filename'
        ))
        FROM jsonb_array_elements(COALESCE(v_row->'parameters', '[]'::jsonb)) AS pm
      ), '[]'::jsonb)
    ));
    v_inserted := v_inserted + 1;
  END LOOP;

  -- 15c. Drawing Metadata References (files uploaded separately via ZIP or Drawing Upload!)
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'drawings', '[]'::jsonb)) LOOP
    SELECT id INTO v_cust_id FROM public.customers WHERE code = trim(v_row->>'customer_code');
    SELECT id INTO v_part_id FROM public.parts WHERE part_number = trim(v_row->>'part_number');
    SELECT id INTO v_op_id FROM public.operations WHERE operation_code = trim(v_row->>'operation_code') LIMIT 1;
    IF v_part_id IS NOT NULL AND NULLIF(trim(v_row->>'drawing_filename'),'') IS NOT NULL THEN
      INSERT INTO public.engineering_documents (
        doc_type, storage_bucket, storage_path, title, revision_code,
        mime_type, size_bytes, customer_id, part_id, operation_id,
        drawing_number, sheet_number, effective_from, original_filename,
        is_active, status, uploaded_by
      ) VALUES (
        'drawing', 'engineering-drawings',
        'pending/' || trim(v_row->>'part_number') || '/' || trim(v_row->>'drawing_filename'),
        COALESCE(NULLIF(trim(v_row->>'drawing_number'),''), trim(v_row->>'part_number')) || ' ' || COALESCE(NULLIF(trim(v_row->>'drawing_revision'),''), 'R01'),
        COALESCE(NULLIF(trim(v_row->>'drawing_revision'),''), 'R01'),
        CASE
          WHEN lower(v_row->>'drawing_filename') LIKE '%.pdf' THEN 'application/pdf'
          WHEN lower(v_row->>'drawing_filename') LIKE '%.jpg' OR lower(v_row->>'drawing_filename') LIKE '%.jpeg' THEN 'image/jpeg'
          WHEN lower(v_row->>'drawing_filename') LIKE '%.webp' THEN 'image/webp'
          ELSE 'image/png'
        END,
        1, v_cust_id, v_part_id, v_op_id,
        NULLIF(trim(v_row->>'drawing_number'),''),
        COALESCE(NULLIF(trim(v_row->>'sheet_number'),'')::int, 1),
        NULLIF(trim(v_row->>'effective_date'),'')::date,
        trim(v_row->>'drawing_filename'),
        lower(COALESCE(v_row->>'status','active')) <> 'inactive',
        'draft', v_uid
      ) ON CONFLICT (storage_bucket, storage_path) DO NOTHING;
      v_inserted := v_inserted + 1;
    END IF;
  END LOOP;

  -- 15d. SOP Document Metadata References
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'sop_documents', '[]'::jsonb)) LOOP
    SELECT id INTO v_cust_id FROM public.customers WHERE code = trim(v_row->>'customer_code');
    SELECT id INTO v_part_id FROM public.parts WHERE part_number = trim(v_row->>'part_number');
    SELECT id INTO v_op_id FROM public.operations WHERE operation_code = trim(v_row->>'operation_code') LIMIT 1;
    IF NULLIF(trim(v_row->>'filename'),'') IS NOT NULL THEN
      INSERT INTO public.engineering_documents (
        doc_type, doc_code, storage_bucket, storage_path, title, revision_code,
        mime_type, size_bytes, customer_id, part_id, operation_id,
        effective_from, original_filename, is_active, status, uploaded_by
      ) VALUES (
        'sop', NULLIF(trim(v_row->>'doc_code'),''), 'sop-documents',
        'pending/sop/' || trim(v_row->>'filename'),
        COALESCE(NULLIF(trim(v_row->>'doc_name'),''), trim(v_row->>'filename')),
        COALESCE(NULLIF(trim(v_row->>'revision'),''), 'R01'),
        'application/pdf', 1, v_cust_id, v_part_id, v_op_id,
        NULLIF(trim(v_row->>'effective_date'),'')::date,
        trim(v_row->>'filename'),
        lower(COALESCE(v_row->>'status','active')) <> 'inactive',
        'draft', v_uid
      ) ON CONFLICT (storage_bucket, storage_path) DO NOTHING;
      v_inserted := v_inserted + 1;
    END IF;
  END LOOP;

  -- 16. Proposed Management Users & Supervisor Mappings (STAGED ONLY — zero auto privilege escalation!)
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'management_users', '[]'::jsonb)) LOOP
    INSERT INTO public.proposed_management_accounts (
      import_batch_id, full_name, email, designation, proposed_role, proposed_bu_name, entry_type
    ) VALUES (
      v_batch_id, COALESCE(v_row->>'name',''), trim(v_row->>'email'),
      NULLIF(trim(v_row->>'designation'),''), COALESCE(v_row->>'proposed_role',''),
      NULLIF(trim(v_row->>'proposed_bu'),''), 'user'
    );
    v_inserted := v_inserted + 1;
  END LOOP;

  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'supervisor_mappings', '[]'::jsonb)) LOOP
    INSERT INTO public.proposed_management_accounts (
      import_batch_id, full_name, email, proposed_role, proposed_bu_name,
      effective_from, effective_until, entry_type
    ) VALUES (
      v_batch_id, COALESCE(v_row->>'email',''), trim(v_row->>'email'),
      COALESCE(v_row->>'supervisor_role',''), trim(v_row->>'business_unit'),
      NULLIF(trim(v_row->>'effective_from'),'')::date,
      NULLIF(trim(v_row->>'effective_until'),'')::date, 'supervisor_mapping'
    );
    v_inserted := v_inserted + 1;
  END LOOP;

  UPDATE public.excel_import_batches
  SET inserted_count = v_inserted,
      updated_count = v_updated,
      skipped_count = v_skipped,
      error_count = v_errors,
      summary_json = jsonb_build_object(
        'batch_code', v_batch_code, 'inserted', v_inserted,
        'updated', v_updated, 'skipped', v_skipped, 'errors', v_errors
      )
  WHERE id = v_batch_id;

  INSERT INTO public.audit_events (actor_user_id, actor_role, action, entity_type, entity_id, revised_value, reason)
  VALUES (v_uid, 'plant_head', 'EXCEL_IMPORT_COMMITTED', 'excel_import_batch', v_batch_id::text,
          jsonb_build_object('batch_code', v_batch_code, 'inserted', v_inserted, 'updated', v_updated, 'skipped', v_skipped),
          'Centralized Excel Master Import');

  RETURN jsonb_build_object(
    'batch_id', v_batch_id, 'batch_code', v_batch_code,
    'inserted', v_inserted, 'updated', v_updated, 'skipped', v_skipped
  );
END;
$$;

-- -----------------------------------------------------------------------------
-- 14. RPC: Controlled Import Batch Reversal (Unreferenced newly inserted rows only!)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_reverse_import_batch(p_batch_id UUID, p_reason TEXT)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_uid UUID := app_private.assert_plant_head();
  v_log RECORD;
  v_deactivated INT := 0;
BEGIN
  IF NULLIF(trim(p_reason), '') IS NULL THEN
    RAISE EXCEPTION 'Audit reason is required to reverse an import batch';
  END IF;
  IF EXISTS (SELECT 1 FROM public.excel_import_batches WHERE id = p_batch_id AND reversed_at IS NOT NULL) THEN
    RAISE EXCEPTION 'Import batch has already been reversed';
  END IF;

  FOR v_log IN
    SELECT * FROM public.master_change_log
    WHERE import_batch_id = p_batch_id AND action = 'insert'
    ORDER BY created_at DESC
  LOOP
    CASE v_log.entity_type
      WHEN 'part' THEN
        IF NOT EXISTS (SELECT 1 FROM public.production_jobs WHERE part_id = v_log.entity_id::uuid) THEN
          UPDATE public.parts SET is_active = false, updated_at = now() WHERE id = v_log.entity_id::uuid;
          v_deactivated := v_deactivated + 1;
        END IF;
      WHEN 'employee' THEN
        IF NOT EXISTS (SELECT 1 FROM public.production_jobs WHERE started_by_employee_id = v_log.entity_id::uuid) THEN
          UPDATE public.employees SET is_active = false, updated_at = now() WHERE id = v_log.entity_id::uuid;
          v_deactivated := v_deactivated + 1;
        END IF;
      WHEN 'customer' THEN
        IF NOT EXISTS (SELECT 1 FROM public.parts WHERE customer_id = v_log.entity_id::uuid AND is_active) THEN
          UPDATE public.customers SET is_active = false, updated_at = now() WHERE id = v_log.entity_id::uuid;
          v_deactivated := v_deactivated + 1;
        END IF;
      WHEN 'contractor' THEN
        IF NOT EXISTS (SELECT 1 FROM public.employees WHERE contractor_id = v_log.entity_id::uuid AND is_active) THEN
          UPDATE public.contractors SET is_active = false, updated_at = now() WHERE id = v_log.entity_id::uuid;
          v_deactivated := v_deactivated + 1;
        END IF;
      WHEN 'operation' THEN
        IF NOT EXISTS (SELECT 1 FROM public.production_jobs WHERE operation_id = v_log.entity_id::uuid) THEN
          UPDATE public.operations SET is_active = false, updated_at = now() WHERE id = v_log.entity_id::uuid;
          v_deactivated := v_deactivated + 1;
        END IF;
      WHEN 'machine' THEN
        IF NOT EXISTS (SELECT 1 FROM public.production_jobs WHERE machine_id = v_log.entity_id::uuid) THEN
          UPDATE public.machines SET is_active = false, updated_at = now() WHERE id = v_log.entity_id::uuid;
          v_deactivated := v_deactivated + 1;
        END IF;
      ELSE NULL;
    END CASE;
  END LOOP;

  UPDATE public.excel_import_batches
  SET reversed_at = now(), reversed_by = v_uid, reversal_reason = trim(p_reason)
  WHERE id = p_batch_id;

  INSERT INTO public.audit_events (actor_user_id, actor_role, action, entity_type, entity_id, reason, revised_value)
  VALUES (v_uid, 'plant_head', 'EXCEL_IMPORT_REVERSED', 'excel_import_batch', p_batch_id::text, trim(p_reason),
          jsonb_build_object('deactivated_count', v_deactivated));

  RETURN jsonb_build_object('reversed', true, 'deactivated_count', v_deactivated);
END;
$$;

-- -----------------------------------------------------------------------------
-- 15. Strict Function Privilege Grants
-- -----------------------------------------------------------------------------
REVOKE ALL ON FUNCTION app_private.assert_plant_head() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_get_pin_setup_pending_employees() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_get_master_readiness() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_stage3_get_master_snapshot() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_upsert_master_record(TEXT, JSONB) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_upsert_production_group(JSONB) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_upsert_fpi_template_with_params(JSONB) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_save_drawing_metadata(JSONB) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_save_drawing_balloons(UUID, TEXT, INT, JSONB, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_commit_master_import_batch(JSONB) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_reverse_import_batch(UUID, TEXT) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.fn_get_pin_setup_pending_employees() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_get_master_readiness() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_stage3_get_master_snapshot() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_upsert_master_record(TEXT, JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_upsert_production_group(JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_upsert_fpi_template_with_params(JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_save_drawing_metadata(JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_save_drawing_balloons(UUID, TEXT, INT, JSONB, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_commit_master_import_batch(JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_reverse_import_batch(UUID, TEXT) TO authenticated;
