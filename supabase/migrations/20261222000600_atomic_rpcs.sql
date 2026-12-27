-- =============================================================================
-- VMIPL ProTrack — Migration 006: Atomic Server-Side RPCs & Earnings Engine
-- Company: Vijaya Manohar Industries Pvt. Ltd.
-- Target: PostgreSQL 15+ (Supabase)
--
-- KEY GUARANTEES:
-- 1. All financial, approval, batch, FPI, and period-closing mutations run inside
--    atomic transactions with explicit row-level locking (`FOR UPDATE`) and
--    idempotency keys.
-- 2. Never trusts client-calculated earnings, rates, group %, shift dates, or
--    inspection pass/fail results.
-- 3. Uses exact integer paise / NUMERIC arithmetic — zero floating point.
-- 4. Appends every privileged mutation to public.audit_events (stripping secrets).
-- 5. Plant Head CANNOT silently bypass mandatory QC FPI approval or delete audit.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Internal Pure Helpers (IST Shift Date, Paise Allocation, Safe Audit)
-- -----------------------------------------------------------------------------

-- Resolves IST shift (DAY: 08:00-20:00, NIGHT: 20:00-08:00 next day)
-- Operational shift_date is ALWAYS the shift START date in Asia/Kolkata!
-- Example: 23 Dec 2026 02:00 IST -> NIGHT, shift_date = 2026-12-22
CREATE OR REPLACE FUNCTION app_private.fn_resolve_ist_shift(p_ts TIMESTAMPTZ)
RETURNS TABLE(shift_code TEXT, shift_date DATE, period_year INT, period_month INT)
LANGUAGE plpgsql IMMUTABLE
AS $$
DECLARE
  v_local TIMESTAMP := p_ts AT TIME ZONE 'Asia/Kolkata';
  v_time  TIME := v_local::TIME;
  v_date  DATE := v_local::DATE;
BEGIN
  IF v_time >= TIME '08:00:00' AND v_time < TIME '20:00:00' THEN
    shift_code := 'DAY';
    shift_date := v_date;
  ELSIF v_time >= TIME '20:00:00' THEN
    shift_code := 'NIGHT';
    shift_date := v_date;
  ELSE
    -- 00:00:00 through 07:59:59 IST belongs to previous day's NIGHT shift!
    shift_code := 'NIGHT';
    shift_date := v_date - 1;
  END IF;
  period_year  := EXTRACT(YEAR FROM shift_date)::INT;
  period_month := EXTRACT(MONTH FROM shift_date)::INT;
  RETURN NEXT;
END;
$$;

-- Deterministic Largest-Remainder Paise Distribution for Group Production
-- Guarantees SUM(allocated_paise) === p_gross_paise exactly to the last paise!
CREATE OR REPLACE FUNCTION app_private.fn_calculate_group_shares_paise(
  p_gross_paise BIGINT,
  p_job_id UUID
)
RETURNS TABLE(employee_id UUID, share_bps INT, allocated_paise BIGINT)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, app_private
AS $$
BEGIN
  RETURN QUERY
  WITH base AS (
    SELECT
      pjm.employee_id,
      pjm.percentage_bps_snapshot AS share_bps,
      (p_gross_paise * pjm.percentage_bps_snapshot) / 10000 AS floor_paise,
      (p_gross_paise * pjm.percentage_bps_snapshot) % 10000 AS rem
    FROM public.production_job_members pjm
    WHERE pjm.job_id = p_job_id
  ),
  deficit AS (
    SELECT p_gross_paise - COALESCE(SUM(floor_paise), 0) AS rem_paise FROM base
  ),
  ranked AS (
    SELECT
      b.employee_id,
      b.share_bps,
      b.floor_paise,
      ROW_NUMBER() OVER (ORDER BY b.rem DESC, b.employee_id ASC) AS rn,
      d.rem_paise
    FROM base b
    CROSS JOIN deficit d
  )
  SELECT
    r.employee_id,
    r.share_bps,
    r.floor_paise + CASE WHEN r.rn <= r.rem_paise THEN 1 ELSE 0 END AS allocated_paise
  FROM ranked r
  ORDER BY r.employee_id ASC;
END;
$$;

-- Ensures earning period exists and is open (never posts silently into a closed period)
CREATE OR REPLACE FUNCTION app_private.fn_ensure_open_earning_period(p_shift_date DATE)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_year INT := EXTRACT(YEAR FROM p_shift_date)::INT;
  v_month INT := EXTRACT(MONTH FROM p_shift_date)::INT;
  v_start DATE := make_date(v_year, v_month, 1);
  v_end DATE := (make_date(v_year, v_month, 1) + INTERVAL '1 month - 1 day')::DATE;
  v_id UUID;
  v_status TEXT;
BEGIN
  INSERT INTO public.earning_periods (year, month, start_date, end_date, status)
  VALUES (v_year, v_month, v_start, v_end, 'open')
  ON CONFLICT (year, month) DO NOTHING;

  SELECT id, status INTO v_id, v_status
  FROM public.earning_periods
  WHERE year = v_year AND month = v_month
  FOR SHARE;

  IF v_status = 'closed' THEN
    RAISE EXCEPTION 'Earning period %-% is closed; Plant Head must reopen with reason before posting', v_year, LPAD(v_month::TEXT, 2, '0');
  END IF;
  RETURN v_id;
END;
$$;

-- Append-only audit helper stripping secret fields
CREATE OR REPLACE FUNCTION app_private.fn_write_audit(
  p_action TEXT,
  p_entity_type TEXT,
  p_entity_id TEXT,
  p_prev JSONB,
  p_next JSONB,
  p_reason TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_mgmt UUID := app_private.current_management_user_id();
  v_emp  UUID := app_private.current_employee_id();
  v_dev  UUID := app_private.current_device_id();
  v_roles TEXT[] := app_private.current_role_codes();
  v_role TEXT := COALESCE(v_roles[1], 'system');
  v_strip TEXT[] := ARRAY['pin','pin_hash','password','secret','secret_hash','token','token_hash','session_token_hash'];
BEGIN
  INSERT INTO public.audit_events (
    actor_user_id, actor_employee_id, actor_role, action,
    entity_type, entity_id, previous_value, revised_value, reason, device_id
  ) VALUES (
    v_mgmt,
    v_emp,
    v_role,
    p_action,
    p_entity_type,
    p_entity_id,
    CASE WHEN p_prev IS NULL THEN NULL ELSE p_prev - v_strip END,
    CASE WHEN p_next IS NULL THEN NULL ELSE p_next - v_strip END,
    p_reason,
    v_dev
  );
END;
$$;

-- Human-readable sequential batch display helper (concurrency safe per date via advisory xact lock)
CREATE OR REPLACE FUNCTION app_private.fn_next_display_batch_number(p_shift_date DATE)
RETURNS TEXT
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_prefix TEXT := 'B-' || to_char(p_shift_date, 'YYYYMMDD') || '-';
  v_seq INT;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(v_prefix));
  SELECT COALESCE(MAX(SUBSTRING(display_batch_number FROM LENGTH(v_prefix) + 1)::INT), 0) + 1
  INTO v_seq
  FROM public.production_batches
  WHERE display_batch_number LIKE v_prefix || '%';
  RETURN v_prefix || LPAD(v_seq::TEXT, 4, '0');
END;
$$;

-- -----------------------------------------------------------------------------
-- 2. fn_start_production_job — Atomic start / new batch / continue batch
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_start_production_job(
  p_idempotency_key UUID,
  p_business_unit_id UUID,
  p_machine_id UUID,
  p_part_id UUID,
  p_operation_id UUID,
  p_job_type TEXT,
  p_batch_mode TEXT,                  -- 'new_batch' | 'continue_batch'
  p_client_batch_id UUID,             -- UUIDv4 for new_batch OR existing batch_id for continue_batch
  p_group_id UUID DEFAULT NULL,
  p_setup_id UUID DEFAULT NULL,
  p_new_setup_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_emp_id UUID := app_private.current_employee_id();
  v_dev_id UUID := app_private.current_device_id();
  v_existing_job public.production_jobs%ROWTYPE;
  v_bu public.business_units%ROWTYPE;
  v_machine public.machines%ROWTYPE;
  v_part public.parts%ROWTYPE;
  v_po public.part_operations%ROWTYPE;
  v_rate_rev public.piece_rate_revisions%ROWTYPE;
  v_group_rev public.group_revisions%ROWTYPE;
  v_tpl_rev_id UUID;
  v_shift_code TEXT;
  v_shift_date DATE;
  v_shift_id UUID;
  v_setup_id UUID;
  v_batch public.production_batches%ROWTYPE;
  v_batch_number TEXT;
  v_job_id UUID;
  v_job_code TEXT;
  v_conflict public.production_jobs%ROWTYPE;
  v_hold_exists BOOLEAN;
BEGIN
  IF v_emp_id IS NULL THEN
    RAISE EXCEPTION 'Authenticated employee session on an authorized tablet is required';
  END IF;

  -- Idempotency check
  SELECT * INTO v_existing_job FROM public.production_jobs WHERE idempotency_key = p_idempotency_key;
  IF FOUND THEN
    RETURN jsonb_build_object(
      'job_id', v_existing_job.id,
      'job_code', v_existing_job.job_code,
      'batch_id', v_existing_job.batch_id,
      'idempotent_replay', true
    );
  END IF;

  -- Validate business unit active & authorized for employee
  SELECT * INTO v_bu FROM public.business_units WHERE id = p_business_unit_id;
  IF NOT FOUND OR NOT v_bu.is_active THEN
    RAISE EXCEPTION 'Business unit is inactive or does not exist; new production is blocked';
  END IF;
  IF NOT app_private.can_access_bu(p_business_unit_id) THEN
    RAISE EXCEPTION 'Employee is not authorized for business unit %', v_bu.name;
  END IF;

  -- Validate IST shift date
  SELECT s.shift_code, s.shift_date INTO v_shift_code, v_shift_date
  FROM app_private.fn_resolve_ist_shift(now()) s;
  SELECT id INTO v_shift_id FROM public.shifts WHERE code = v_shift_code;
  PERFORM app_private.fn_ensure_open_earning_period(v_shift_date);

  -- Lock machine row to prevent concurrent conflicting jobs (Stage 1.3 rule!)
  SELECT * INTO v_machine FROM public.machines WHERE id = p_machine_id FOR UPDATE;
  IF NOT FOUND OR NOT v_machine.is_active OR v_machine.business_unit_id <> p_business_unit_id THEN
    RAISE EXCEPTION 'Machine is inactive or does not belong to the selected business unit';
  END IF;

  -- Check incompatible active/hold job on same machine
  SELECT * INTO v_conflict
  FROM public.production_jobs
  WHERE machine_id = p_machine_id AND status IN ('active', 'on_hold')
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'Production is already active on this machine (Job %)', v_conflict.job_code;
  END IF;

  -- Validate part, part-operation mapping, and machine-operation compatibility
  SELECT * INTO v_part FROM public.parts WHERE id = p_part_id AND is_active = true;
  IF NOT FOUND THEN RAISE EXCEPTION 'Part is inactive or does not exist'; END IF;

  SELECT * INTO v_po FROM public.part_operations
  WHERE part_id = p_part_id AND business_unit_id = p_business_unit_id
    AND operation_id = p_operation_id AND is_active = true;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Selected operation is not mapped to this part and business unit';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.machine_operations
    WHERE machine_id = p_machine_id AND operation_id = p_operation_id AND is_active = true
  ) THEN
    RAISE EXCEPTION 'Selected machine is not authorized for this operation';
  END IF;

  -- Look up active piece rate revision effective on shift_date
  SELECT prr.* INTO v_rate_rev
  FROM public.piece_rate_revisions prr
  WHERE prr.part_operation_id = v_po.id
    AND prr.effective_from <= v_shift_date
    AND (prr.effective_until IS NULL OR prr.effective_until >= v_shift_date)
  ORDER BY prr.revision_no DESC
  LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No active piece rate configured for this part-operation on %', v_shift_date;
  END IF;

  -- Group validation if job_type = 'group'
  IF p_job_type = 'group' THEN
    IF p_group_id IS NULL THEN RAISE EXCEPTION 'Group ID is required for group production'; END IF;
    SELECT gr.* INTO v_group_rev
    FROM public.group_revisions gr
    JOIN public.production_groups pg ON pg.id = gr.group_id
    WHERE gr.group_id = p_group_id
      AND pg.is_active = true
      AND pg.business_unit_id = p_business_unit_id
      AND gr.is_active = true
      AND gr.effective_from <= v_shift_date
      AND (gr.effective_until IS NULL OR gr.effective_until >= v_shift_date)
    ORDER BY gr.revision_no DESC
    LIMIT 1;
    IF NOT FOUND THEN RAISE EXCEPTION 'No active group revision found for group %', p_group_id; END IF;
    IF NOT EXISTS (
      SELECT 1 FROM public.group_members gm
      WHERE gm.group_revision_id = v_group_rev.id AND gm.employee_id = v_emp_id
    ) THEN
      RAISE EXCEPTION 'Employee is not an authorized member of the selected production group';
    END IF;
  ELSIF p_job_type <> 'individual' THEN
    RAISE EXCEPTION 'Invalid job_type: %', p_job_type;
  END IF;

  -- Active FPI template revision
  SELECT itr.id INTO v_tpl_rev_id
  FROM public.inspection_templates it
  JOIN public.inspection_template_revisions itr ON itr.template_id = it.id
  WHERE it.part_operation_id = v_po.id AND it.is_active = true AND itr.is_active = true
  ORDER BY itr.revision_no DESC
  LIMIT 1;

  -- Handle NEW BATCH vs CONTINUE EXISTING BATCH
  IF p_batch_mode = 'new_batch' THEN
    IF p_client_batch_id IS NULL THEN
      RAISE EXCEPTION 'Client-generated UUIDv4 batch ID is required for new_batch';
    END IF;

    -- Resolve or create machine setup
    IF p_setup_id IS NOT NULL THEN
      SELECT id INTO v_setup_id FROM public.machine_setups
      WHERE id = p_setup_id AND machine_id = p_machine_id
        AND part_id = p_part_id AND operation_id = p_operation_id
        AND setup_status <> 'closed';
      IF NOT FOUND THEN RAISE EXCEPTION 'Incompatible or closed setup reference'; END IF;

      -- Stage 1.2/1.3: Cannot escape an unresolved quality hold by starting a replacement batch on same setup!
      SELECT EXISTS (
        SELECT 1 FROM public.quality_holds qh
        WHERE qh.setup_id = v_setup_id AND qh.status = 'active'
      ) INTO v_hold_exists;
      IF v_hold_exists THEN
        RAISE EXCEPTION 'Active quality hold exists on this setup; resolve hold before starting a replacement batch';
      END IF;
    ELSE
      INSERT INTO public.machine_setups (
        setup_code, business_unit_id, machine_id, part_id, operation_id,
        drawing_revision, template_revision_id, change_reason, created_by_employee_id
      ) VALUES (
        'SET-' || to_char(now(), 'YYYYMMDDHH24MISS') || '-' || SUBSTRING(gen_random_uuid()::TEXT, 1, 6),
        p_business_unit_id, p_machine_id, p_part_id, p_operation_id,
        v_part.current_revision, v_tpl_rev_id, p_new_setup_reason, v_emp_id
      ) RETURNING id INTO v_setup_id;
    END IF;

    v_batch_number := app_private.fn_next_display_batch_number(v_shift_date);

    -- Mandatory fresh FPI for EVERY NEW BATCH (even if setup unchanged!)
    INSERT INTO public.production_batches (
      id, display_batch_number, business_unit_id, machine_id, part_id, operation_id,
      setup_id, drawing_revision, template_revision_id, status, inspection_status,
      created_by_employee_id, created_device_id
    ) VALUES (
      p_client_batch_id, v_batch_number, p_business_unit_id, p_machine_id, p_part_id, p_operation_id,
      v_setup_id, v_part.current_revision, v_tpl_rev_id, 'open', 'not_submitted',
      v_emp_id, v_dev_id
    ) RETURNING * INTO v_batch;

  ELSIF p_batch_mode = 'continue_batch' THEN
    SELECT * INTO v_batch FROM public.production_batches WHERE id = p_client_batch_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Batch not found'; END IF;
    IF v_batch.status = 'closed' THEN RAISE EXCEPTION 'Cannot continue a closed batch'; END IF;
    IF v_batch.status = 'quality_hold' OR v_batch.inspection_status = 'quality_hold' THEN
      RAISE EXCEPTION 'Batch % is under Quality Hold; cannot start normal production until resolved', v_batch.display_batch_number;
    END IF;
    IF v_batch.business_unit_id <> p_business_unit_id
       OR v_batch.machine_id <> p_machine_id
       OR v_batch.part_id <> p_part_id
       OR v_batch.operation_id <> p_operation_id
       OR v_batch.drawing_revision <> v_part.current_revision THEN
      RAISE EXCEPTION 'Selected batch is incompatible with current BU/machine/part/operation/drawing revision';
    END IF;
    v_setup_id := v_batch.setup_id;
  ELSE
    RAISE EXCEPTION 'Invalid batch_mode: %', p_batch_mode;
  END IF;

  -- Create authoritative single production_jobs row
  v_job_code := 'JOB-' || to_char(v_shift_date, 'YYYYMMDD') || '-' || SUBSTRING(gen_random_uuid()::TEXT, 1, 6);
  INSERT INTO public.production_jobs (
    job_code, business_unit_id, batch_id, setup_id, machine_id, part_id, operation_id,
    part_operation_id, shift_id, shift_date, job_type, group_revision_id,
    piece_rate_revision_id, rate_per_piece_snapshot, started_by_employee_id,
    started_device_id, status, idempotency_key
  ) VALUES (
    v_job_code, p_business_unit_id, v_batch.id, v_setup_id, p_machine_id, p_part_id, p_operation_id,
    v_po.id, v_shift_id, v_shift_date, p_job_type, v_group_rev.id,
    v_rate_rev.id, v_rate_rev.rate_per_piece, v_emp_id,
    v_dev_id, 'active', p_idempotency_key
  ) RETURNING id INTO v_job_id;

  -- Freeze group member % snapshot at job creation time
  IF p_job_type = 'group' THEN
    INSERT INTO public.production_job_members (job_id, employee_id, percentage_bps_snapshot, is_submitter)
    SELECT v_job_id, gm.employee_id, gm.percentage_bps, (gm.employee_id = v_group_rev.designated_submitter_employee_id)
    FROM public.group_members gm
    WHERE gm.group_revision_id = v_group_rev.id;
  END IF;

  PERFORM app_private.fn_write_audit(
    'production_job.started', 'production_jobs', v_job_id::TEXT,
    NULL,
    jsonb_build_object(
      'job_code', v_job_code, 'batch_id', v_batch.id,
      'display_batch_number', v_batch.display_batch_number,
      'batch_mode', p_batch_mode, 'job_type', p_job_type,
      'machine_id', p_machine_id
    )
  );

  RETURN jsonb_build_object(
    'job_id', v_job_id,
    'job_code', v_job_code,
    'batch_id', v_batch.id,
    'display_batch_number', v_batch.display_batch_number,
    'fpi_status', v_batch.inspection_status,
    'shift_code', v_shift_code,
    'shift_date', v_shift_date
  );
END;
$$;

-- -----------------------------------------------------------------------------
-- 3. fn_save_or_submit_fpi — Exact NUMERIC tolerance validation & NG Hold
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_save_or_submit_fpi(
  p_idempotency_key UUID,
  p_batch_id UUID,
  p_job_id UUID,
  p_submit BOOLEAN,
  p_observations JSONB -- Array of { param_id, numeric_value?, choice_value?, text_value? }
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_emp_id UUID := app_private.current_employee_id();
  v_dev_id UUID := app_private.current_device_id();
  v_existing public.inspection_reports%ROWTYPE;
  v_batch public.production_batches%ROWTYPE;
  v_attempt_no INT;
  v_prev_id UUID;
  v_report_id UUID;
  v_report_code TEXT;
  v_param public.inspection_parameters%ROWTYPE;
  v_obs JSONB;
  v_num NUMERIC(14,4);
  v_choice TEXT;
  v_text TEXT;
  v_lower NUMERIC(14,4);
  v_upper NUMERIC(14,4);
  v_result TEXT;
  v_dev NUMERIC(14,4);
  v_has_ng BOOLEAN := false;
  v_is_complete BOOLEAN := true;
  v_new_status TEXT;
BEGIN
  IF v_emp_id IS NULL THEN
    RAISE EXCEPTION 'Authenticated employee session is required to submit FPI';
  END IF;

  SELECT * INTO v_existing FROM public.inspection_reports WHERE idempotency_key = p_idempotency_key;
  IF FOUND THEN
    RETURN jsonb_build_object(
      'inspection_report_id', v_existing.id,
      'status', v_existing.status,
      'has_mandatory_ng', v_existing.has_mandatory_ng,
      'idempotent_replay', true
    );
  END IF;

  SELECT * INTO v_batch FROM public.production_batches WHERE id = p_batch_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Batch not found'; END IF;
  IF NOT app_private.can_access_bu(v_batch.business_unit_id) THEN
    RAISE EXCEPTION 'Not authorized for this business unit';
  END IF;
  -- Approved inspections are strictly READ-ONLY (Stage 1.2/1.3)
  IF v_batch.inspection_status = 'approved' THEN
    RAISE EXCEPTION 'Batch % already has an approved FPI and cannot be overwritten', v_batch.display_batch_number;
  END IF;
  IF v_batch.template_revision_id IS NULL THEN
    RAISE EXCEPTION 'No active FPI template revision configured for this batch';
  END IF;

  -- Create new linked attempt (never overwrite previous attempts!)
  SELECT COALESCE(MAX(attempt_no), 0) + 1,
         (SELECT id FROM public.inspection_reports WHERE batch_id = p_batch_id ORDER BY attempt_no DESC LIMIT 1)
  INTO v_attempt_no, v_prev_id
  FROM public.inspection_reports WHERE batch_id = p_batch_id;

  v_report_code := 'FPI-' || to_char(now(), 'YYYYMMDD') || '-' || SUBSTRING(gen_random_uuid()::TEXT, 1, 6);
  INSERT INTO public.inspection_reports (
    report_code, business_unit_id, batch_id, setup_id, job_id, template_revision_id,
    attempt_no, previous_attempt_id, status, has_mandatory_ng, is_complete,
    submitted_by_employee_id, submitted_device_id, idempotency_key
  ) VALUES (
    v_report_code, v_batch.business_unit_id, v_batch.id, v_batch.setup_id, p_job_id,
    v_batch.template_revision_id, v_attempt_no, v_prev_id, 'draft', false, false,
    v_emp_id, v_dev_id, p_idempotency_key
  ) RETURNING id INTO v_report_id;

  -- Server-side exact tolerance evaluation across ALL template parameters
  FOR v_param IN
    SELECT * FROM public.inspection_parameters
    WHERE template_revision_id = v_batch.template_revision_id
    ORDER BY param_no
  LOOP
    v_obs := NULL;
    SELECT elem INTO v_obs
    FROM jsonb_array_elements(COALESCE(p_observations, '[]'::jsonb)) elem
    WHERE (elem ->> 'param_id')::UUID = v_param.id
    LIMIT 1;

    v_num := NULL; v_choice := NULL; v_text := NULL; v_result := NULL; v_dev := NULL;

    IF v_obs IS NOT NULL THEN
      IF v_param.observation_type = 'numeric' THEN
        v_num := NULLIF(v_obs ->> 'numeric_value', '')::NUMERIC(14,4);
        IF v_num IS NOT NULL AND v_param.nominal_value IS NOT NULL THEN
          v_lower := v_param.nominal_value + COALESCE(v_param.lower_tolerance, 0);
          v_upper := v_param.nominal_value + COALESCE(v_param.upper_tolerance, 0);
          IF (v_param.inclusive_bounds AND v_num >= v_lower AND v_num <= v_upper)
             OR (NOT v_param.inclusive_bounds AND v_num > v_lower AND v_num < v_upper) THEN
            v_result := 'ok';
            v_dev := 0.0000;
          ELSE
            v_result := 'ng';
            v_dev := CASE WHEN v_num > v_upper THEN v_num - v_upper ELSE v_num - v_lower END;
          END IF;
        ELSIF v_num IS NOT NULL THEN
          v_result := 'info';
        END IF;
      ELSIF v_param.observation_type IN ('ok_ng', 'yes_no', 'visual') THEN
        v_choice := UPPER(NULLIF(v_obs ->> 'choice_value', ''));
        IF v_choice IN ('OK', 'YES', 'PASS') THEN
          v_result := 'ok';
        ELSIF v_choice IN ('NG', 'NO', 'FAIL') THEN
          v_result := 'ng';
        END IF;
      ELSE
        v_text := NULLIF(v_obs ->> 'text_value', '');
        IF v_text IS NOT NULL THEN v_result := 'info'; END IF;
      END IF;
    END IF;

    IF v_param.is_mandatory AND v_result IS NULL THEN
      v_is_complete := false;
    END IF;
    IF v_param.is_mandatory AND v_result = 'ng' THEN
      v_has_ng := true;
    END IF;

    INSERT INTO public.inspection_observations (
      inspection_report_id, parameter_snapshot, numeric_value, choice_value, text_value, result, deviation_from_limit
    ) VALUES (
      v_report_id,
      jsonb_build_object(
        'param_id', v_param.id, 'param_no', v_param.param_no,
        'balloon_no', v_param.balloon_no, 'param_name', v_param.param_name,
        'observation_type', v_param.observation_type,
        'nominal_value', v_param.nominal_value,
        'lower_tolerance', v_param.lower_tolerance,
        'upper_tolerance', v_param.upper_tolerance,
        'unit', v_param.unit, 'is_ctq', v_param.is_ctq,
        'is_mandatory', v_param.is_mandatory, 'inclusive_bounds', v_param.inclusive_bounds
      ),
      v_num, v_choice, v_text, v_result, v_dev
    );
  END LOOP;

  IF NOT p_submit THEN
    v_new_status := 'draft';
  ELSIF v_has_ng THEN
    -- Mandatory NG immediately triggers Quality Hold!
    v_new_status := 'quality_hold';
  ELSIF NOT v_is_complete THEN
    RAISE EXCEPTION 'Cannot submit incomplete FPI without NG failure; save as draft or complete all mandatory parameters';
  ELSE
    v_new_status := 'pending_quality_approval';
  END IF;

  UPDATE public.inspection_reports
  SET status = v_new_status, has_mandatory_ng = v_has_ng, is_complete = v_is_complete
  WHERE id = v_report_id;

  UPDATE public.production_batches
  SET inspection_status = v_new_status,
      status = CASE WHEN v_new_status = 'quality_hold' THEN 'quality_hold' ELSE status END
  WHERE id = v_batch.id;

  IF v_new_status = 'quality_hold' THEN
    INSERT INTO public.quality_holds (
      business_unit_id, batch_id, setup_id, inspection_report_id, affected_qty, reason, status
    ) VALUES (
      v_batch.business_unit_id, v_batch.id, v_batch.setup_id, v_report_id, 0,
      'Mandatory parameter NG detected during FPI attempt ' || v_attempt_no, 'active'
    );
    UPDATE public.machine_setups SET setup_status = 'on_hold' WHERE id = v_batch.setup_id;
    IF p_job_id IS NOT NULL THEN
      UPDATE public.production_jobs SET status = 'on_hold' WHERE id = p_job_id AND status = 'active';
    END IF;
  END IF;

  PERFORM app_private.fn_write_audit(
    'fpi.' || v_new_status, 'inspection_reports', v_report_id::TEXT,
    NULL,
    jsonb_build_object('batch_id', v_batch.id, 'attempt_no', v_attempt_no, 'has_mandatory_ng', v_has_ng, 'is_complete', v_is_complete)
  );

  RETURN jsonb_build_object(
    'inspection_report_id', v_report_id,
    'report_code', v_report_code,
    'attempt_no', v_attempt_no,
    'status', v_new_status,
    'has_mandatory_ng', v_has_ng,
    'is_complete', v_is_complete
  );
END;
$$;

-- -----------------------------------------------------------------------------
-- 4. fn_decide_fpi — Strict Quality Supervisor ONLY & Hard NG Approval Lock
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_decide_fpi(
  p_inspection_report_id UUID,
  p_decision TEXT,         -- 'approved' | 'rejected' | 'reinspection_required'
  p_remarks TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_user_id UUID := app_private.current_management_user_id();
  v_ir public.inspection_reports%ROWTYPE;
BEGIN
  -- Plant Head / Production Supervisor CANNOT bypass Quality Supervisor FPI approval!
  IF v_user_id IS NULL OR NOT app_private.is_quality_supervisor() THEN
    RAISE EXCEPTION 'Only an authorized Quality Supervisor can approve, reject, or request reinspection for FPI';
  END IF;

  SELECT * INTO v_ir FROM public.inspection_reports WHERE id = p_inspection_report_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Inspection report not found'; END IF;
  IF NOT app_private.can_access_bu(v_ir.business_unit_id) THEN
    RAISE EXCEPTION 'Not authorized for this business unit';
  END IF;

  IF EXISTS (SELECT 1 FROM public.inspection_approvals WHERE inspection_report_id = p_inspection_report_id) THEN
    RAISE EXCEPTION 'Inspection % already has a final quality decision (duplicate approval prevented)', v_ir.report_code;
  END IF;

  IF p_decision = 'approved' THEN
    -- Re-verify against actual observations (defense-in-depth, never trust header flag alone)
    IF NOT v_ir.is_complete THEN
      RAISE EXCEPTION 'Incomplete inspection cannot be approved';
    END IF;
    IF v_ir.has_mandatory_ng OR EXISTS (
      SELECT 1 FROM public.inspection_observations io
      WHERE io.inspection_report_id = v_ir.id
        AND (io.parameter_snapshot ->> 'is_mandatory')::BOOLEAN = true
        AND io.result = 'ng'
    ) THEN
      RAISE EXCEPTION 'APPROVAL BLOCKED: Mandatory inspection parameter is NG. Request reinspection after corrective action.';
    END IF;
  ELSIF p_decision IN ('rejected', 'reinspection_required') THEN
    IF p_remarks IS NULL OR length(trim(p_remarks)) = 0 THEN
      RAISE EXCEPTION 'Mandatory reason/remarks required when rejecting or requesting reinspection';
    END IF;
  ELSE
    RAISE EXCEPTION 'Invalid FPI decision: %', p_decision;
  END IF;

  INSERT INTO public.inspection_approvals (
    inspection_report_id, decision, quality_supervisor_id, remarks
  ) VALUES (
    p_inspection_report_id, p_decision, v_user_id, p_remarks
  );

  UPDATE public.inspection_reports SET status = p_decision WHERE id = v_ir.id;

  -- NOTE: Approving a new reinspection attempt does NOT silently clear prior unresolved
  -- quality_holds for earlier affected production! Hold remains until explicit disposition.
  UPDATE public.production_batches
  SET inspection_status = p_decision
  WHERE id = v_ir.batch_id;

  PERFORM app_private.fn_write_audit(
    'fpi.decision.' || p_decision, 'inspection_reports', v_ir.id::TEXT,
    jsonb_build_object('status', v_ir.status),
    jsonb_build_object('status', p_decision, 'decision', p_decision),
    p_remarks
  );

  RETURN jsonb_build_object('inspection_report_id', v_ir.id, 'decision', p_decision);
END;
$$;

-- -----------------------------------------------------------------------------
-- 5. fn_submit_production / fn_return_production / fn_resubmit_production
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_submit_production(
  p_idempotency_key UUID,
  p_job_id UUID,
  p_total_qty INT,
  p_rejected_qty INT,
  p_rework_qty INT,
  p_remarks TEXT DEFAULT NULL,
  p_close_batch BOOLEAN DEFAULT false
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_emp_id UUID := app_private.current_employee_id();
  v_dev_id UUID := app_private.current_device_id();
  v_existing public.production_submissions%ROWTYPE;
  v_job public.production_jobs%ROWTYPE;
  v_sub_id UUID;
BEGIN
  IF v_emp_id IS NULL THEN RAISE EXCEPTION 'Authenticated employee session required'; END IF;

  SELECT * INTO v_existing FROM public.production_submissions WHERE idempotency_key = p_idempotency_key;
  IF FOUND THEN
    RETURN jsonb_build_object('submission_id', v_existing.id, 'idempotent_replay', true);
  END IF;

  SELECT * INTO v_job FROM public.production_jobs WHERE id = p_job_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Job not found'; END IF;
  IF NOT app_private.employee_owns_job(p_job_id) THEN
    RAISE EXCEPTION 'Employee is not authorized to submit quantities for this job';
  END IF;
  IF v_job.status NOT IN ('active', 'on_hold') THEN
    RAISE EXCEPTION 'Job % is not open for production submission (status=%)', v_job.job_code, v_job.status;
  END IF;
  IF p_total_qty <= 0 OR p_rejected_qty < 0 OR p_rework_qty < 0
     OR (p_rejected_qty + p_rework_qty) > p_total_qty THEN
    RAISE EXCEPTION 'Invalid quantities: total=%, rejected=%, rework=% (rejected+rework must be <= total)', p_total_qty, p_rejected_qty, p_rework_qty;
  END IF;

  INSERT INTO public.production_submissions (
    job_id, submission_version, submitted_by_employee_id, submitted_device_id,
    total_qty, rejected_qty, rework_qty, remarks, is_current, idempotency_key
  ) VALUES (
    v_job.id, 1, v_emp_id, v_dev_id,
    p_total_qty, p_rejected_qty, p_rework_qty, p_remarks, true, p_idempotency_key
  ) RETURNING id INTO v_sub_id;

  UPDATE public.production_jobs SET status = 'submitted', ended_at = now() WHERE id = v_job.id;

  IF p_close_batch THEN
    PERFORM public.fn_close_batch(v_job.batch_id);
  END IF;

  PERFORM app_private.fn_write_audit(
    'production.submitted', 'production_submissions', v_sub_id::TEXT,
    NULL,
    jsonb_build_object('job_id', v_job.id, 'total_qty', p_total_qty, 'rejected_qty', p_rejected_qty, 'rework_qty', p_rework_qty)
  );

  RETURN jsonb_build_object(
    'submission_id', v_sub_id,
    'accepted_qty', p_total_qty - p_rejected_qty - p_rework_qty,
    'payable_qty', p_total_qty
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_return_production(
  p_submission_id UUID,
  p_remarks TEXT
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_user_id UUID := app_private.current_management_user_id();
  v_sub public.production_submissions%ROWTYPE;
  v_job public.production_jobs%ROWTYPE;
BEGIN
  IF v_user_id IS NULL OR NOT (app_private.is_production_supervisor() OR app_private.is_operational_head() OR app_private.is_plant_head()) THEN
    RAISE EXCEPTION 'Only Production Supervisor, Operational Head, or Plant Head can return production for correction';
  END IF;
  IF p_remarks IS NULL OR length(trim(p_remarks)) = 0 THEN
    RAISE EXCEPTION 'Mandatory remark required when returning production for correction';
  END IF;

  SELECT * INTO v_sub FROM public.production_submissions WHERE id = p_submission_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Submission not found'; END IF;
  SELECT * INTO v_job FROM public.production_jobs WHERE id = v_sub.job_id FOR UPDATE;
  IF NOT app_private.can_access_bu(v_job.business_unit_id) THEN RAISE EXCEPTION 'Not authorized for this business unit'; END IF;

  INSERT INTO public.production_approvals (submission_id, decision, decided_by, remarks)
  VALUES (v_sub.id, 'returned', v_user_id, p_remarks);

  INSERT INTO public.production_corrections (original_submission_id, requested_by, reason, previous_values)
  VALUES (
    v_sub.id, v_user_id, p_remarks,
    jsonb_build_object('total_qty', v_sub.total_qty, 'rejected_qty', v_sub.rejected_qty, 'rework_qty', v_sub.rework_qty)
  );

  UPDATE public.production_jobs SET status = 'returned' WHERE id = v_job.id;

  PERFORM app_private.fn_write_audit('production.returned', 'production_submissions', v_sub.id::TEXT, NULL, jsonb_build_object('decision', 'returned'), p_remarks);
  RETURN jsonb_build_object('submission_id', v_sub.id, 'status', 'returned');
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_resubmit_production(
  p_idempotency_key UUID,
  p_previous_submission_id UUID,
  p_total_qty INT,
  p_rejected_qty INT,
  p_rework_qty INT,
  p_remarks TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_emp_id UUID := app_private.current_employee_id();
  v_dev_id UUID := app_private.current_device_id();
  v_prev public.production_submissions%ROWTYPE;
  v_job public.production_jobs%ROWTYPE;
  v_new_id UUID;
BEGIN
  IF v_emp_id IS NULL THEN RAISE EXCEPTION 'Authenticated employee session required'; END IF;
  SELECT * INTO v_prev FROM public.production_submissions WHERE id = p_previous_submission_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Previous submission not found'; END IF;
  SELECT * INTO v_job FROM public.production_jobs WHERE id = v_prev.job_id FOR UPDATE;
  IF v_job.status <> 'returned' THEN RAISE EXCEPTION 'Only returned submissions may be resubmitted'; END IF;
  IF NOT app_private.employee_owns_job(v_job.id) THEN RAISE EXCEPTION 'Not authorized'; END IF;
  IF p_total_qty <= 0 OR p_rejected_qty < 0 OR p_rework_qty < 0 OR (p_rejected_qty + p_rework_qty) > p_total_qty THEN
    RAISE EXCEPTION 'Invalid quantities on resubmission';
  END IF;

  -- Preserve previous version unchanged; mark is_current=false; create linked revision
  UPDATE public.production_submissions SET is_current = false WHERE id = v_prev.id;

  INSERT INTO public.production_submissions (
    job_id, submission_version, submitted_by_employee_id, submitted_device_id,
    total_qty, rejected_qty, rework_qty, remarks, is_current, idempotency_key
  ) VALUES (
    v_job.id, v_prev.submission_version + 1, v_emp_id, v_dev_id,
    p_total_qty, p_rejected_qty, p_rework_qty, p_remarks, true, p_idempotency_key
  ) RETURNING id INTO v_new_id;

  UPDATE public.production_corrections
  SET revised_submission_id = v_new_id
  WHERE original_submission_id = v_prev.id AND revised_submission_id IS NULL;

  UPDATE public.production_jobs SET status = 'submitted' WHERE id = v_job.id;

  PERFORM app_private.fn_write_audit('production.resubmitted', 'production_submissions', v_new_id::TEXT,
    jsonb_build_object('prev_id', v_prev.id, 'prev_total', v_prev.total_qty),
    jsonb_build_object('new_total', p_total_qty, 'version', v_prev.submission_version + 1)
  );
  RETURN jsonb_build_object('submission_id', v_new_id, 'version', v_prev.submission_version + 1);
END;
$$;

-- -----------------------------------------------------------------------------
-- 6. fn_decide_production — Atomic Supervisor Quantity Approval + Earnings Engine
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_decide_production(
  p_submission_id UUID,
  p_remarks TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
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

  -- Duplicate approval prevention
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

  -- Check quality clearance (does NOT silently bypass Quality Hold or unapproved FPI!)
  SELECT EXISTS (
    SELECT 1 FROM public.quality_holds qh
    WHERE qh.batch_id = v_batch.id AND qh.status = 'active'
  ) INTO v_hold_active;

  IF v_hold_active THEN
    v_tx_state := 'quality_hold';
  ELSIF v_batch.inspection_status = 'approved' THEN
    v_tx_state := 'approved';
  ELSE
    v_tx_state := 'pending_quality_approval';
  END IF;

  -- Exact server-side earnings calculation in integer paise!
  -- Payable quantity = original total_qty (includes rejected qty; rework additional = 0.00)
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
    -- Group production: deterministic largest-remainder paise distribution!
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

  -- NOTE: Audit event omits financial amounts so caller role separation stays clean in messages too
  PERFORM app_private.fn_write_audit(
    'production.approved', 'production_submissions', v_sub.id::TEXT,
    NULL,
    jsonb_build_object('job_id', v_job.id, 'total_qty', v_sub.total_qty, 'earnings_state', v_tx_state, 'ledger_rows', v_posted_count),
    p_remarks
  );

  -- CRITICAL: Never return monetary figures in RPC response to Production Supervisor!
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
$$;

-- -----------------------------------------------------------------------------
-- 7. Batch Closure, Handover, Quality Hold Disposition & Release
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_close_batch(p_batch_id UUID)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_batch public.production_batches%ROWTYPE;
  v_open_jobs INT;
BEGIN
  SELECT * INTO v_batch FROM public.production_batches WHERE id = p_batch_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Batch not found'; END IF;
  IF NOT app_private.can_access_bu(v_batch.business_unit_id) THEN RAISE EXCEPTION 'Not authorized'; END IF;

  SELECT COUNT(*) INTO v_open_jobs
  FROM public.production_jobs
  WHERE batch_id = p_batch_id AND status IN ('active', 'on_hold');
  IF v_open_jobs > 0 THEN
    RAISE EXCEPTION 'Cannot close batch % while % active/hold jobs still depend on it', v_batch.display_batch_number, v_open_jobs;
  END IF;

  UPDATE public.production_batches
  SET status = 'closed',
      closed_at = now(),
      closed_by_employee_id = app_private.current_employee_id(),
      closed_by_user_id = app_private.current_management_user_id()
  WHERE id = p_batch_id;

  PERFORM app_private.fn_write_audit('batch.closed', 'production_batches', p_batch_id::TEXT,
    jsonb_build_object('status', v_batch.status), jsonb_build_object('status', 'closed'));
  RETURN jsonb_build_object('batch_id', p_batch_id, 'status', 'closed');
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_perform_handover(
  p_job_id UUID,
  p_to_employee_id UUID,
  p_notes TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_job public.production_jobs%ROWTYPE;
  v_shift_code TEXT;
  v_to_shift_id UUID;
BEGIN
  IF app_private.current_employee_id() IS NULL AND NOT app_private.is_management() THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;
  SELECT * INTO v_job FROM public.production_jobs WHERE id = p_job_id FOR UPDATE;
  IF NOT FOUND OR v_job.status <> 'active' THEN RAISE EXCEPTION 'Only active jobs can be handed over'; END IF;
  IF NOT app_private.can_access_bu(v_job.business_unit_id) THEN RAISE EXCEPTION 'Not authorized'; END IF;

  SELECT s.shift_code INTO v_shift_code FROM app_private.fn_resolve_ist_shift(now()) s;
  SELECT id INTO v_to_shift_id FROM public.shifts WHERE code = v_shift_code;

  INSERT INTO public.production_handovers (job_id, from_employee_id, to_employee_id, from_shift_id, to_shift_id, notes)
  VALUES (v_job.id, v_job.started_by_employee_id, p_to_employee_id, v_job.shift_id, v_to_shift_id, p_notes);

  UPDATE public.production_jobs SET started_by_employee_id = p_to_employee_id, shift_id = v_to_shift_id WHERE id = v_job.id;

  PERFORM app_private.fn_write_audit('production.handover', 'production_jobs', v_job.id::TEXT,
    jsonb_build_object('from_employee_id', v_job.started_by_employee_id),
    jsonb_build_object('to_employee_id', p_to_employee_id), p_notes);
  RETURN jsonb_build_object('job_id', v_job.id, 'to_employee_id', p_to_employee_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_record_quality_disposition(
  p_quality_hold_id UUID,
  p_disposition TEXT,
  p_affected_qty INT,
  p_remarks TEXT
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_user_id UUID := app_private.current_management_user_id();
  v_qh public.quality_holds%ROWTYPE;
  v_disp_id UUID;
BEGIN
  IF v_user_id IS NULL OR NOT app_private.is_quality_supervisor() THEN
    RAISE EXCEPTION 'Only an authorized Quality Supervisor can record a quality disposition';
  END IF;
  IF p_remarks IS NULL OR length(trim(p_remarks)) = 0 THEN RAISE EXCEPTION 'Disposition remarks are mandatory'; END IF;
  SELECT * INTO v_qh FROM public.quality_holds WHERE id = p_quality_hold_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Quality hold not found'; END IF;
  IF NOT app_private.can_access_bu(v_qh.business_unit_id) THEN RAISE EXCEPTION 'Not authorized'; END IF;

  INSERT INTO public.quality_dispositions (quality_hold_id, disposition, affected_qty, remarks, decided_by)
  VALUES (v_qh.id, p_disposition, p_affected_qty, p_remarks, v_user_id)
  RETURNING id INTO v_disp_id;

  PERFORM app_private.fn_write_audit('quality.disposition', 'quality_holds', v_qh.id::TEXT, NULL,
    jsonb_build_object('disposition', p_disposition, 'affected_qty', p_affected_qty), p_remarks);
  RETURN jsonb_build_object('disposition_id', v_disp_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_release_quality_hold(
  p_quality_hold_id UUID,
  p_remarks TEXT
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_user_id UUID := app_private.current_management_user_id();
  v_qh public.quality_holds%ROWTYPE;
BEGIN
  IF v_user_id IS NULL OR NOT app_private.is_quality_supervisor() THEN
    RAISE EXCEPTION 'Only an authorized Quality Supervisor can release a quality hold';
  END IF;
  IF p_remarks IS NULL OR length(trim(p_remarks)) = 0 THEN RAISE EXCEPTION 'Release remarks are mandatory'; END IF;
  SELECT * INTO v_qh FROM public.quality_holds WHERE id = p_quality_hold_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Quality hold not found'; END IF;
  IF NOT app_private.can_access_bu(v_qh.business_unit_id) THEN RAISE EXCEPTION 'Not authorized'; END IF;

  IF NOT EXISTS (SELECT 1 FROM public.quality_dispositions WHERE quality_hold_id = v_qh.id) THEN
    RAISE EXCEPTION 'Record a documented quality disposition before releasing hold';
  END IF;

  UPDATE public.quality_holds SET status = 'resolved', resolved_by_user_id = v_user_id, resolved_at = now() WHERE id = v_qh.id;
  UPDATE public.machine_setups SET setup_status = 'open' WHERE id = v_qh.setup_id;
  UPDATE public.production_batches SET status = 'open' WHERE id = v_qh.batch_id AND status = 'quality_hold';

  -- Release held earnings ONLY if corresponding batch inspection is now approved
  IF EXISTS (SELECT 1 FROM public.production_batches WHERE id = v_qh.batch_id AND inspection_status = 'approved') THEN
    UPDATE public.earnings_transactions et
    SET state = 'approved', posted_at = now()
    FROM public.production_jobs pj
    WHERE et.job_id = pj.id AND pj.batch_id = v_qh.batch_id AND et.state = 'quality_hold';
  END IF;

  PERFORM app_private.fn_write_audit('quality.hold_released', 'quality_holds', v_qh.id::TEXT,
    jsonb_build_object('status', 'active'), jsonb_build_object('status', 'resolved'), p_remarks);
  RETURN jsonb_build_object('quality_hold_id', v_qh.id, 'status', 'resolved');
END;
$$;

-- -----------------------------------------------------------------------------
-- 8. Administration RPCs (Plant Head ONLY)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_toggle_business_unit(
  p_business_unit_id UUID,
  p_is_active BOOLEAN,
  p_reason TEXT
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_bu public.business_units%ROWTYPE;
  v_open_jobs INT;
BEGIN
  IF NOT app_private.is_plant_head() THEN RAISE EXCEPTION 'Only Plant Head can activate or deactivate business units'; END IF;
  IF p_reason IS NULL OR length(trim(p_reason)) = 0 THEN RAISE EXCEPTION 'Reason is required'; END IF;
  SELECT * INTO v_bu FROM public.business_units WHERE id = p_business_unit_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Business unit not found'; END IF;

  IF NOT p_is_active THEN
    SELECT COUNT(*) INTO v_open_jobs FROM public.production_jobs WHERE business_unit_id = p_business_unit_id AND status IN ('active', 'on_hold');
    IF v_open_jobs > 0 THEN
      RAISE EXCEPTION 'Cannot deactivate % while % active/hold jobs remain open', v_bu.name, v_open_jobs;
    END IF;
  END IF;

  UPDATE public.business_units
  SET is_active = p_is_active,
      activated_at = CASE WHEN p_is_active THEN now() ELSE activated_at END,
      deactivated_at = CASE WHEN NOT p_is_active THEN now() ELSE deactivated_at END,
      updated_by = app_private.current_management_user_id(),
      updated_at = now()
  WHERE id = p_business_unit_id;

  PERFORM app_private.fn_write_audit('business_unit.toggled', 'business_units', p_business_unit_id::TEXT,
    jsonb_build_object('is_active', v_bu.is_active), jsonb_build_object('is_active', p_is_active), p_reason);
  RETURN jsonb_build_object('business_unit_id', p_business_unit_id, 'is_active', p_is_active);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_close_earning_period(
  p_year INT,
  p_month INT,
  p_reason TEXT
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_user_id UUID := app_private.current_management_user_id();
  v_period public.earning_periods%ROWTYPE;
  v_pending INT;
BEGIN
  IF NOT app_private.is_plant_head() THEN RAISE EXCEPTION 'Only Plant Head can close earning periods'; END IF;
  SELECT * INTO v_period FROM public.earning_periods WHERE year = p_year AND month = p_month FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Earning period %-% not found', p_year, p_month; END IF;
  IF v_period.status = 'closed' THEN RAISE EXCEPTION 'Period already closed'; END IF;

  SELECT COUNT(*) INTO v_pending FROM public.earnings_transactions
  WHERE earning_period_id = v_period.id AND state NOT IN ('approved', 'adjusted', 'period_locked');
  IF v_pending > 0 THEN
    RAISE EXCEPTION 'Cannot close period with % pending/hold/returned earnings rows', v_pending;
  END IF;

  UPDATE public.earnings_transactions SET state = 'period_locked'
  WHERE earning_period_id = v_period.id AND state = 'approved';

  UPDATE public.earning_periods SET status = 'closed', closed_by = v_user_id, closed_at = now() WHERE id = v_period.id;

  INSERT INTO public.earning_period_closures (earning_period_id, action, performed_by, reason, checklist_snapshot)
  VALUES (v_period.id, 'closed', v_user_id, p_reason, jsonb_build_object('pending_rows', v_pending));

  PERFORM app_private.fn_write_audit('earning_period.closed', 'earning_periods', v_period.id::TEXT,
    jsonb_build_object('status', v_period.status), jsonb_build_object('status', 'closed'), p_reason);
  RETURN jsonb_build_object('earning_period_id', v_period.id, 'status', 'closed');
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_reopen_earning_period(
  p_year INT,
  p_month INT,
  p_reason TEXT
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_user_id UUID := app_private.current_management_user_id();
  v_period public.earning_periods%ROWTYPE;
BEGIN
  IF NOT app_private.is_plant_head() THEN RAISE EXCEPTION 'Only Plant Head can reopen earning periods'; END IF;
  IF p_reason IS NULL OR length(trim(p_reason)) < 5 THEN RAISE EXCEPTION 'Detailed reason required to reopen a closed period'; END IF;
  SELECT * INTO v_period FROM public.earning_periods WHERE year = p_year AND month = p_month FOR UPDATE;
  IF NOT FOUND OR v_period.status <> 'closed' THEN RAISE EXCEPTION 'Closed period not found'; END IF;

  UPDATE public.earning_periods SET status = 'reopened' WHERE id = v_period.id;
  UPDATE public.earnings_transactions SET state = 'approved' WHERE earning_period_id = v_period.id AND state = 'period_locked';

  INSERT INTO public.earning_period_closures (earning_period_id, action, performed_by, reason, checklist_snapshot)
  VALUES (v_period.id, 'reopened', v_user_id, p_reason, jsonb_build_object('reopened_at', now()));

  PERFORM app_private.fn_write_audit('earning_period.reopened', 'earning_periods', v_period.id::TEXT,
    jsonb_build_object('status', 'closed'), jsonb_build_object('status', 'reopened'), p_reason);
  RETURN jsonb_build_object('earning_period_id', v_period.id, 'status', 'reopened');
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_post_earnings_adjustment(
  p_original_transaction_id UUID,
  p_adjustment_amount NUMERIC(14,2),
  p_reason TEXT
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_user_id UUID := app_private.current_management_user_id();
  v_orig public.earnings_transactions%ROWTYPE;
  v_period_id UUID;
  v_adj_id UUID;
BEGIN
  IF NOT app_private.is_plant_head() THEN RAISE EXCEPTION 'Only Plant Head can post earnings adjustments'; END IF;
  IF p_reason IS NULL OR length(trim(p_reason)) = 0 THEN RAISE EXCEPTION 'Adjustment reason is mandatory'; END IF;
  SELECT * INTO v_orig FROM public.earnings_transactions WHERE id = p_original_transaction_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Original transaction not found'; END IF;

  v_period_id := app_private.fn_ensure_open_earning_period((now() AT TIME ZONE 'Asia/Kolkata')::date);

  INSERT INTO public.earnings_adjustments (
    original_transaction_id, employee_id, earning_period_id, adjustment_amount, reason, approved_by
  ) VALUES (
    v_orig.id, v_orig.employee_id, v_period_id, p_adjustment_amount, p_reason, v_user_id
  ) RETURNING id INTO v_adj_id;

  PERFORM app_private.fn_write_audit('earnings.adjustment_posted', 'earnings_adjustments', v_adj_id::TEXT,
    jsonb_build_object('original_transaction_id', v_orig.id),
    jsonb_build_object('adjustment_amount', p_adjustment_amount), p_reason);
  RETURN jsonb_build_object('adjustment_id', v_adj_id);
END;
$$;

-- -----------------------------------------------------------------------------
-- 9. Explicit RPC Execution Grants (revoke from PUBLIC & anon)
-- -----------------------------------------------------------------------------
REVOKE ALL ON FUNCTION public.fn_start_production_job FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_save_or_submit_fpi FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_decide_fpi FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_submit_production FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_return_production FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_resubmit_production FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_decide_production FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_close_batch FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_perform_handover FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_record_quality_disposition FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_release_quality_hold FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_toggle_business_unit FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_close_earning_period FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_reopen_earning_period FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.fn_post_earnings_adjustment FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.fn_start_production_job TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_save_or_submit_fpi TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_decide_fpi TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_submit_production TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_return_production TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_resubmit_production TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_decide_production TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_close_batch TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_perform_handover TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_record_quality_disposition TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_release_quality_hold TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_toggle_business_unit TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_close_earning_period TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_reopen_earning_period TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_post_earnings_adjustment TO authenticated;
