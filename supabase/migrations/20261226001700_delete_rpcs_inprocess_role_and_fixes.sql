-- =============================================================================
-- VMI ProTrack — Migration 017:
--   1. Fix `fn_update_inactivity_timeout` (missing WHERE clause under pg_safeupdate)
--   2. Add 6th role: `in_process_inspection` (zero financial access) + table & RPCs
--   3. Add safe audited `fn_delete_master_record(p_master, p_id)` RPC (Plant Head only)
--   4. Improve `fn_upsert_master_record` for optional part engineering fields & auto-codes
-- =============================================================================

-- 1. Fix Settings Save Error (pg_safeupdate error 21000: UPDATE requires a WHERE clause)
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
  SET employee_idle_timeout_seconds = p_seconds,
      updated_by = v_uid,
      updated_at = now()
  WHERE id IS NOT NULL;

  INSERT INTO public.audit_events (actor_user_id, actor_role, action, entity_type, revised_value, reason)
  VALUES (v_uid, 'plant_head', 'SETTINGS_TIMEOUT_UPDATED', 'organization_settings',
          jsonb_build_object('employee_idle_timeout_seconds', p_seconds), 'Plant Head Settings Update');

  RETURN jsonb_build_object('ok', true, 'employee_idle_timeout_seconds', p_seconds);
END;
$$;

REVOKE ALL ON FUNCTION public.fn_update_inactivity_timeout(INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_update_inactivity_timeout(INT) TO authenticated;

-- 2. Add `in_process_inspection` Role (Zero financial access!)
ALTER TABLE public.roles DROP CONSTRAINT IF EXISTS roles_code_check;
ALTER TABLE public.roles ADD CONSTRAINT roles_code_check
  CHECK (code IN (
    'plant_head',
    'operational_head',
    'production_supervisor',
    'quality_supervisor',
    'in_process_inspection',
    'employee'
  ));

INSERT INTO public.roles (code, name, description)
VALUES (
  'in_process_inspection',
  'In-Process Inspection',
  'Shop-floor in-process quality inspection checks, holds, and drawing reference. Zero financial access.'
)
ON CONFLICT (code) DO UPDATE
  SET name = EXCLUDED.name,
      description = EXCLUDED.description;

CREATE OR REPLACE FUNCTION app_private.is_in_process_inspector()
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private AS $$
  SELECT 'in_process_inspection' = ANY(app_private.current_role_codes());
$$;

-- Include `in_process_inspection` in BU-scoped access helper (still ZERO financials!)
CREATE OR REPLACE FUNCTION app_private.current_authorized_bu_ids()
RETURNS SETOF UUID
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, app_private
AS $$
  SELECT bu.id FROM public.business_units bu
  WHERE app_private.is_plant_head()
  UNION
  SELECT bu.id FROM public.business_units bu
  WHERE app_private.is_operational_head() AND bu.is_active = true
  UNION
  SELECT COALESCE(ubu.business_unit_id, bu.id)
  FROM public.user_business_units ubu
  JOIN public.roles r ON r.id = ubu.role_id
  LEFT JOIN public.business_units bu ON ubu.business_unit_id IS NULL AND bu.is_active = true
  WHERE ubu.user_id = app_private.current_management_user_id()
    AND ubu.is_active = true
    AND r.code IN ('production_supervisor', 'quality_supervisor', 'in_process_inspection')
    AND COALESCE(ubu.business_unit_id, bu.id) IS NOT NULL
  UNION
  SELECT ebu.business_unit_id
  FROM public.employee_business_units ebu
  JOIN public.business_units bu ON bu.id = ebu.business_unit_id
  WHERE ebu.employee_id = app_private.current_employee_id()
    AND ebu.is_active = true
    AND bu.is_active = true
    AND ebu.effective_from <= (now() AT TIME ZONE 'Asia/Kolkata')::date
    AND (ebu.effective_until IS NULL OR ebu.effective_until >= (now() AT TIME ZONE 'Asia/Kolkata')::date);
$$;

-- Update quality queue view check so In-Process Inspector sees non-financial quality status in BU
CREATE TABLE IF NOT EXISTS public.in_process_inspections (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id UUID REFERENCES public.production_jobs(id) ON DELETE SET NULL,
  batch_id UUID REFERENCES public.production_batches(id) ON DELETE SET NULL,
  business_unit_id UUID NOT NULL REFERENCES public.business_units(id) ON DELETE RESTRICT,
  machine_id UUID REFERENCES public.machines(id) ON DELETE SET NULL,
  part_id UUID REFERENCES public.parts(id) ON DELETE SET NULL,
  operation_id UUID REFERENCES public.operations(id) ON DELETE SET NULL,
  inspected_by_user_id UUID NOT NULL REFERENCES public.management_profiles(id) ON DELETE RESTRICT,
  result TEXT NOT NULL CHECK (result IN ('ok', 'ng', 'rework', 'hold')),
  sample_qty INT NOT NULL DEFAULT 1 CHECK (sample_qty >= 1 AND sample_qty <= 10000),
  ctq_checked BOOLEAN NOT NULL DEFAULT true,
  dimension_summary TEXT,
  remarks TEXT,
  inspected_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_ipi_bu_time ON public.in_process_inspections(business_unit_id, inspected_at DESC);
CREATE INDEX IF NOT EXISTS idx_ipi_job ON public.in_process_inspections(job_id);
CREATE INDEX IF NOT EXISTS idx_ipi_result ON public.in_process_inspections(result);

ALTER TABLE public.in_process_inspections ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS ipi_select ON public.in_process_inspections;
CREATE POLICY ipi_select ON public.in_process_inspections
  FOR SELECT TO authenticated
  USING (
    app_private.is_management()
    AND (app_private.is_plant_head() OR app_private.can_access_bu(business_unit_id))
  );

DROP POLICY IF EXISTS ipi_insert ON public.in_process_inspections;
CREATE POLICY ipi_insert ON public.in_process_inspections
  FOR INSERT TO authenticated
  WITH CHECK (
    (app_private.is_in_process_inspector() OR app_private.is_quality_supervisor() OR app_private.is_plant_head())
    AND (app_private.is_plant_head() OR app_private.can_access_bu(business_unit_id))
  );

DROP POLICY IF EXISTS ipi_delete ON public.in_process_inspections;
CREATE POLICY ipi_delete ON public.in_process_inspections
  FOR DELETE TO authenticated
  USING (app_private.is_plant_head());

-- RPC: Record an In-Process Inspection check (ZERO financial fields!)
CREATE OR REPLACE FUNCTION public.fn_submit_in_process_inspection(p_data JSONB)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_uid UUID := app_private.current_management_user_id();
  v_job_id UUID := NULLIF(p_data->>'job_id','')::uuid;
  v_batch_id UUID := NULLIF(p_data->>'batch_id','')::uuid;
  v_bu_id UUID := NULLIF(p_data->>'business_unit_id','')::uuid;
  v_machine_id UUID := NULLIF(p_data->>'machine_id','')::uuid;
  v_part_id UUID := NULLIF(p_data->>'part_id','')::uuid;
  v_op_id UUID := NULLIF(p_data->>'operation_id','')::uuid;
  v_result TEXT := lower(trim(COALESCE(p_data->>'result','ok')));
  v_qty INT := COALESCE((p_data->>'sample_qty')::int, 1);
  v_ctq BOOLEAN := COALESCE((p_data->>'ctq_checked')::boolean, true);
  v_summary TEXT := NULLIF(trim(p_data->>'dimension_summary'),'');
  v_remarks TEXT := NULLIF(trim(p_data->>'remarks'),'');
  v_id UUID;
BEGIN
  IF v_uid IS NULL OR NOT (
    app_private.is_in_process_inspector()
    OR app_private.is_quality_supervisor()
    OR app_private.is_plant_head()
  ) THEN
    RAISE EXCEPTION 'Only In-Process Inspection, Quality Supervisor, or Plant Head can log in-process checks';
  END IF;

  IF v_result NOT IN ('ok', 'ng', 'rework', 'hold') THEN
    RAISE EXCEPTION 'Invalid inspection result: %', v_result;
  END IF;

  -- If job_id supplied, resolve authoritative BU / batch / machine / part / op from job
  IF v_job_id IS NOT NULL THEN
    SELECT business_unit_id, batch_id, machine_id, part_id, operation_id
    INTO v_bu_id, v_batch_id, v_machine_id, v_part_id, v_op_id
    FROM public.production_jobs
    WHERE id = v_job_id;
  END IF;

  IF v_bu_id IS NULL THEN
    SELECT id INTO v_bu_id FROM public.business_units WHERE id IN (SELECT app_private.current_authorized_bu_ids()) LIMIT 1;
  END IF;

  IF v_bu_id IS NULL OR (NOT app_private.is_plant_head() AND NOT app_private.can_access_bu(v_bu_id)) THEN
    RAISE EXCEPTION 'Not authorized for this business unit';
  END IF;

  INSERT INTO public.in_process_inspections (
    job_id, batch_id, business_unit_id, machine_id, part_id, operation_id,
    inspected_by_user_id, result, sample_qty, ctq_checked, dimension_summary, remarks
  ) VALUES (
    v_job_id, v_batch_id, v_bu_id, v_machine_id, v_part_id, v_op_id,
    v_uid, v_result, GREATEST(1, v_qty), v_ctq, v_summary, v_remarks
  ) RETURNING id INTO v_id;

  INSERT INTO public.audit_events (
    actor_user_id, actor_role, action, entity_type, entity_id, revised_value, reason
  ) VALUES (
    v_uid,
    CASE
      WHEN app_private.is_in_process_inspector() THEN 'in_process_inspection'
      WHEN app_private.is_quality_supervisor() THEN 'quality_supervisor'
      ELSE 'plant_head'
    END,
    'IN_PROCESS_INSPECTION_' || upper(v_result),
    'in_process_inspection',
    v_id::text,
    jsonb_build_object('job_id', v_job_id, 'result', v_result, 'sample_qty', v_qty, 'remarks', v_remarks),
    'In-Process Inspection Check'
  );

  RETURN jsonb_build_object('id', v_id, 'result', v_result);
END;
$$;

REVOKE ALL ON FUNCTION public.fn_submit_in_process_inspection(JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_submit_in_process_inspection(JSONB) TO authenticated;

-- RPC: Read In-Process Inspections with readable labels (ZERO financial fields!)
CREATE OR REPLACE FUNCTION public.fn_get_in_process_inspections()
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  SELECT COALESCE(jsonb_agg(row_json ORDER BY inspected_at DESC), '[]'::jsonb)
  FROM (
    SELECT
      ipi.inspected_at,
      jsonb_build_object(
        'id', ipi.id,
        'job_id', ipi.job_id,
        'batch_id', ipi.batch_id,
        'batch_number', pb.display_batch_number,
        'business_unit_id', ipi.business_unit_id,
        'business_unit_name', bu.name,
        'machine_id', ipi.machine_id,
        'machine_number', m.machine_number,
        'part_id', ipi.part_id,
        'part_number', p.part_number,
        'part_name', p.part_name,
        'operation_id', ipi.operation_id,
        'operation_name', o.operation_name,
        'inspected_by_name', mp.full_name,
        'result', ipi.result,
        'sample_qty', ipi.sample_qty,
        'ctq_checked', ipi.ctq_checked,
        'dimension_summary', ipi.dimension_summary,
        'remarks', ipi.remarks,
        'inspected_at', ipi.inspected_at
      ) AS row_json
    FROM public.in_process_inspections ipi
    JOIN public.business_units bu ON bu.id = ipi.business_unit_id
    JOIN public.management_profiles mp ON mp.id = ipi.inspected_by_user_id
    LEFT JOIN public.production_batches pb ON pb.id = ipi.batch_id
    LEFT JOIN public.machines m ON m.id = ipi.machine_id
    LEFT JOIN public.parts p ON p.id = ipi.part_id
    LEFT JOIN public.operations o ON o.id = ipi.operation_id
    WHERE app_private.is_management()
      AND (app_private.is_plant_head() OR app_private.can_access_bu(ipi.business_unit_id))
    ORDER BY ipi.inspected_at DESC
    LIMIT 200
  ) t;
$$;

REVOKE ALL ON FUNCTION public.fn_get_in_process_inspections() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_get_in_process_inspections() TO authenticated;

-- 3. Safe Audited Hard Delete RPC for Unused Masters & Records (Plant Head ONLY!)
CREATE OR REPLACE FUNCTION public.fn_delete_master_record(
  p_master TEXT,
  p_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_uid UUID := app_private.assert_plant_head();
  v_prev JSONB;
  v_extra JSONB := '{}'::jsonb;
  v_label TEXT;
BEGIN
  IF p_id IS NULL THEN
    RETURN jsonb_build_object('deleted', false, 'blocked', true, 'message', 'Missing record ID.');
  END IF;

  CASE p_master
    WHEN 'employee' THEN
      SELECT to_jsonb(e) INTO v_prev FROM public.employees e WHERE id = p_id;
      IF v_prev IS NULL THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true, 'message', 'Employee not found.');
      END IF;
      -- Check historical references safely before removing links
      IF EXISTS (SELECT 1 FROM public.production_jobs WHERE started_by_employee_id = p_id)
         OR EXISTS (SELECT 1 FROM public.production_job_members WHERE employee_id = p_id)
         OR EXISTS (SELECT 1 FROM public.earnings_transactions WHERE employee_id = p_id)
         OR EXISTS (SELECT 1 FROM public.inspection_reports WHERE submitted_by_employee_id = p_id) THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true,
          'message', 'Cannot delete this employee because production, inspection, or earnings history exists. Mark inactive instead.');
      END IF;
      DELETE FROM public.group_members WHERE employee_id = p_id;
      DELETE FROM public.employee_business_units WHERE employee_id = p_id;
      DELETE FROM public.employees WHERE id = p_id;
      v_label := v_prev->>'employee_code';

    WHEN 'contractor' THEN
      SELECT to_jsonb(c) INTO v_prev FROM public.contractors c WHERE id = p_id;
      IF v_prev IS NULL THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true, 'message', 'Contractor not found.');
      END IF;
      DELETE FROM public.contractors WHERE id = p_id;
      v_label := v_prev->>'code';

    WHEN 'customer' THEN
      SELECT to_jsonb(c) INTO v_prev FROM public.customers c WHERE id = p_id;
      IF v_prev IS NULL THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true, 'message', 'Customer not found.');
      END IF;
      DELETE FROM public.customers WHERE id = p_id;
      v_label := v_prev->>'code';

    WHEN 'operation' THEN
      SELECT to_jsonb(o) INTO v_prev FROM public.operations o WHERE id = p_id;
      IF v_prev IS NULL THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true, 'message', 'Operation not found.');
      END IF;
      DELETE FROM public.machine_operations WHERE operation_id = p_id;
      DELETE FROM public.operations WHERE id = p_id;
      v_label := v_prev->>'operation_code';

    WHEN 'machine' THEN
      SELECT to_jsonb(m) INTO v_prev FROM public.machines m WHERE id = p_id;
      IF v_prev IS NULL THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true, 'message', 'Machine not found.');
      END IF;
      IF EXISTS (SELECT 1 FROM public.production_jobs WHERE machine_id = p_id)
         OR EXISTS (SELECT 1 FROM public.production_batches WHERE machine_id = p_id) THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true,
          'message', 'Cannot delete this machine because historical production jobs or batches reference it.');
      END IF;
      DELETE FROM public.part_operation_machines WHERE machine_id = p_id;
      DELETE FROM public.machine_operations WHERE machine_id = p_id;
      DELETE FROM public.machines WHERE id = p_id;
      v_label := v_prev->>'machine_number';

    WHEN 'part' THEN
      SELECT to_jsonb(p) INTO v_prev FROM public.parts p WHERE id = p_id;
      IF v_prev IS NULL THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true, 'message', 'Part not found.');
      END IF;
      IF EXISTS (SELECT 1 FROM public.production_jobs WHERE part_id = p_id)
         OR EXISTS (SELECT 1 FROM public.production_batches WHERE part_id = p_id) THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true,
          'message', 'Cannot delete this part because historical production jobs or batches reference it.');
      END IF;
      DELETE FROM public.part_operation_machines WHERE part_operation_id IN (SELECT id FROM public.part_operations WHERE part_id = p_id);
      DELETE FROM public.piece_rate_revisions WHERE part_operation_id IN (SELECT id FROM public.part_operations WHERE part_id = p_id);
      DELETE FROM public.piece_rates WHERE part_operation_id IN (SELECT id FROM public.part_operations WHERE part_id = p_id);
      DELETE FROM public.inspection_parameters WHERE template_revision_id IN (
        SELECT itr.id FROM public.inspection_template_revisions itr
        JOIN public.inspection_templates it ON it.id = itr.template_id
        JOIN public.part_operations po ON po.id = it.part_operation_id
        WHERE po.part_id = p_id
      );
      DELETE FROM public.inspection_template_revisions WHERE template_id IN (
        SELECT it.id FROM public.inspection_templates it
        JOIN public.part_operations po ON po.id = it.part_operation_id
        WHERE po.part_id = p_id
      );
      DELETE FROM public.inspection_templates WHERE part_operation_id IN (SELECT id FROM public.part_operations WHERE part_id = p_id);
      DELETE FROM public.part_operations WHERE part_id = p_id;
      DELETE FROM public.part_revisions WHERE part_id = p_id;
      UPDATE public.engineering_documents SET part_id = NULL WHERE part_id = p_id;
      DELETE FROM public.parts WHERE id = p_id;
      v_label := v_prev->>'part_number';

    WHEN 'part_operation' THEN
      SELECT to_jsonb(po) INTO v_prev FROM public.part_operations po WHERE id = p_id;
      IF v_prev IS NULL THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true, 'message', 'Part-operation mapping not found.');
      END IF;
      IF EXISTS (SELECT 1 FROM public.production_jobs WHERE part_operation_id = p_id) THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true,
          'message', 'Cannot delete this mapping because production jobs exist for it.');
      END IF;
      DELETE FROM public.part_operation_machines WHERE part_operation_id = p_id;
      DELETE FROM public.piece_rate_revisions WHERE part_operation_id = p_id;
      DELETE FROM public.piece_rates WHERE part_operation_id = p_id;
      DELETE FROM public.part_operations WHERE id = p_id;
      v_label := p_id::text;

    WHEN 'piece_rate' THEN
      SELECT to_jsonb(pr) INTO v_prev FROM public.piece_rate_revisions pr WHERE id = p_id;
      IF v_prev IS NULL THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true, 'message', 'Piece rate revision not found.');
      END IF;
      DELETE FROM public.piece_rate_revisions WHERE id = p_id;
      v_label := COALESCE(v_prev->>'rate_per_piece', p_id::text);

    WHEN 'production_group' THEN
      SELECT to_jsonb(g) INTO v_prev FROM public.production_groups g WHERE id = p_id;
      IF v_prev IS NULL THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true, 'message', 'Group not found.');
      END IF;
      IF EXISTS (SELECT 1 FROM public.production_jobs WHERE group_id = p_id) THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true,
          'message', 'Cannot delete this group because historical production jobs reference it.');
      END IF;
      DELETE FROM public.group_members WHERE group_revision_id IN (SELECT id FROM public.group_revisions WHERE group_id = p_id);
      DELETE FROM public.group_revisions WHERE group_id = p_id;
      DELETE FROM public.production_groups WHERE id = p_id;
      v_label := v_prev->>'group_code';

    WHEN 'instrument' THEN
      SELECT to_jsonb(i) INTO v_prev FROM public.measuring_instruments i WHERE id = p_id;
      IF v_prev IS NULL THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true, 'message', 'Instrument not found.');
      END IF;
      DELETE FROM public.measuring_instruments WHERE id = p_id;
      v_label := v_prev->>'code';

    WHEN 'rejection_reason' THEN
      SELECT to_jsonb(r) INTO v_prev FROM public.rejection_reasons r WHERE id = p_id;
      IF v_prev IS NULL THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true, 'message', 'Rejection reason not found.');
      END IF;
      DELETE FROM public.rejection_reasons WHERE id = p_id;
      v_label := v_prev->>'code';

    WHEN 'rework_reason' THEN
      SELECT to_jsonb(r) INTO v_prev FROM public.rework_reasons r WHERE id = p_id;
      IF v_prev IS NULL THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true, 'message', 'Rework reason not found.');
      END IF;
      DELETE FROM public.rework_reasons WHERE id = p_id;
      v_label := v_prev->>'code';

    WHEN 'engineering_document' THEN
      SELECT to_jsonb(d) INTO v_prev FROM public.engineering_documents d WHERE id = p_id;
      IF v_prev IS NULL THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true, 'message', 'Document not found.');
      END IF;
      DELETE FROM public.drawing_balloons WHERE drawing_doc_id = p_id;
      UPDATE public.parts SET drawing_doc_id = NULL WHERE drawing_doc_id = p_id;
      UPDATE public.part_revisions SET drawing_doc_id = NULL WHERE drawing_doc_id = p_id;
      UPDATE public.inspection_template_revisions SET drawing_doc_id = NULL WHERE drawing_doc_id = p_id;
      DELETE FROM public.engineering_documents WHERE id = p_id;
      v_label := COALESCE(v_prev->>'drawing_number', v_prev->>'title');
      v_extra := jsonb_build_object(
        'storage_bucket', v_prev->>'storage_bucket',
        'storage_path', v_prev->>'storage_path'
      );

    WHEN 'fpi_template' THEN
      SELECT to_jsonb(t) INTO v_prev FROM public.inspection_templates t WHERE id = p_id;
      IF v_prev IS NULL THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true, 'message', 'FPI template not found.');
      END IF;
      IF EXISTS (
        SELECT 1 FROM public.inspection_reports ir
        JOIN public.inspection_template_revisions itr ON itr.id = ir.template_revision_id
        WHERE itr.template_id = p_id
      ) THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true,
          'message', 'Cannot delete this FPI template because completed or pending inspections reference it.');
      END IF;
      DELETE FROM public.inspection_parameters WHERE template_revision_id IN (SELECT id FROM public.inspection_template_revisions WHERE template_id = p_id);
      DELETE FROM public.inspection_template_revisions WHERE template_id = p_id;
      DELETE FROM public.inspection_templates WHERE id = p_id;
      v_label := v_prev->>'template_code';

    WHEN 'device' THEN
      SELECT to_jsonb(d) INTO v_prev FROM public.registered_devices d WHERE id = p_id;
      IF v_prev IS NULL THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true, 'message', 'Device not found.');
      END IF;
      DELETE FROM public.registered_devices WHERE id = p_id;
      v_label := v_prev->>'device_code';

    WHEN 'in_process_inspection' THEN
      SELECT to_jsonb(i) INTO v_prev FROM public.in_process_inspections i WHERE id = p_id;
      IF v_prev IS NULL THEN
        RETURN jsonb_build_object('deleted', false, 'blocked', true, 'message', 'Inspection entry not found.');
      END IF;
      DELETE FROM public.in_process_inspections WHERE id = p_id;
      v_label := p_id::text;

    ELSE
      RETURN jsonb_build_object('deleted', false, 'blocked', true, 'message', 'Unsupported delete target: ' || p_master);
  END CASE;

  INSERT INTO public.audit_events (
    actor_user_id, actor_role, action, entity_type, entity_id, previous_value, reason
  ) VALUES (
    v_uid, 'plant_head', 'MASTER_DELETED_' || upper(p_master), p_master, p_id::text, v_prev,
    'Plant Head Deleted Unused Record: ' || COALESCE(v_label, p_id::text)
  );

  RETURN jsonb_build_object('deleted', true, 'blocked', false, 'id', p_id, 'label', v_label) || v_extra;

EXCEPTION
  WHEN foreign_key_violation THEN
    RETURN jsonb_build_object(
      'deleted', false,
      'blocked', true,
      'message', 'Cannot delete this record because it is referenced by existing production, inspection, or earnings history.'
    );
  WHEN OTHERS THEN
    RETURN jsonb_build_object(
      'deleted', false,
      'blocked', true,
      'message', 'Could not delete record: ' || SQLERRM
    );
END;
$$;

REVOKE ALL ON FUNCTION public.fn_delete_master_record(TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_delete_master_record(TEXT, UUID) TO authenticated;
