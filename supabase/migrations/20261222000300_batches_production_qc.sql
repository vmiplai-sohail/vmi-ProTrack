-- =============================================================================
-- VMIPL ProTrack — Migration 003: Setups, Batches, Production & Quality Control
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.machine_setups (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  setup_code TEXT NOT NULL UNIQUE,
  business_unit_id UUID NOT NULL REFERENCES public.business_units(id) ON DELETE RESTRICT,
  machine_id UUID NOT NULL REFERENCES public.machines(id) ON DELETE RESTRICT,
  part_id UUID NOT NULL REFERENCES public.parts(id) ON DELETE RESTRICT,
  operation_id UUID NOT NULL REFERENCES public.operations(id) ON DELETE RESTRICT,
  drawing_revision TEXT NOT NULL,
  template_revision_id UUID REFERENCES public.inspection_template_revisions(id),
  previous_setup_id UUID REFERENCES public.machine_setups(id),
  change_reason TEXT,
  setup_status TEXT NOT NULL DEFAULT 'open' CHECK (setup_status IN ('open', 'on_hold', 'closed')),
  created_by_employee_id UUID NOT NULL REFERENCES public.employees(id),
  started_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  closed_at TIMESTAMPTZ
);

-- Lightweight internal production batch (Stage 1.2 mandatory fresh FPI per NEW batch!)
CREATE TABLE IF NOT EXISTS public.production_batches (
  id UUID PRIMARY KEY, -- Client/offline-generated UUIDv4 for collision safety
  display_batch_number TEXT NOT NULL UNIQUE, -- e.g., B-20261222-0001
  business_unit_id UUID NOT NULL REFERENCES public.business_units(id) ON DELETE RESTRICT,
  machine_id UUID NOT NULL REFERENCES public.machines(id) ON DELETE RESTRICT,
  part_id UUID NOT NULL REFERENCES public.parts(id) ON DELETE RESTRICT,
  operation_id UUID NOT NULL REFERENCES public.operations(id) ON DELETE RESTRICT,
  setup_id UUID NOT NULL REFERENCES public.machine_setups(id) ON DELETE RESTRICT,
  drawing_revision TEXT NOT NULL,
  template_revision_id UUID REFERENCES public.inspection_template_revisions(id),
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'quality_hold', 'closed')),
  inspection_status TEXT NOT NULL DEFAULT 'not_submitted' CHECK (inspection_status IN (
    'not_submitted', 'draft', 'pending_quality_approval', 'approved',
    'rejected', 'reinspection_required', 'quality_hold'
  )),
  created_by_employee_id UUID NOT NULL REFERENCES public.employees(id),
  created_device_id UUID REFERENCES public.registered_devices(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  closed_at TIMESTAMPTZ,
  closed_by_employee_id UUID REFERENCES public.employees(id),
  closed_by_user_id UUID REFERENCES public.management_profiles(id)
);

CREATE INDEX IF NOT EXISTS idx_batches_compat
  ON public.production_batches(business_unit_id, machine_id, part_id, operation_id, drawing_revision)
  WHERE status <> 'closed';

-- Authoritative Production Jobs (one row per physical machine activity, even for Groups!)
CREATE TABLE IF NOT EXISTS public.production_jobs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  job_code TEXT NOT NULL UNIQUE,
  business_unit_id UUID NOT NULL REFERENCES public.business_units(id) ON DELETE RESTRICT,
  batch_id UUID NOT NULL REFERENCES public.production_batches(id) ON DELETE RESTRICT,
  setup_id UUID NOT NULL REFERENCES public.machine_setups(id) ON DELETE RESTRICT,
  machine_id UUID NOT NULL REFERENCES public.machines(id) ON DELETE RESTRICT,
  part_id UUID NOT NULL REFERENCES public.parts(id) ON DELETE RESTRICT,
  operation_id UUID NOT NULL REFERENCES public.operations(id) ON DELETE RESTRICT,
  part_operation_id UUID NOT NULL REFERENCES public.part_operations(id) ON DELETE RESTRICT,
  shift_id UUID NOT NULL REFERENCES public.shifts(id) ON DELETE RESTRICT,
  shift_date DATE NOT NULL, -- Operational date derived from IST shift start
  job_type TEXT NOT NULL CHECK (job_type IN ('individual', 'group')),
  group_revision_id UUID REFERENCES public.group_revisions(id),
  piece_rate_revision_id UUID NOT NULL REFERENCES public.piece_rate_revisions(id),
  rate_per_piece_snapshot NUMERIC(14, 4) NOT NULL CHECK (rate_per_piece_snapshot > 0),
  started_by_employee_id UUID NOT NULL REFERENCES public.employees(id),
  started_device_id UUID REFERENCES public.registered_devices(id),
  started_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  ended_at TIMESTAMPTZ,
  status TEXT NOT NULL DEFAULT 'active' CHECK (status IN (
    'active', 'submitted', 'returned', 'approved', 'on_hold', 'closed'
  )),
  idempotency_key UUID NOT NULL UNIQUE,
  CONSTRAINT chk_group_requires_revision
    CHECK ((job_type = 'group' AND group_revision_id IS NOT NULL)
        OR (job_type = 'individual' AND group_revision_id IS NULL))
);

-- STAGE 1.3 CRITICAL: Prevent conflicting simultaneous active/hold jobs on the same machine!
CREATE UNIQUE INDEX IF NOT EXISTS uq_active_machine_job
  ON public.production_jobs (machine_id)
  WHERE status IN ('active', 'on_hold');

CREATE INDEX IF NOT EXISTS idx_jobs_bu_shift_date ON public.production_jobs(business_unit_id, shift_date DESC);
CREATE INDEX IF NOT EXISTS idx_jobs_batch ON public.production_jobs(batch_id);
CREATE INDEX IF NOT EXISTS idx_jobs_starter ON public.production_jobs(started_by_employee_id);

-- Frozen group membership & % snapshot per job (never changes if Group Master changes!)
CREATE TABLE IF NOT EXISTS public.production_job_members (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id UUID NOT NULL REFERENCES public.production_jobs(id) ON DELETE RESTRICT,
  employee_id UUID NOT NULL REFERENCES public.employees(id) ON DELETE RESTRICT,
  percentage_bps_snapshot INT NOT NULL CHECK (percentage_bps_snapshot > 0 AND percentage_bps_snapshot <= 10000),
  is_submitter BOOLEAN NOT NULL DEFAULT false,
  UNIQUE (job_id, employee_id)
);

CREATE TABLE IF NOT EXISTS public.production_handovers (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id UUID NOT NULL REFERENCES public.production_jobs(id) ON DELETE RESTRICT,
  from_employee_id UUID NOT NULL REFERENCES public.employees(id),
  to_employee_id UUID NOT NULL REFERENCES public.employees(id),
  from_shift_id UUID NOT NULL REFERENCES public.shifts(id),
  to_shift_id UUID NOT NULL REFERENCES public.shifts(id),
  notes TEXT,
  handed_over_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Production Quantity Submissions (mutually exclusive accepted / rejected / rework)
CREATE TABLE IF NOT EXISTS public.production_submissions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id UUID NOT NULL REFERENCES public.production_jobs(id) ON DELETE RESTRICT,
  submission_version INT NOT NULL DEFAULT 1 CHECK (submission_version > 0),
  submitted_by_employee_id UUID NOT NULL REFERENCES public.employees(id),
  submitted_device_id UUID REFERENCES public.registered_devices(id),
  total_qty INT NOT NULL CHECK (total_qty > 0),
  rejected_qty INT NOT NULL DEFAULT 0 CHECK (rejected_qty >= 0),
  rework_qty INT NOT NULL DEFAULT 0 CHECK (rework_qty >= 0),
  accepted_qty INT GENERATED ALWAYS AS (total_qty - rejected_qty - rework_qty) STORED,
  remarks TEXT,
  exception_flags JSONB NOT NULL DEFAULT '[]'::jsonb,
  is_current BOOLEAN NOT NULL DEFAULT true,
  idempotency_key UUID NOT NULL UNIQUE,
  submitted_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (rejected_qty + rework_qty <= total_qty),
  UNIQUE (job_id, submission_version)
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_submission_current_per_job
  ON public.production_submissions (job_id) WHERE is_current;

CREATE TABLE IF NOT EXISTS public.production_approvals (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  submission_id UUID NOT NULL UNIQUE REFERENCES public.production_submissions(id) ON DELETE RESTRICT,
  decision TEXT NOT NULL CHECK (decision IN ('approved', 'returned')),
  decided_by UUID NOT NULL REFERENCES public.management_profiles(id),
  remarks TEXT,
  decided_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (decision <> 'returned' OR (remarks IS NOT NULL AND length(trim(remarks)) > 0))
);

CREATE TABLE IF NOT EXISTS public.production_corrections (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  original_submission_id UUID NOT NULL REFERENCES public.production_submissions(id) ON DELETE RESTRICT,
  revised_submission_id UUID REFERENCES public.production_submissions(id) ON DELETE RESTRICT,
  requested_by UUID NOT NULL REFERENCES public.management_profiles(id),
  reason TEXT NOT NULL,
  previous_values JSONB NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.rejection_records (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  submission_id UUID NOT NULL REFERENCES public.production_submissions(id) ON DELETE RESTRICT,
  rejection_reason_id UUID NOT NULL REFERENCES public.rejection_reasons(id) ON DELETE RESTRICT,
  qty INT NOT NULL CHECK (qty > 0),
  remarks TEXT
);

CREATE TABLE IF NOT EXISTS public.rework_records (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  submission_id UUID NOT NULL REFERENCES public.production_submissions(id) ON DELETE RESTRICT,
  rework_reason_id UUID NOT NULL REFERENCES public.rework_reasons(id) ON DELETE RESTRICT,
  qty INT NOT NULL CHECK (qty > 0),
  remarks TEXT
);

-- -----------------------------------------------------------------------------
-- Quality Inspection Attempts, Observations, Approvals & Holds
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.inspection_reports (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  report_code TEXT NOT NULL UNIQUE,
  business_unit_id UUID NOT NULL REFERENCES public.business_units(id) ON DELETE RESTRICT,
  batch_id UUID NOT NULL REFERENCES public.production_batches(id) ON DELETE RESTRICT,
  setup_id UUID NOT NULL REFERENCES public.machine_setups(id) ON DELETE RESTRICT,
  job_id UUID REFERENCES public.production_jobs(id) ON DELETE RESTRICT,
  template_revision_id UUID NOT NULL REFERENCES public.inspection_template_revisions(id) ON DELETE RESTRICT,
  attempt_no INT NOT NULL DEFAULT 1 CHECK (attempt_no > 0),
  previous_attempt_id UUID REFERENCES public.inspection_reports(id) ON DELETE RESTRICT,
  status TEXT NOT NULL DEFAULT 'draft' CHECK (status IN (
    'draft', 'pending_quality_approval', 'approved',
    'rejected', 'reinspection_required', 'quality_hold'
  )),
  has_mandatory_ng BOOLEAN NOT NULL DEFAULT false,
  is_complete BOOLEAN NOT NULL DEFAULT false,
  submitted_by_employee_id UUID NOT NULL REFERENCES public.employees(id),
  submitted_device_id UUID REFERENCES public.registered_devices(id),
  submitted_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  idempotency_key UUID NOT NULL UNIQUE,
  UNIQUE (batch_id, attempt_no)
);

CREATE INDEX IF NOT EXISTS idx_inspections_queue
  ON public.inspection_reports(business_unit_id, status, submitted_at ASC);

CREATE TABLE IF NOT EXISTS public.inspection_observations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  inspection_report_id UUID NOT NULL REFERENCES public.inspection_reports(id) ON DELETE RESTRICT,
  parameter_snapshot JSONB NOT NULL, -- Frozen spec: nominal, limits, unit, balloon, CTQ, mandatory
  numeric_value NUMERIC(14, 4),
  choice_value TEXT,
  text_value TEXT,
  result TEXT CHECK (result IN ('ok', 'ng', 'info')),
  deviation_from_limit NUMERIC(14, 4),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.inspection_approvals (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  inspection_report_id UUID NOT NULL UNIQUE REFERENCES public.inspection_reports(id) ON DELETE RESTRICT,
  decision TEXT NOT NULL CHECK (decision IN ('approved', 'rejected', 'reinspection_required')),
  quality_supervisor_id UUID NOT NULL REFERENCES public.management_profiles(id),
  remarks TEXT,
  decided_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (decision <> 'rejected' OR (remarks IS NOT NULL AND length(trim(remarks)) > 0))
);

CREATE TABLE IF NOT EXISTS public.quality_holds (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  business_unit_id UUID NOT NULL REFERENCES public.business_units(id) ON DELETE RESTRICT,
  batch_id UUID NOT NULL REFERENCES public.production_batches(id) ON DELETE RESTRICT,
  setup_id UUID NOT NULL REFERENCES public.machine_setups(id) ON DELETE RESTRICT,
  inspection_report_id UUID NOT NULL REFERENCES public.inspection_reports(id) ON DELETE RESTRICT,
  affected_qty INT NOT NULL DEFAULT 0 CHECK (affected_qty >= 0),
  reason TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'resolved')),
  placed_by_user_id UUID REFERENCES public.management_profiles(id),
  placed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  resolved_by_user_id UUID REFERENCES public.management_profiles(id),
  resolved_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS public.quality_dispositions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  quality_hold_id UUID NOT NULL REFERENCES public.quality_holds(id) ON DELETE RESTRICT,
  disposition TEXT NOT NULL CHECK (disposition IN ('use_as_is', 'rework', 'scrap', 'release_after_reinspect')),
  affected_qty INT NOT NULL CHECK (affected_qty >= 0),
  remarks TEXT NOT NULL,
  decided_by UUID NOT NULL REFERENCES public.management_profiles(id),
  decided_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
