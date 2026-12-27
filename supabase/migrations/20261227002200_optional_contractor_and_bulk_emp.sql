-- ============================================================================
-- Migration 022: Optional Contractor for Contract Employees, Auto Contractor
--                Codes, Effective-Dated Contractor Transfer History & Bulk RPC
-- ============================================================================

-- 1. Allow CONTRACT employees to exist with contractor_id = NULL (Unassigned).
--    DIRECT employees must still have contractor_id = NULL.
ALTER TABLE public.employees
  DROP CONSTRAINT IF EXISTS chk_contract_requires_contractor;

ALTER TABLE public.employees
  ADD CONSTRAINT chk_direct_has_no_contractor
  CHECK (employment_type <> 'direct' OR contractor_id IS NULL);

-- 2. Effective-dated Contractor Assignment / Transfer History
CREATE TABLE IF NOT EXISTS public.employee_contractor_history (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  employee_id UUID NOT NULL REFERENCES public.employees(id) ON DELETE CASCADE,
  contractor_id UUID REFERENCES public.contractors(id),
  employment_type TEXT NOT NULL CHECK (employment_type IN ('direct', 'contract')),
  effective_from DATE NOT NULL DEFAULT (now() AT TIME ZONE 'Asia/Kolkata')::date,
  effective_until DATE,
  reason TEXT,
  assigned_by UUID,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_ech_employee
  ON public.employee_contractor_history (employee_id, effective_from DESC);

ALTER TABLE public.employee_contractor_history ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS ech_read_policy ON public.employee_contractor_history;
CREATE POLICY ech_read_policy ON public.employee_contractor_history
  FOR SELECT TO authenticated
  USING (
    app_private.is_plant_head()
    OR app_private.is_operational_head()
    OR app_private.current_employee_id() = employee_id
  );

DROP POLICY IF EXISTS ech_write_policy ON public.employee_contractor_history;
CREATE POLICY ech_write_policy ON public.employee_contractor_history
  FOR ALL TO authenticated
  USING (app_private.is_plant_head())
  WITH CHECK (app_private.is_plant_head());

-- 3. Auto-generate Contractor Code helper (CONT-001, CONT-002, ...)
CREATE OR REPLACE FUNCTION app_private.fn_next_contractor_code()
RETURNS TEXT
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_seq INT := 1;
  v_code TEXT;
BEGIN
  LOOP
    v_code := 'CONT-' || lpad(v_seq::text, 3, '0');
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.contractors WHERE upper(code) = v_code);
    v_seq := v_seq + 1;
  END LOOP;
  RETURN v_code;
END;
$$;

-- 4. Dedicated Upsert Contractor RPC (ONLY Contractor Name mandatory!)
CREATE OR REPLACE FUNCTION public.fn_upsert_contractor_v2(p_data JSONB)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_actor UUID := app_private.current_management_user_id();
  v_id UUID := NULLIF(p_data->>'id', '')::uuid;
  v_name TEXT := trim(COALESCE(p_data->>'name', ''));
  v_code TEXT := trim(COALESCE(p_data->>'code', ''));
  v_active BOOLEAN := COALESCE((p_data->>'is_active')::boolean, true);
BEGIN
  IF v_actor IS NULL OR NOT app_private.is_plant_head() THEN
    RAISE EXCEPTION 'Only Plant Head can manage contractors';
  END IF;
  IF v_name = '' THEN
    RAISE EXCEPTION 'Contractor Name is required';
  END IF;

  IF v_id IS NULL THEN
    SELECT id INTO v_id FROM public.contractors
    WHERE (v_code <> '' AND upper(code) = upper(v_code))
       OR lower(name) = lower(v_name)
    LIMIT 1;
  END IF;

  IF v_id IS NULL THEN
    IF v_code = '' THEN
      v_code := app_private.fn_next_contractor_code();
    END IF;
    INSERT INTO public.contractors (code, name, contact_person, phone, email, remarks, is_active)
    VALUES (
      v_code, v_name,
      NULLIF(trim(COALESCE(p_data->>'contact_person', '')), ''),
      NULLIF(trim(COALESCE(p_data->>'phone', '')), ''),
      NULLIF(trim(COALESCE(p_data->>'email', '')), ''),
      NULLIF(trim(COALESCE(p_data->>'remarks', '')), ''),
      v_active
    ) RETURNING id, code INTO v_id, v_code;
  ELSE
    UPDATE public.contractors
    SET code = CASE WHEN v_code <> '' THEN v_code ELSE code END,
        name = v_name,
        contact_person = CASE WHEN p_data ? 'contact_person' THEN NULLIF(trim(COALESCE(p_data->>'contact_person', '')), '') ELSE contact_person END,
        phone = CASE WHEN p_data ? 'phone' THEN NULLIF(trim(COALESCE(p_data->>'phone', '')), '') ELSE phone END,
        email = CASE WHEN p_data ? 'email' THEN NULLIF(trim(COALESCE(p_data->>'email', '')), '') ELSE email END,
        remarks = CASE WHEN p_data ? 'remarks' THEN NULLIF(trim(COALESCE(p_data->>'remarks', '')), '') ELSE remarks END,
        is_active = v_active,
        updated_at = now()
    WHERE id = v_id
    RETURNING code INTO v_code;
  END IF;

  INSERT INTO public.audit_events (
    actor_user_id, actor_role, action, entity_type, entity_id, revised_value
  ) VALUES (
    v_actor, 'plant_head', 'contractor.upserted', 'contractors', v_id::text,
    jsonb_build_object('code', v_code, 'name', v_name, 'is_active', v_active)
  );

  RETURN jsonb_build_object('id', v_id, 'code', v_code, 'name', v_name);
END;
$$;

-- 5. Dedicated Upsert Employee RPC (Business Unit & Contractor BOTH OPTIONAL!)
CREATE OR REPLACE FUNCTION public.fn_upsert_employee_v2(p_data JSONB)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_actor UUID := app_private.current_management_user_id();
  v_id UUID := NULLIF(p_data->>'id', '')::uuid;
  v_code TEXT := trim(COALESCE(p_data->>'employee_code', ''));
  v_name TEXT := trim(COALESCE(p_data->>'full_name', ''));
  v_type TEXT := CASE WHEN lower(COALESCE(p_data->>'employment_type', 'contract')) = 'direct' THEN 'direct' ELSE 'contract' END;
  v_bu_id UUID := NULLIF(trim(COALESCE(p_data->>'default_bu_id', '')), '')::uuid;
  v_contr_id UUID := NULLIF(trim(COALESCE(p_data->>'contractor_id', '')), '')::uuid;
  v_contr_ref TEXT := trim(COALESCE(NULLIF(p_data->>'contractor_code', ''), COALESCE(p_data->>'contractor_name', '')));
  v_prev_contr UUID;
  v_prev_type TEXT;
  v_today DATE := (now() AT TIME ZONE 'Asia/Kolkata')::date;
BEGIN
  IF v_actor IS NULL OR NOT app_private.is_plant_head() THEN
    RAISE EXCEPTION 'Only Plant Head can manage employees';
  END IF;
  IF v_code = '' OR v_name = '' THEN
    RAISE EXCEPTION 'Employee Code and Full Name are required';
  END IF;

  -- Never look up blank contractor strings!
  IF v_type = 'direct' THEN
    v_contr_id := NULL;
  ELSIF v_contr_id IS NULL AND v_contr_ref <> '' THEN
    SELECT id INTO v_contr_id FROM public.contractors
    WHERE upper(code) = upper(v_contr_ref) OR lower(name) = lower(v_contr_ref)
    LIMIT 1;
    IF v_contr_id IS NULL THEN
      RAISE EXCEPTION 'Contractor "%" not found. Leave blank to assign later.', v_contr_ref;
    END IF;
  END IF;

  IF v_id IS NULL THEN
    SELECT id, contractor_id, employment_type INTO v_id, v_prev_contr, v_prev_type
    FROM public.employees WHERE employee_code = v_code LIMIT 1;
  ELSE
    SELECT contractor_id, employment_type INTO v_prev_contr, v_prev_type
    FROM public.employees WHERE id = v_id;
  END IF;

  IF v_id IS NULL THEN
    INSERT INTO public.employees (
      employee_code, full_name, employment_type, contractor_id,
      default_bu_id, designation, profile_photo_url, is_active, created_by
    ) VALUES (
      v_code, v_name, v_type, v_contr_id, v_bu_id,
      NULLIF(trim(COALESCE(p_data->>'designation', '')), ''),
      NULLIF(trim(COALESCE(p_data->>'profile_photo_url', '')), ''),
      COALESCE((p_data->>'is_active')::boolean, true),
      v_actor
    ) RETURNING id INTO v_id;

    IF v_bu_id IS NOT NULL THEN
      INSERT INTO public.employee_business_units (employee_id, business_unit_id, effective_from, is_active)
      VALUES (v_id, v_bu_id, v_today, true)
      ON CONFLICT (employee_id, business_unit_id, effective_from) DO UPDATE SET is_active = true, effective_until = NULL;
    END IF;

    INSERT INTO public.employee_contractor_history (
      employee_id, contractor_id, employment_type, effective_from, reason, assigned_by
    ) VALUES (
      v_id, v_contr_id, v_type, v_today, 'Initial registration', v_actor
    );
  ELSE
    UPDATE public.employees
    SET employee_code = v_code,
        full_name = v_name,
        employment_type = v_type,
        contractor_id = v_contr_id,
        default_bu_id = CASE WHEN p_data ? 'default_bu_id' THEN v_bu_id ELSE default_bu_id END,
        designation = CASE WHEN p_data ? 'designation' THEN NULLIF(trim(COALESCE(p_data->>'designation', '')), '') ELSE designation END,
        profile_photo_url = CASE WHEN p_data ? 'profile_photo_url' THEN NULLIF(trim(COALESCE(p_data->>'profile_photo_url', '')), '') ELSE profile_photo_url END,
        is_active = COALESCE((p_data->>'is_active')::boolean, is_active),
        updated_at = now()
    WHERE id = v_id;

    IF v_bu_id IS NOT NULL THEN
      INSERT INTO public.employee_business_units (employee_id, business_unit_id, effective_from, is_active)
      VALUES (v_id, v_bu_id, v_today, true)
      ON CONFLICT (employee_id, business_unit_id, effective_from) DO UPDATE SET is_active = true, effective_until = NULL;
    END IF;

    IF v_prev_contr IS DISTINCT FROM v_contr_id OR v_prev_type IS DISTINCT FROM v_type THEN
      UPDATE public.employee_contractor_history
      SET effective_until = GREATEST(effective_from, v_today - 1)
      WHERE employee_id = v_id AND effective_until IS NULL;

      INSERT INTO public.employee_contractor_history (
        employee_id, contractor_id, employment_type, effective_from, reason, assigned_by
      ) VALUES (
        v_id, v_contr_id, v_type, v_today, 'Employee master update', v_actor
      );
    END IF;
  END IF;

  RETURN jsonb_build_object('id', v_id, 'employee_code', v_code);
END;
$$;

-- 6. Bulk Employee Update RPC (Contractor, BU, Employment Type, Active/Inactive)
CREATE OR REPLACE FUNCTION public.fn_bulk_update_employees(
  p_employee_ids UUID[],
  p_action TEXT, -- 'assign_contractor' | 'clear_contractor' | 'assign_bu' | 'change_employment_type' | 'activate' | 'deactivate'
  p_contractor_id UUID DEFAULT NULL,
  p_business_unit_id UUID DEFAULT NULL,
  p_employment_type TEXT DEFAULT NULL,
  p_effective_from DATE DEFAULT NULL,
  p_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_actor UUID := app_private.current_management_user_id();
  v_eff DATE := COALESCE(p_effective_from, (now() AT TIME ZONE 'Asia/Kolkata')::date);
  v_eid UUID;
  v_count INT := 0;
  v_reason TEXT := COALESCE(NULLIF(trim(p_reason), ''), 'Bulk update via Employee Master');
BEGIN
  IF v_actor IS NULL OR NOT app_private.is_plant_head() THEN
    RAISE EXCEPTION 'Only Plant Head can perform bulk employee updates';
  END IF;
  IF p_employee_ids IS NULL OR COALESCE(array_length(p_employee_ids, 1), 0) = 0 THEN
    RAISE EXCEPTION 'Select at least one employee';
  END IF;

  IF p_action = 'assign_contractor' THEN
    IF p_contractor_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.contractors WHERE id = p_contractor_id) THEN
      RAISE EXCEPTION 'Valid contractor is required';
    END IF;
    FOREACH v_eid IN ARRAY p_employee_ids LOOP
      UPDATE public.employee_contractor_history
      SET effective_until = GREATEST(effective_from, v_eff - 1)
      WHERE employee_id = v_eid AND effective_until IS NULL;

      UPDATE public.employees
      SET employment_type = 'contract', contractor_id = p_contractor_id, updated_at = now()
      WHERE id = v_eid;

      INSERT INTO public.employee_contractor_history (
        employee_id, contractor_id, employment_type, effective_from, reason, assigned_by
      ) VALUES (v_eid, p_contractor_id, 'contract', v_eff, v_reason, v_actor);
      v_count := v_count + 1;
    END LOOP;

  ELSIF p_action = 'clear_contractor' THEN
    UPDATE public.employee_contractor_history
    SET effective_until = GREATEST(effective_from, v_eff - 1)
    WHERE employee_id = ANY(p_employee_ids) AND effective_until IS NULL;

    UPDATE public.employees
    SET contractor_id = NULL, updated_at = now()
    WHERE id = ANY(p_employee_ids);
    GET DIAGNOSTICS v_count = ROW_COUNT;

  ELSIF p_action = 'assign_bu' THEN
    IF p_business_unit_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.business_units WHERE id = p_business_unit_id) THEN
      RAISE EXCEPTION 'Valid business unit is required';
    END IF;
    FOREACH v_eid IN ARRAY p_employee_ids LOOP
      UPDATE public.employees
      SET default_bu_id = p_business_unit_id, updated_at = now()
      WHERE id = v_eid;

      INSERT INTO public.employee_business_units (employee_id, business_unit_id, effective_from, is_active)
      VALUES (v_eid, p_business_unit_id, v_eff, true)
      ON CONFLICT (employee_id, business_unit_id, effective_from)
      DO UPDATE SET is_active = true, effective_until = NULL;
      v_count := v_count + 1;
    END LOOP;

  ELSIF p_action = 'change_employment_type' THEN
    IF p_employment_type NOT IN ('direct', 'contract') THEN
      RAISE EXCEPTION 'Employment type must be direct or contract';
    END IF;
    UPDATE public.employees
    SET employment_type = p_employment_type,
        contractor_id = CASE WHEN p_employment_type = 'direct' THEN NULL ELSE contractor_id END,
        updated_at = now()
    WHERE id = ANY(p_employee_ids);
    GET DIAGNOSTICS v_count = ROW_COUNT;

  ELSIF p_action = 'activate' THEN
    UPDATE public.employees SET is_active = true, updated_at = now() WHERE id = ANY(p_employee_ids);
    GET DIAGNOSTICS v_count = ROW_COUNT;

  ELSIF p_action = 'deactivate' THEN
    UPDATE public.employees SET is_active = false, updated_at = now() WHERE id = ANY(p_employee_ids);
    GET DIAGNOSTICS v_count = ROW_COUNT;

  ELSE
    RAISE EXCEPTION 'Unsupported bulk action: %', p_action;
  END IF;

  INSERT INTO public.audit_events (
    actor_user_id, actor_role, action, entity_type, entity_id, revised_value, reason
  ) VALUES (
    v_actor, 'plant_head', 'employee.bulk_' || p_action, 'employees', 'bulk:' || v_count::text,
    jsonb_build_object('count', v_count, 'contractor_id', p_contractor_id, 'business_unit_id', p_business_unit_id, 'employment_type', p_employment_type, 'effective_from', v_eff),
    v_reason
  );

  RETURN jsonb_build_object('updated_count', v_count, 'action', p_action);
END;
$$;

-- 7. Update `fn_import_seven_sheet_master` so blank contractor NEVER fails
--    and matches existing contractors by code OR name when populated!
CREATE OR REPLACE FUNCTION public.fn_import_seven_sheet_master(p_payload JSONB)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_actor UUID := app_private.current_management_user_id();
  v_row JSONB;
  v_bu_id UUID;
  v_bu_ids UUID[];
  v_bu_part TEXT;
  v_cont_id UUID;
  v_cont_ref TEXT;
  v_emp_type TEXT;
  v_cust_id UUID;
  v_part_id UUID;
  v_op_id UUID;
  v_po_id UUID;
  v_mach_id UUID;
  v_mach_code TEXT;
  v_emp_id UUID;
  v_tpl_id UUID;
  v_rev_id UUID;
  v_new_cnt INT := 0;
  v_upd_cnt INT := 0;
  v_today DATE := (now() AT TIME ZONE 'Asia/Kolkata')::date;
BEGIN
  IF v_actor IS NULL OR NOT app_private.is_plant_head() THEN
    RAISE EXCEPTION 'Only Plant Head can import master data';
  END IF;

  -- 1. Employees (Business Unit & Contractor BOTH OPTIONAL; NEVER lookup blank contractor!)
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'employees', '[]'::jsonb)) LOOP
    v_bu_ids := ARRAY[]::UUID[];
    IF COALESCE(trim(v_row->>'business_unit'), '') <> '' THEN
      FOR v_bu_part IN SELECT trim(x) FROM unnest(string_to_array(v_row->>'business_unit', ',')) x WHERE trim(x) <> '' LOOP
        SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(v_bu_part) LIMIT 1;
        IF v_bu_id IS NOT NULL THEN
          v_bu_ids := array_append(v_bu_ids, v_bu_id);
        END IF;
      END LOOP;
    END IF;

    v_emp_type := CASE WHEN lower(COALESCE(v_row->>'category', 'direct')) = 'contract' THEN 'contract' ELSE 'direct' END;
    v_cont_id := NULL;
    v_cont_ref := trim(COALESCE(NULLIF(v_row->>'contractor_code', ''), COALESCE(v_row->>'contractor_name', '')));
    IF v_emp_type = 'contract' AND v_cont_ref <> '' THEN
      SELECT id INTO v_cont_id FROM public.contractors
      WHERE upper(code) = upper(v_cont_ref) OR lower(name) = lower(v_cont_ref)
      LIMIT 1;
      IF v_cont_id IS NULL THEN
        INSERT INTO public.contractors (code, name, is_active)
        VALUES (app_private.fn_next_contractor_code(), v_cont_ref, true)
        RETURNING id INTO v_cont_id;
      END IF;
    END IF;

    SELECT id INTO v_emp_id FROM public.employees WHERE employee_code = trim(v_row->>'employee_code');
    IF v_emp_id IS NULL THEN
      INSERT INTO public.employees (
        employee_code, full_name, employment_type, contractor_id, default_bu_id,
        designation, is_active, created_by
      ) VALUES (
        trim(v_row->>'employee_code'), trim(v_row->>'employee_name'),
        v_emp_type, v_cont_id,
        CASE WHEN array_length(v_bu_ids, 1) > 0 THEN v_bu_ids[1] ELSE NULL END,
        NULLIF(trim(COALESCE(v_row->>'designation', '')), ''),
        lower(COALESCE(v_row->>'status', 'active')) <> 'inactive', v_actor
      ) RETURNING id INTO v_emp_id;
      v_new_cnt := v_new_cnt + 1;
    ELSE
      UPDATE public.employees
      SET full_name = trim(v_row->>'employee_name'),
          employment_type = v_emp_type,
          contractor_id = CASE WHEN v_emp_type = 'direct' THEN NULL ELSE COALESCE(v_cont_id, contractor_id) END,
          default_bu_id = CASE WHEN array_length(v_bu_ids, 1) > 0 THEN v_bu_ids[1] ELSE default_bu_id END,
          designation = COALESCE(NULLIF(trim(COALESCE(v_row->>'designation', '')), ''), designation),
          is_active = lower(COALESCE(v_row->>'status', 'active')) <> 'inactive',
          updated_at = now()
      WHERE id = v_emp_id;
      v_upd_cnt := v_upd_cnt + 1;
    END IF;

    IF array_length(v_bu_ids, 1) > 0 THEN
      FOREACH v_bu_id IN ARRAY v_bu_ids LOOP
        INSERT INTO public.employee_business_units (employee_id, business_unit_id, effective_from, is_active)
        VALUES (v_emp_id, v_bu_id, v_today, true)
        ON CONFLICT (employee_id, business_unit_id, effective_from) DO UPDATE SET is_active = true, effective_until = NULL;
      END LOOP;
    END IF;
  END LOOP;

  -- 2. Machines
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'machines', '[]'::jsonb)) LOOP
    SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(trim(v_row->>'business_unit')) LIMIT 1;
    IF v_bu_id IS NULL THEN CONTINUE; END IF;
    IF EXISTS (SELECT 1 FROM public.machines WHERE machine_number = trim(v_row->>'machine_code')) THEN
      UPDATE public.machines
      SET machine_name = trim(v_row->>'machine_name'), business_unit_id = v_bu_id,
          is_active = lower(COALESCE(v_row->>'status', 'active')) <> 'inactive', updated_at = now()
      WHERE machine_number = trim(v_row->>'machine_code');
      v_upd_cnt := v_upd_cnt + 1;
    ELSE
      INSERT INTO public.machines (machine_number, machine_name, business_unit_id, is_active)
      VALUES (trim(v_row->>'machine_code'), trim(v_row->>'machine_name'), v_bu_id, lower(COALESCE(v_row->>'status', 'active')) <> 'inactive');
      v_new_cnt := v_new_cnt + 1;
    END IF;
  END LOOP;

  -- 3. Parts
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'parts', '[]'::jsonb)) LOOP
    SELECT id INTO v_cust_id FROM public.customers WHERE lower(name) = lower(trim(v_row->>'customer_name')) LIMIT 1;
    IF v_cust_id IS NULL THEN
      INSERT INTO public.customers (code, name)
      VALUES (upper(left(regexp_replace(trim(v_row->>'customer_name'), '[^A-Za-z0-9]+', '_', 'g'), 24)), trim(v_row->>'customer_name'))
      ON CONFLICT (code) DO UPDATE SET name = EXCLUDED.name
      RETURNING id INTO v_cust_id;
    END IF;
    IF EXISTS (SELECT 1 FROM public.parts WHERE part_number = trim(v_row->>'part_number')) THEN
      UPDATE public.parts
      SET part_name = trim(v_row->>'part_name'), customer_id = v_cust_id,
          drawing_number = COALESCE(NULLIF(trim(v_row->>'drawing_number'), ''), drawing_number),
          current_revision = COALESCE(NULLIF(trim(v_row->>'drawing_revision'), ''), current_revision),
          is_active = lower(COALESCE(v_row->>'status', 'active')) <> 'inactive', updated_at = now()
      WHERE part_number = trim(v_row->>'part_number');
      v_upd_cnt := v_upd_cnt + 1;
    ELSE
      INSERT INTO public.parts (part_number, part_name, customer_id, drawing_number, current_revision, is_active)
      VALUES (
        trim(v_row->>'part_number'), trim(v_row->>'part_name'), v_cust_id,
        NULLIF(trim(v_row->>'drawing_number'), ''),
        COALESCE(NULLIF(trim(v_row->>'drawing_revision'), ''), 'R01'),
        lower(COALESCE(v_row->>'status', 'active')) <> 'inactive'
      );
      v_new_cnt := v_new_cnt + 1;
    END IF;
  END LOOP;

  -- 4. Operations_Rates (comma-separated multi-machine mapping!)
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'operations_rates', '[]'::jsonb)) LOOP
    SELECT id INTO v_part_id FROM public.parts WHERE part_number = trim(v_row->>'part_number') LIMIT 1;
    SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(trim(v_row->>'business_unit')) LIMIT 1;
    IF v_part_id IS NULL OR v_bu_id IS NULL THEN CONTINUE; END IF;
    SELECT id INTO v_op_id FROM public.operations
    WHERE business_unit_id = v_bu_id AND lower(operation_name) = lower(trim(v_row->>'operation_name')) LIMIT 1;
    IF v_op_id IS NULL THEN
      INSERT INTO public.operations (operation_code, operation_name, business_unit_id, is_active)
      VALUES (upper(left(regexp_replace(trim(v_row->>'operation_name'), '[^A-Za-z0-9]+', '_', 'g'), 24)), trim(v_row->>'operation_name'), v_bu_id, true)
      RETURNING id INTO v_op_id;
    END IF;
    INSERT INTO public.part_operations (part_id, business_unit_id, operation_id, sequence_no, is_active)
    VALUES (v_part_id, v_bu_id, v_op_id, COALESCE(NULLIF(trim(v_row->>'sequence_no'), '')::int, 10), lower(COALESCE(v_row->>'status', 'active')) <> 'inactive')
    ON CONFLICT (part_id, business_unit_id, operation_id) DO UPDATE SET sequence_no = EXCLUDED.sequence_no, is_active = EXCLUDED.is_active
    RETURNING id INTO v_po_id;
    IF NOT EXISTS (
      SELECT 1 FROM public.piece_rate_revisions
      WHERE part_operation_id = v_po_id
        AND rate_per_piece = (v_row->>'rate_per_piece')::numeric(12,4)
        AND effective_from = COALESCE(NULLIF(trim(v_row->>'effective_from'), '')::date, v_today)
    ) THEN
      INSERT INTO public.piece_rate_revisions (part_operation_id, revision_no, rate_per_piece, effective_from, created_by)
      VALUES (
        v_po_id, COALESCE((SELECT MAX(revision_no) + 1 FROM public.piece_rate_revisions WHERE part_operation_id = v_po_id), 1),
        (v_row->>'rate_per_piece')::numeric(12,4),
        COALESCE(NULLIF(trim(v_row->>'effective_from'), '')::date, v_today), v_actor
      );
      v_new_cnt := v_new_cnt + 1;
    END IF;
    IF COALESCE(trim(v_row->>'machine_name'), '') <> '' THEN
      FOR v_mach_code IN SELECT trim(x) FROM unnest(string_to_array(v_row->>'machine_name', ',')) x WHERE trim(x) <> '' LOOP
        SELECT id INTO v_mach_id FROM public.machines WHERE lower(machine_number) = lower(v_mach_code) LIMIT 1;
        IF v_mach_id IS NOT NULL THEN
          INSERT INTO public.part_operation_machines (part_operation_id, machine_id, is_active) VALUES (v_po_id, v_mach_id, true) ON CONFLICT (part_operation_id, machine_id) DO UPDATE SET is_active = true;
          INSERT INTO public.machine_operations (machine_id, operation_id, is_active) VALUES (v_mach_id, v_op_id, true) ON CONFLICT (machine_id, operation_id) DO UPDATE SET is_active = true;
        END IF;
      END LOOP;
    END IF;
  END LOOP;

  -- 5. FPI Parameters
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'fpi_rows', '[]'::jsonb)) LOOP
    SELECT po.id INTO v_po_id FROM public.part_operations po JOIN public.parts p ON p.id = po.part_id JOIN public.operations o ON o.id = po.operation_id
    WHERE p.part_number = trim(v_row->>'part_number') AND lower(o.operation_name) = lower(trim(v_row->>'operation_name')) LIMIT 1;
    IF v_po_id IS NULL THEN CONTINUE; END IF;
    SELECT id INTO v_tpl_id FROM public.inspection_templates WHERE part_operation_id = v_po_id LIMIT 1;
    IF v_tpl_id IS NULL THEN
      INSERT INTO public.inspection_templates (part_operation_id, template_code, is_active)
      VALUES (v_po_id, 'TPL-' || upper(substr(md5(v_po_id::text), 1, 8)), true) RETURNING id INTO v_tpl_id;
    END IF;
    SELECT id INTO v_rev_id FROM public.inspection_template_revisions
    WHERE template_id = v_tpl_id AND drawing_revision = COALESCE(NULLIF(trim(v_row->>'drawing_revision'), ''), 'R01') ORDER BY revision_no DESC LIMIT 1;
    IF v_rev_id IS NULL THEN
      INSERT INTO public.inspection_template_revisions (template_id, revision_no, drawing_revision, is_active, created_by)
      VALUES (v_tpl_id, COALESCE((SELECT MAX(revision_no) + 1 FROM public.inspection_template_revisions WHERE template_id = v_tpl_id), 1), COALESCE(NULLIF(trim(v_row->>'drawing_revision'), ''), 'R01'), true, v_actor)
      RETURNING id INTO v_rev_id;
    END IF;
    INSERT INTO public.inspection_parameters (template_revision_id, param_no, param_name, observation_type, nominal_value, lower_tolerance, upper_tolerance, unit, is_mandatory, balloon_no)
    VALUES (
      v_rev_id, COALESCE(NULLIF(trim(v_row->>'sr_no'), ''), '1'), trim(v_row->>'dimension_name'),
      CASE WHEN lower(COALESCE(v_row->>'inspection_type', 'numerical')) LIKE '%num%' THEN 'numeric' ELSE 'ok_ng' END,
      NULLIF(trim(v_row->>'nominal_value'), '')::numeric,
      CASE WHEN NULLIF(trim(v_row->>'min_limit'), '') IS NOT NULL AND NULLIF(trim(v_row->>'nominal_value'), '') IS NOT NULL THEN (v_row->>'min_limit')::numeric - (v_row->>'nominal_value')::numeric ELSE NULL END,
      CASE WHEN NULLIF(trim(v_row->>'max_limit'), '') IS NOT NULL AND NULLIF(trim(v_row->>'nominal_value'), '') IS NOT NULL THEN (v_row->>'max_limit')::numeric - (v_row->>'nominal_value')::numeric ELSE NULL END,
      NULLIF(trim(v_row->>'unit'), ''), COALESCE((v_row->>'is_mandatory')::boolean, true), NULLIF(trim(v_row->>'balloon_no'), '')
    ) ON CONFLICT DO NOTHING;
    v_new_cnt := v_new_cnt + 1;
  END LOOP;

  -- 6. Rejection Reasons
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'rejection_reasons', '[]'::jsonb)) LOOP
    v_bu_id := NULL;
    IF COALESCE(trim(v_row->>'business_unit'), '') <> '' THEN
      SELECT id INTO v_bu_id FROM public.business_units WHERE lower(name) = lower(trim(v_row->>'business_unit')) LIMIT 1;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.rejection_reasons WHERE lower(reason_text) = lower(trim(v_row->>'reason_text')) AND COALESCE(business_unit_id::text, '') = COALESCE(v_bu_id::text, '')) THEN
      INSERT INTO public.rejection_reasons (reason_text, business_unit_id, is_active) VALUES (trim(v_row->>'reason_text'), v_bu_id, lower(COALESCE(v_row->>'status', 'active')) <> 'inactive');
      v_new_cnt := v_new_cnt + 1;
    END IF;
  END LOOP;

  INSERT INTO public.audit_events (actor_user_id, actor_role, action, entity_type, entity_id, revised_value)
  VALUES (v_actor, 'plant_head', 'excel.seven_sheet_imported', 'excel_import_batches', COALESCE(p_payload->>'filename', 'workbook.xlsx'), jsonb_build_object('new_count', v_new_cnt, 'updated_count', v_upd_cnt));

  RETURN jsonb_build_object('status', 'ok', 'new_count', v_new_cnt, 'updated_count', v_upd_cnt);
END;
$$;

REVOKE ALL ON FUNCTION public.fn_upsert_contractor_v2(JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_upsert_contractor_v2(JSONB) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_upsert_employee_v2(JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_upsert_employee_v2(JSONB) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_bulk_update_employees(UUID[], TEXT, UUID, UUID, TEXT, DATE, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_bulk_update_employees(UUID[], TEXT, UUID, UUID, TEXT, DATE, TEXT) TO authenticated;
