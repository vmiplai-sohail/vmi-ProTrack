-- =============================================================================
-- VMIPL ProTrack — Migration 002: Manufacturing Masters, Rates, Groups & Reasons
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.customers (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- NOTE: Zero photography columns required in Phase 1. Engineering drawings & SOPs only.
CREATE TABLE IF NOT EXISTS public.engineering_documents (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  doc_type TEXT NOT NULL CHECK (doc_type IN ('drawing', 'sop')),
  storage_bucket TEXT NOT NULL,
  storage_path TEXT NOT NULL,
  title TEXT NOT NULL,
  revision_code TEXT NOT NULL DEFAULT 'R01',
  mime_type TEXT NOT NULL,
  size_bytes BIGINT NOT NULL CHECK (size_bytes > 0),
  uploaded_by UUID REFERENCES public.management_profiles(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (storage_bucket, storage_path)
);

CREATE TABLE IF NOT EXISTS public.parts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  part_number TEXT NOT NULL UNIQUE CHECK (length(trim(part_number)) > 0),
  part_name TEXT NOT NULL,
  description TEXT,
  customer_id UUID NOT NULL REFERENCES public.customers(id) ON DELETE RESTRICT,
  drawing_number TEXT,
  current_revision TEXT NOT NULL DEFAULT 'R01',
  drawing_doc_id UUID REFERENCES public.engineering_documents(id),
  sop_doc_id UUID REFERENCES public.engineering_documents(id),
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_parts_customer ON public.parts(customer_id);
CREATE INDEX IF NOT EXISTS idx_parts_active_number ON public.parts(part_number) WHERE is_active;

CREATE TABLE IF NOT EXISTS public.part_revisions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  part_id UUID NOT NULL REFERENCES public.parts(id) ON DELETE RESTRICT,
  revision_code TEXT NOT NULL,
  drawing_number TEXT,
  drawing_doc_id UUID REFERENCES public.engineering_documents(id),
  effective_from DATE NOT NULL,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_by UUID REFERENCES public.management_profiles(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (part_id, revision_code)
);

CREATE TABLE IF NOT EXISTS public.operations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  operation_code TEXT NOT NULL,
  operation_name TEXT NOT NULL,
  business_unit_id UUID NOT NULL REFERENCES public.business_units(id) ON DELETE RESTRICT,
  description TEXT,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (business_unit_id, operation_code)
);

CREATE TABLE IF NOT EXISTS public.part_operations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  part_id UUID NOT NULL REFERENCES public.parts(id) ON DELETE RESTRICT,
  business_unit_id UUID NOT NULL REFERENCES public.business_units(id) ON DELETE RESTRICT,
  operation_id UUID NOT NULL REFERENCES public.operations(id) ON DELETE RESTRICT,
  sequence_no INT NOT NULL DEFAULT 10 CHECK (sequence_no > 0),
  standard_cycle_time_sec INT CHECK (standard_cycle_time_sec IS NULL OR standard_cycle_time_sec > 0),
  output_per_cycle INT CHECK (output_per_cycle IS NULL OR output_per_cycle > 0),
  inspection_required BOOLEAN NOT NULL DEFAULT true,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (part_id, business_unit_id, operation_id)
);

CREATE INDEX IF NOT EXISTS idx_part_ops_lookup ON public.part_operations(part_id, business_unit_id) WHERE is_active;

CREATE TABLE IF NOT EXISTS public.machines (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  machine_number TEXT NOT NULL UNIQUE,
  machine_name TEXT NOT NULL,
  business_unit_id UUID NOT NULL REFERENCES public.business_units(id) ON DELETE RESTRICT,
  machine_type TEXT,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.machine_operations (
  machine_id UUID NOT NULL REFERENCES public.machines(id) ON DELETE CASCADE,
  operation_id UUID NOT NULL REFERENCES public.operations(id) ON DELETE CASCADE,
  is_active BOOLEAN NOT NULL DEFAULT true,
  PRIMARY KEY (machine_id, operation_id)
);

-- Shifts (Day 08:00-20:00 IST, Night 20:00-08:00 IST next day)
CREATE TABLE IF NOT EXISTS public.shifts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code TEXT NOT NULL UNIQUE CHECK (code IN ('DAY', 'NIGHT')),
  name TEXT NOT NULL,
  start_time_ist TIME NOT NULL,
  end_time_ist TIME NOT NULL,
  crosses_midnight BOOLEAN NOT NULL DEFAULT false,
  is_active BOOLEAN NOT NULL DEFAULT true
);

-- Piece Rates (PER NOS ONLY, effective-dated, exact NUMERIC(14,4) supporting fractional rupee rates)
CREATE TABLE IF NOT EXISTS public.piece_rates (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  part_operation_id UUID NOT NULL UNIQUE REFERENCES public.part_operations(id) ON DELETE RESTRICT,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.piece_rate_revisions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  piece_rate_id UUID NOT NULL REFERENCES public.piece_rates(id) ON DELETE RESTRICT,
  part_operation_id UUID NOT NULL REFERENCES public.part_operations(id) ON DELETE RESTRICT,
  rate_per_piece NUMERIC(14, 4) NOT NULL CHECK (rate_per_piece > 0),
  payment_unit TEXT NOT NULL DEFAULT 'PER_NOS' CHECK (payment_unit = 'PER_NOS'),
  revision_no INT NOT NULL CHECK (revision_no > 0),
  effective_from DATE NOT NULL,
  effective_until DATE,
  reason TEXT NOT NULL,
  created_by UUID REFERENCES public.management_profiles(id),
  approved_by UUID REFERENCES public.management_profiles(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (effective_until IS NULL OR effective_until >= effective_from),
  UNIQUE (piece_rate_id, revision_no),
  -- Prevent overlapping effective date ranges for the same part-operation!
  EXCLUDE USING gist (
    part_operation_id WITH =,
    daterange(effective_from, COALESCE(effective_until, 'infinity'::date), '[]') WITH &&
  )
);

-- Production Groups & Revisions (must total EXACTLY 100.00% = 10000 bps)
CREATE TABLE IF NOT EXISTS public.production_groups (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  group_code TEXT NOT NULL UNIQUE,
  group_name TEXT NOT NULL,
  business_unit_id UUID NOT NULL REFERENCES public.business_units(id) ON DELETE RESTRICT,
  part_operation_id UUID REFERENCES public.part_operations(id) ON DELETE RESTRICT,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.group_revisions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id UUID NOT NULL REFERENCES public.production_groups(id) ON DELETE RESTRICT,
  revision_no INT NOT NULL CHECK (revision_no > 0),
  effective_from DATE NOT NULL,
  effective_until DATE,
  designated_submitter_employee_id UUID NOT NULL REFERENCES public.employees(id),
  total_percentage_bps INT NOT NULL CHECK (total_percentage_bps = 10000),
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_by UUID REFERENCES public.management_profiles(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (effective_until IS NULL OR effective_until >= effective_from),
  UNIQUE (group_id, revision_no)
);

CREATE TABLE IF NOT EXISTS public.group_members (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  group_revision_id UUID NOT NULL REFERENCES public.group_revisions(id) ON DELETE RESTRICT,
  employee_id UUID NOT NULL REFERENCES public.employees(id) ON DELETE RESTRICT,
  percentage_bps INT NOT NULL CHECK (percentage_bps > 0 AND percentage_bps <= 10000),
  UNIQUE (group_revision_id, employee_id)
);

-- Deferred constraint trigger verifying group member percentages sum to exactly 10000 bps (100.00%)
CREATE OR REPLACE FUNCTION app_private.fn_check_group_sum()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private AS $$
DECLARE
  v_rev_id UUID;
  v_sum INT;
BEGIN
  v_rev_id := COALESCE(NEW.group_revision_id, OLD.group_revision_id);
  SELECT COALESCE(SUM(percentage_bps), 0) INTO v_sum
  FROM public.group_members WHERE group_revision_id = v_rev_id;
  IF v_sum <> 10000 THEN
    RAISE EXCEPTION 'Group distribution for revision % must sum to exactly 10000 bps (100.00%%); got % bps', v_rev_id, v_sum;
  END IF;
  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_group_members_sum ON public.group_members;
CREATE CONSTRAINT TRIGGER trg_group_members_sum
  AFTER INSERT OR UPDATE OR DELETE ON public.group_members
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW EXECUTE FUNCTION app_private.fn_check_group_sum();

-- Quality Masters
CREATE TABLE IF NOT EXISTS public.measuring_instruments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  calibration_due_date DATE,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.rejection_reasons (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code TEXT NOT NULL UNIQUE,
  reason_text TEXT NOT NULL,
  business_unit_id UUID REFERENCES public.business_units(id),
  is_active BOOLEAN NOT NULL DEFAULT true
);

CREATE TABLE IF NOT EXISTS public.rework_reasons (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code TEXT NOT NULL UNIQUE,
  reason_text TEXT NOT NULL,
  business_unit_id UUID REFERENCES public.business_units(id),
  is_active BOOLEAN NOT NULL DEFAULT true
);

-- FPI Templates & Parameters
CREATE TABLE IF NOT EXISTS public.inspection_templates (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  template_code TEXT NOT NULL UNIQUE,
  part_operation_id UUID NOT NULL REFERENCES public.part_operations(id) ON DELETE RESTRICT,
  title TEXT NOT NULL,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.inspection_template_revisions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  template_id UUID NOT NULL REFERENCES public.inspection_templates(id) ON DELETE RESTRICT,
  revision_no INT NOT NULL CHECK (revision_no > 0),
  drawing_revision TEXT NOT NULL,
  drawing_doc_id UUID REFERENCES public.engineering_documents(id),
  effective_from DATE NOT NULL,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_by UUID REFERENCES public.management_profiles(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (template_id, revision_no)
);

CREATE TABLE IF NOT EXISTS public.inspection_parameters (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  template_revision_id UUID NOT NULL REFERENCES public.inspection_template_revisions(id) ON DELETE RESTRICT,
  param_no TEXT NOT NULL,
  balloon_no TEXT,
  param_name TEXT NOT NULL,
  observation_type TEXT NOT NULL CHECK (observation_type IN ('numeric', 'ok_ng', 'yes_no', 'visual', 'text')),
  nominal_value NUMERIC(14, 4),
  lower_tolerance NUMERIC(14, 4),
  upper_tolerance NUMERIC(14, 4),
  unit TEXT,
  instrument_id UUID REFERENCES public.measuring_instruments(id),
  inspection_method TEXT,
  is_ctq BOOLEAN NOT NULL DEFAULT false,
  is_mandatory BOOLEAN NOT NULL DEFAULT true,
  decimal_precision INT NOT NULL DEFAULT 2 CHECK (decimal_precision BETWEEN 0 AND 4),
  inclusive_bounds BOOLEAN NOT NULL DEFAULT true,
  remarks TEXT,
  UNIQUE (template_revision_id, param_no)
);
