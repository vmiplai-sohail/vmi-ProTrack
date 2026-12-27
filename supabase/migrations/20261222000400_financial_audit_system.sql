-- =============================================================================
-- VMIPL ProTrack — Migration 004: Financial Ledger, Periods, Audit & Sync System
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.earning_periods (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  year INT NOT NULL CHECK (year BETWEEN 2024 AND 2100),
  month INT NOT NULL CHECK (month BETWEEN 1 AND 12),
  start_date DATE NOT NULL,
  end_date DATE NOT NULL,
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'closed', 'reopened')),
  closed_by UUID REFERENCES public.management_profiles(id),
  closed_at TIMESTAMPTZ,
  UNIQUE (year, month),
  CHECK (end_date >= start_date)
);

CREATE TABLE IF NOT EXISTS public.earning_period_closures (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  earning_period_id UUID NOT NULL REFERENCES public.earning_periods(id) ON DELETE RESTRICT,
  action TEXT NOT NULL CHECK (action IN ('closed', 'reopened')),
  performed_by UUID NOT NULL REFERENCES public.management_profiles(id),
  reason TEXT NOT NULL,
  checklist_snapshot JSONB NOT NULL,
  performed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Immutable piece-rate earnings ledger (exact NUMERIC(14,2) paise precision!)
-- One posting per approved job/employee (enforced via UNIQUE constraint).
CREATE TABLE IF NOT EXISTS public.earnings_transactions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  submission_id UUID NOT NULL REFERENCES public.production_submissions(id) ON DELETE RESTRICT,
  job_id UUID NOT NULL REFERENCES public.production_jobs(id) ON DELETE RESTRICT,
  employee_id UUID NOT NULL REFERENCES public.employees(id) ON DELETE RESTRICT,
  business_unit_id UUID NOT NULL REFERENCES public.business_units(id) ON DELETE RESTRICT,
  earning_period_id UUID NOT NULL REFERENCES public.earning_periods(id) ON DELETE RESTRICT,
  shift_date DATE NOT NULL,
  job_type TEXT NOT NULL CHECK (job_type IN ('individual', 'group')),
  original_qty INT NOT NULL CHECK (original_qty > 0),
  rework_qty INT NOT NULL DEFAULT 0 CHECK (rework_qty >= 0),
  rework_amount NUMERIC(14, 2) NOT NULL DEFAULT 0.00 CHECK (rework_amount = 0.00),
  rate_per_piece NUMERIC(14, 4) NOT NULL CHECK (rate_per_piece > 0),
  gross_job_amount NUMERIC(14, 2) NOT NULL CHECK (gross_job_amount >= 0),
  share_percentage_bps INT NOT NULL CHECK (share_percentage_bps > 0 AND share_percentage_bps <= 10000),
  amount NUMERIC(14, 2) NOT NULL CHECK (amount >= 0),
  state TEXT NOT NULL CHECK (state IN (
    'pending_quality_approval', 'pending_production_approval', 'pending_both_approvals',
    'quality_hold', 'returned_for_correction', 'approved', 'adjusted', 'period_locked'
  )),
  idempotency_key TEXT NOT NULL UNIQUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  posted_at TIMESTAMPTZ,
  UNIQUE (submission_id, employee_id)
);

CREATE INDEX IF NOT EXISTS idx_earnings_emp_date ON public.earnings_transactions(employee_id, shift_date DESC);
CREATE INDEX IF NOT EXISTS idx_earnings_bu_period ON public.earnings_transactions(business_unit_id, earning_period_id, state);

CREATE TABLE IF NOT EXISTS public.earnings_adjustments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  original_transaction_id UUID NOT NULL REFERENCES public.earnings_transactions(id) ON DELETE RESTRICT,
  employee_id UUID NOT NULL REFERENCES public.employees(id) ON DELETE RESTRICT,
  earning_period_id UUID NOT NULL REFERENCES public.earning_periods(id) ON DELETE RESTRICT,
  adjustment_amount NUMERIC(14, 2) NOT NULL, -- Positive or negative delta (never mutates original row!)
  reason TEXT NOT NULL,
  approved_by UUID NOT NULL REFERENCES public.management_profiles(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Notifications
CREATE TABLE IF NOT EXISTS public.notifications (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  recipient_user_id UUID REFERENCES public.management_profiles(id),
  recipient_role TEXT,
  business_unit_id UUID REFERENCES public.business_units(id),
  category TEXT NOT NULL,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  entity_type TEXT,
  entity_id UUID,
  is_read BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Append-Only Immutable Audit Trail (NO PINs, passwords, secrets, or tokens allowed!)
CREATE TABLE IF NOT EXISTS public.audit_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_user_id UUID,
  actor_employee_id UUID,
  actor_role TEXT NOT NULL,
  action TEXT NOT NULL,
  entity_type TEXT NOT NULL,
  entity_id TEXT,
  previous_value JSONB,
  revised_value JSONB,
  reason TEXT,
  device_id UUID REFERENCES public.registered_devices(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_audit_created ON public.audit_events(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_audit_entity ON public.audit_events(entity_type, entity_id);

-- Enforce strict immutability on audit_events (UPDATE & DELETE always blocked!)
CREATE OR REPLACE FUNCTION app_private.fn_block_audit_mutation()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'audit_events is strictly append-only; % is prohibited', TG_OP;
END;
$$;

DROP TRIGGER IF EXISTS trg_audit_no_update ON public.audit_events;
CREATE TRIGGER trg_audit_no_update
  BEFORE UPDATE OR DELETE ON public.audit_events
  FOR EACH ROW EXECUTE FUNCTION app_private.fn_block_audit_mutation();

-- Excel Import Batches & Mappings (Stage 3)
CREATE TABLE IF NOT EXISTS public.excel_import_mappings (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  target_master TEXT NOT NULL,
  mapping_json JSONB NOT NULL,
  created_by UUID REFERENCES public.management_profiles(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.excel_import_batches (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  target_master TEXT NOT NULL,
  filename TEXT NOT NULL,
  worksheet_name TEXT NOT NULL,
  header_row INT NOT NULL CHECK (header_row >= 1),
  total_rows INT NOT NULL DEFAULT 0,
  inserted_count INT NOT NULL DEFAULT 0,
  updated_count INT NOT NULL DEFAULT 0,
  error_count INT NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'validated' CHECK (status IN ('validated', 'committed', 'failed')),
  imported_by UUID REFERENCES public.management_profiles(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Future Offline Synchronization Queue & Conflicts (Stage 9)
CREATE TABLE IF NOT EXISTS public.synchronization_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  idempotency_key UUID NOT NULL UNIQUE,
  device_id UUID NOT NULL REFERENCES public.registered_devices(id),
  employee_id UUID REFERENCES public.employees(id),
  event_type TEXT NOT NULL,
  payload JSONB NOT NULL,
  master_revision_refs JSONB,
  local_created_at TIMESTAMPTZ NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'processing', 'synchronized', 'conflict', 'failed')),
  retry_count INT NOT NULL DEFAULT 0,
  error_message TEXT,
  processed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.synchronization_conflicts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  sync_event_id UUID NOT NULL REFERENCES public.synchronization_events(id) ON DELETE RESTRICT,
  conflict_type TEXT NOT NULL,
  local_payload JSONB NOT NULL,
  server_snapshot JSONB,
  resolution_status TEXT NOT NULL DEFAULT 'open' CHECK (resolution_status IN ('open', 'resolved', 'discarded')),
  resolved_by UUID REFERENCES public.management_profiles(id),
  resolution_notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  resolved_at TIMESTAMPTZ
);

-- General Application Settings
CREATE TABLE IF NOT EXISTS public.application_settings (
  key TEXT PRIMARY KEY,
  value JSONB NOT NULL,
  updated_by UUID REFERENCES public.management_profiles(id),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Helper: immutable period check preventing updates inside closed earning periods
CREATE OR REPLACE FUNCTION app_private.fn_block_closed_period_earnings()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private AS $$
DECLARE
  v_status TEXT;
BEGIN
  SELECT status INTO v_status FROM public.earning_periods WHERE id = OLD.earning_period_id;
  IF v_status = 'closed' THEN
    RAISE EXCEPTION 'Cannot mutate earnings_transactions inside closed earning period %', OLD.earning_period_id;
  END IF;
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'Approved financial history cannot be deleted; use earnings_adjustments';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_earnings_immutability ON public.earnings_transactions;
CREATE TRIGGER trg_earnings_immutability
  BEFORE UPDATE OR DELETE ON public.earnings_transactions
  FOR EACH ROW EXECUTE FUNCTION app_private.fn_block_closed_period_earnings();
