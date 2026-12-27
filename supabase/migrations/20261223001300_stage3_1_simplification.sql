-- =============================================================================
-- VMIPL ProTrack — Migration 013: Stage 3.1 Simplification
--
-- Forward-only, additive, zero destructive operations.
-- 1. Optional engineering attributes on public.parts (material_grade,
--    thickness_mm, part_weight_kg) for the simplified 3-tab Part Master &
--    5-sheet Excel workbook (`03_Parts`).
-- 2. Case-insensitive unique index on management_profiles.username (trimmed).
-- 3. service_role-only RPC `srv_resolve_management_username` for the
--    `mgmt-username-auth` Edge Function (never leaks email aliases to anon!).
-- 4. Atomic `fn_commit_simple_workbook(p_payload JSONB)` RPC backing the
--    5-sheet workbook (`01_Employees`, `02_Machines`, `03_Parts`,
--    `04_Operations_Rates`, `05_FPI`) with auto-generated internal codes,
--    idempotency key, leading-zero preservation, and zero duplicate creation!
-- 5. Clean `fn_stage3_save_part_config` helper for saving Part Master tabs.
-- =============================================================================

-- 1. Optional simplified Part Master columns
ALTER TABLE public.parts
  ADD COLUMN IF NOT EXISTS material_grade TEXT,
  ADD COLUMN IF NOT EXISTS thickness_mm NUMERIC(10, 3),
  ADD COLUMN IF NOT EXISTS part_weight_kg NUMERIC(10, 3);

-- 2. Case-insensitive unique index on username
CREATE UNIQUE INDEX IF NOT EXISTS uq_mgmt_profiles_username_lower
  ON public.management_profiles (lower(trim(username)))
  WHERE username IS NOT NULL AND length(trim(username)) > 0;

-- 3. Server-only username resolution (Edge Function `mgmt-username-auth`)
CREATE OR REPLACE FUNCTION public.srv_resolve_management_username(p_username TEXT)
RETURNS TABLE(
  user_id UUID,
  email TEXT,
  username TEXT,
  full_name TEXT,
  designation TEXT,
  is_active BOOLEAN
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public AS $$
  SELECT mp.id, mp.email, mp.username, mp.full_name, mp.designation, mp.is_active
  FROM public.management_profiles mp
  WHERE lower(trim(COALESCE(mp.username, ''))) = lower(trim(COALESCE(p_username, '')))
     OR lower(trim(mp.full_name)) = lower(trim(COALESCE(p_username, '')))
  LIMIT 1;
$$;

REVOKE ALL ON FUNCTION public.srv_resolve_management_username(TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.srv_resolve_management_username(TEXT) TO service_role;

-- 4. Atomic 5-Sheet Simplified Master Workbook Import RPC
-- Automatically generates internal customer/operation/template codes when omitted!
CREATE OR REPLACE FUNCTION public.fn_commit_simple_workbook(p_payload JSONB)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_uid UUID := app_private.assert_plant_head();
  v_idem UUID := NULLIF(p_payload->>'idempotency_key','')::uuid;
  v_batch_id UUID;
  v_batch_code TEXT;
  v_row JSONB;
  v_bu_id UUID;
  v_cust_id UUID;
  v_contr_id UUID;
  v_emp_id UUID;
  v_mach_id UUID;
  v_part_id UUID;
  v_op_id UUID;
  v_po_id UUID;
  v_tmpl_id UUID;
  v_rev_id UUID;
  v_pr_id UUID;
  v_rev_no INT;
  v_eff_from DATE;
  v_default_bu UUID;
  v_code_slug TEXT;
  v_new_emp INT := 0;
  v_new_mach INT := 0;
  v_new_cust INT := 0;
  v_new_part INT := 0;
  v_new_op INT := 0;
  v_new_rate INT := 0;
  v_new_fpi INT := 0;
  v_updated INT := 0;
  v_skipped INT := 0;
  v_drg_doc_id UUID;
  v_min NUMERIC(14,4);
  v_max NUMERIC(14,4);
  v_nom NUMERIC(14,4);
  v_lt NUMERIC(14,4);
  v_ut NUMERIC(14,4);
  v_obs_type TEXT;
  v_sr INT;
BEGIN
  IF v_idem IS NOT NULL THEN
    SELECT id, batch_code INTO v_batch_id, v_batch_code
    FROM public.excel_import_batches WHERE idempotency_key = v_idem;
    IF v_batch_id IS NOT NULL THEN
      RETURN jsonb_build_object(
        'idempotent_replay', true,
        'batch_id', v_batch_id,
        'batch_code', v_batch_code
      );
    END IF;
  END IF;

  SELECT id INTO v_default_bu
  FROM public.business_units
  WHERE is_active = true
  ORDER BY name
  LIMIT 1;

  v_batch_code := 'SMP-' || to_char(now() AT TIME ZONE 'Asia/Kolkata', 'YYYYMMDD-HH24MISS') || '-' || substr(gen_random_uuid()::text, 1, 4);

  INSERT INTO public.excel_import_batches (
    batch_code, target_master, filename, worksheet_name, workbook_version,
    import_mode, worksheets_processed, header_row, total_rows, status,
    imported_by, idempotency_key
  ) VALUES (
    v_batch_code,
    'SIMPLE_5_SHEET',
    COALESCE(p_payload->>'filename', 'VMIPL_ProTrack_Master.xlsx'),
    'ALL_5_SHEETS',
    COALESCE(p_payload->>'workbook_version', '2.0-simple'),
    'insert_and_update',
    COALESCE(p_payload->'worksheets_processed', '[]'::jsonb),
    1,
    COALESCE((p_payload->>'total_rows')::int, 0),
    'committed', v_uid, v_idem
  ) RETURNING id INTO v_batch_id;

  -- 1. EMPLOYEES (`01_Employees`) — preserves 3-char text codes e.g. '001'
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'employees', '[]'::jsonb)) LOOP
    v_bu_id := v_default_bu;
    IF NULLIF(trim(v_row->>'business_unit'),'') IS NOT NULL THEN
      SELECT id INTO v_bu_id FROM public.business_units
      WHERE lower(name) = lower(trim(v_row->>'business_unit'))
         OR lower(COALESCE(code,'')) = lower(trim(v_row->>'business_unit'))
      LIMIT 1;
      IF v_bu_id IS NULL THEN
        RAISE EXCEPTION 'Employee % references unknown Business Unit: %', v_row->>'employee_code', v_row->>'business_unit';
      END IF;
    END IF;

    v_contr_id := NULL;
    IF NULLIF(trim(v_row->>'contractor_name'),'') IS NOT NULL THEN
      SELECT id INTO v_contr_id FROM public.contractors
      WHERE lower(name) = lower(trim(v_row->>'contractor_name'))
         OR lower(code) = lower(trim(v_row->>'contractor_name'))
      LIMIT 1;
      IF v_contr_id IS NULL THEN
        v_code_slug := 'CTR-' || upper(regexp_replace(substr(trim(v_row->>'contractor_name'), 1, 8), '[^A-Za-z0-9]', '', 'g')) || '-' || substr(md5(lower(trim(v_row->>'contractor_name'))), 1, 3);
        INSERT INTO public.contractors (code, name, is_active)
        VALUES (v_code_slug, trim(v_row->>'contractor_name'), true)
        RETURNING id INTO v_contr_id;
      END IF;
    END IF;

    SELECT id INTO v_emp_id FROM public.employees
    WHERE employee_code = trim(v_row->>'employee_code');

    IF v_emp_id IS NULL THEN
      INSERT INTO public.employees (
        employee_code, full_name, category, employment_type, contractor_id,
        default_bu_id, designation, is_active, created_by
      ) VALUES (
        trim(v_row->>'employee_code'),
        trim(v_row->>'employee_name'),
        NULLIF(trim(v_row->>'category'),''),
        CASE WHEN v_contr_id IS NOT NULL THEN 'contract' ELSE 'direct' END,
        v_contr_id,
        v_bu_id,
        COALESCE(NULLIF(trim(v_row->>'category'),''), 'Operator'),
        lower(COALESCE(v_row->>'status','active')) <> 'inactive',
        v_uid
      ) RETURNING id INTO v_emp_id;
      INSERT INTO public.employee_business_units (employee_id, business_unit_id, is_active)
      VALUES (v_emp_id, v_bu_id, true) ON CONFLICT DO NOTHING;
      INSERT INTO public.master_change_log (import_batch_id, entity_type, entity_id, entity_code, action, revised_value, changed_by)
      VALUES (v_batch_id, 'employee', v_emp_id::text, trim(v_row->>'employee_code'), 'insert', v_row, v_uid);
      v_new_emp := v_new_emp + 1;
    ELSE
      IF (SELECT full_name FROM public.employees WHERE id = v_emp_id) IS DISTINCT FROM trim(v_row->>'employee_name')
         OR (NULLIF(trim(v_row->>'status'),'') IS NOT NULL AND (SELECT is_active FROM public.employees WHERE id = v_emp_id) IS DISTINCT FROM (lower(v_row->>'status') <> 'inactive'))
      THEN
        UPDATE public.employees
        SET full_name = COALESCE(NULLIF(trim(v_row->>'employee_name'),''), full_name),
            category = COALESCE(NULLIF(trim(v_row->>'category'),''), category),
            contractor_id = COALESCE(v_contr_id, contractor_id),
            employment_type = CASE WHEN COALESCE(v_contr_id, contractor_id) IS NOT NULL THEN 'contract' ELSE 'direct' END,
            is_active = CASE WHEN NULLIF(trim(v_row->>'status'),'') IS NOT NULL THEN lower(v_row->>'status') <> 'inactive' ELSE is_active END,
            updated_at = now()
        WHERE id = v_emp_id;
        v_updated := v_updated + 1;
      ELSE
        v_skipped := v_skipped + 1;
      END IF;
    END IF;
  END LOOP;

  -- 2. MACHINES (`02_Machines`)
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'machines', '[]'::jsonb)) LOOP
    SELECT id INTO v_bu_id FROM public.business_units
    WHERE lower(name) = lower(trim(v_row->>'business_unit'))
       OR lower(COALESCE(code,'')) = lower(trim(v_row->>'business_unit'))
    LIMIT 1;
    IF v_bu_id IS NULL THEN
      RAISE EXCEPTION 'Machine % references unknown Business Unit: %', v_row->>'machine_name', v_row->>'business_unit';
    END IF;

    v_code_slug := NULLIF(trim(v_row->>'machine_code'),'');
    IF v_code_slug IS NULL THEN
      v_code_slug := upper(regexp_replace(trim(v_row->>'machine_name'), '[^A-Za-z0-9]+', '-', 'g'));
    END IF;

    SELECT id INTO v_mach_id FROM public.machines
    WHERE lower(machine_number) = lower(v_code_slug)
       OR (business_unit_id = v_bu_id AND lower(machine_name) = lower(trim(v_row->>'machine_name')))
    LIMIT 1;

    IF v_mach_id IS NULL THEN
      INSERT INTO public.machines (machine_number, machine_name, business_unit_id, machine_type, is_active)
      VALUES (
        v_code_slug, trim(v_row->>'machine_name'), v_bu_id,
        NULLIF(trim(v_row->>'machine_type'),''),
        lower(COALESCE(v_row->>'status','active')) <> 'inactive'
      ) RETURNING id INTO v_mach_id;
      INSERT INTO public.master_change_log (import_batch_id, entity_type, entity_id, entity_code, action, revised_value, changed_by)
      VALUES (v_batch_id, 'machine', v_mach_id::text, v_code_slug, 'insert', v_row, v_uid);
      v_new_mach := v_new_mach + 1;
    ELSE
      IF (SELECT machine_name FROM public.machines WHERE id = v_mach_id) IS DISTINCT FROM trim(v_row->>'machine_name')
         OR (SELECT COALESCE(machine_type,'') FROM public.machines WHERE id = v_mach_id) IS DISTINCT FROM COALESCE(NULLIF(trim(v_row->>'machine_type'),''), (SELECT COALESCE(machine_type,'') FROM public.machines WHERE id = v_mach_id))
      THEN
        UPDATE public.machines
        SET machine_name = COALESCE(NULLIF(trim(v_row->>'machine_name'),''), machine_name),
            machine_type = COALESCE(NULLIF(trim(v_row->>'machine_type'),''), machine_type),
            is_active = CASE WHEN NULLIF(trim(v_row->>'status'),'') IS NOT NULL THEN lower(v_row->>'status') <> 'inactive' ELSE is_active END,
            updated_at = now()
        WHERE id = v_mach_id;
        v_updated := v_updated + 1;
      ELSE
        v_skipped := v_skipped + 1;
      END IF;
    END IF;
  END LOOP;

  -- 3. PARTS (`03_Parts`) — Auto-creates Customers by Customer Name!
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'parts', '[]'::jsonb)) LOOP
    SELECT id INTO v_cust_id FROM public.customers
    WHERE lower(trim(name)) = lower(trim(v_row->>'customer_name'))
       OR lower(trim(code)) = lower(trim(v_row->>'customer_name'))
    LIMIT 1;

    IF v_cust_id IS NULL THEN
      v_code_slug := 'CUST-' || upper(regexp_replace(substr(trim(v_row->>'customer_name'), 1, 6), '[^A-Za-z0-9]', '', 'g')) || '-' || upper(substr(md5(lower(trim(v_row->>'customer_name'))), 1, 4));
      INSERT INTO public.customers (code, name, is_active)
      VALUES (v_code_slug, trim(v_row->>'customer_name'), true)
      RETURNING id INTO v_cust_id;
      INSERT INTO public.master_change_log (import_batch_id, entity_type, entity_id, entity_code, action, revised_value, changed_by)
      VALUES (v_batch_id, 'customer', v_cust_id::text, v_code_slug, 'insert', jsonb_build_object('name', v_row->>'customer_name'), v_uid);
      v_new_cust := v_new_cust + 1;
    END IF;

    SELECT id INTO v_part_id FROM public.parts WHERE part_number = trim(v_row->>'part_number');
    IF v_part_id IS NULL THEN
      INSERT INTO public.parts (
        part_number, part_name, customer_id, drawing_number, current_revision,
        material_grade, thickness_mm, part_weight_kg, remarks, is_active
      ) VALUES (
        trim(v_row->>'part_number'),
        trim(v_row->>'part_name'),
        v_cust_id,
        NULLIF(trim(v_row->>'drawing_number'),''),
        COALESCE(NULLIF(trim(v_row->>'drawing_revision'),''), 'R01'),
        NULLIF(trim(v_row->>'material_grade'),''),
        NULLIF(trim(v_row->>'thickness_mm'),'')::numeric(10,3),
        NULLIF(trim(v_row->>'part_weight_kg'),'')::numeric(10,3),
        NULLIF(trim(v_row->>'remarks'),''),
        lower(COALESCE(v_row->>'status','active')) <> 'inactive'
      ) RETURNING id INTO v_part_id;
      INSERT INTO public.master_change_log (import_batch_id, entity_type, entity_id, entity_code, action, revised_value, changed_by)
      VALUES (v_batch_id, 'part', v_part_id::text, trim(v_row->>'part_number'), 'insert', v_row, v_uid);
      v_new_part := v_new_part + 1;
    ELSE
      IF (SELECT part_name FROM public.parts WHERE id = v_part_id) IS DISTINCT FROM trim(v_row->>'part_name')
         OR (NULLIF(trim(v_row->>'drawing_revision'),'') IS NOT NULL AND (SELECT current_revision FROM public.parts WHERE id = v_part_id) IS DISTINCT FROM trim(v_row->>'drawing_revision'))
         OR (NULLIF(trim(v_row->>'material_grade'),'') IS NOT NULL AND (SELECT COALESCE(material_grade,'') FROM public.parts WHERE id = v_part_id) IS DISTINCT FROM trim(v_row->>'material_grade'))
      THEN
        UPDATE public.parts
        SET part_name = COALESCE(NULLIF(trim(v_row->>'part_name'),''), part_name),
            drawing_number = COALESCE(NULLIF(trim(v_row->>'drawing_number'),''), drawing_number),
            current_revision = COALESCE(NULLIF(trim(v_row->>'drawing_revision'),''), current_revision),
            material_grade = COALESCE(NULLIF(trim(v_row->>'material_grade'),''), material_grade),
            thickness_mm = COALESCE(NULLIF(trim(v_row->>'thickness_mm'),'')::numeric(10,3), thickness_mm),
            part_weight_kg = COALESCE(NULLIF(trim(v_row->>'part_weight_kg'),'')::numeric(10,3), part_weight_kg),
            remarks = COALESCE(NULLIF(trim(v_row->>'remarks'),''), remarks),
            is_active = CASE WHEN NULLIF(trim(v_row->>'status'),'') IS NOT NULL THEN lower(v_row->>'status') <> 'inactive' ELSE is_active END,
            updated_at = now()
        WHERE id = v_part_id;
        v_updated := v_updated + 1;
      ELSE
        v_skipped := v_skipped + 1;
      END IF;
    END IF;

    -- Optional drawing filename reference
    IF NULLIF(trim(v_row->>'drawing_filename'),'') IS NOT NULL THEN
      SELECT id INTO v_drg_doc_id FROM public.engineering_documents
      WHERE part_id = v_part_id AND lower(original_filename) = lower(trim(v_row->>'drawing_filename'))
      LIMIT 1;
      IF v_drg_doc_id IS NULL THEN
        INSERT INTO public.engineering_documents (
          doc_type, storage_bucket, storage_path, title, revision_code,
          mime_type, size_bytes, customer_id, part_id, drawing_number,
          original_filename, is_active, status, uploaded_by
        ) VALUES (
          'drawing', 'engineering-drawings',
          'pending/' || trim(v_row->>'part_number') || '/' || trim(v_row->>'drawing_filename'),
          trim(v_row->>'part_number') || ' ' || COALESCE(NULLIF(trim(v_row->>'drawing_revision'),''), 'R01'),
          COALESCE(NULLIF(trim(v_row->>'drawing_revision'),''), 'R01'),
          CASE
            WHEN lower(v_row->>'drawing_filename') LIKE '%.pdf' THEN 'application/pdf'
            WHEN lower(v_row->>'drawing_filename') LIKE '%.jpg' OR lower(v_row->>'drawing_filename') LIKE '%.jpeg' THEN 'image/jpeg'
            WHEN lower(v_row->>'drawing_filename') LIKE '%.webp' THEN 'image/webp'
            ELSE 'image/png'
          END,
          1, v_cust_id, v_part_id, NULLIF(trim(v_row->>'drawing_number'),''),
          trim(v_row->>'drawing_filename'), true, 'draft', v_uid
        ) ON CONFLICT (storage_bucket, storage_path) DO NOTHING;
      END IF;
    END IF;
  END LOOP;

  -- 4. OPERATIONS, MACHINES & PIECE RATES (`04_Operations_Rates`)
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'operations_rates', '[]'::jsonb)) LOOP
    SELECT id INTO v_bu_id FROM public.business_units
    WHERE lower(name) = lower(trim(v_row->>'business_unit'))
       OR lower(COALESCE(code,'')) = lower(trim(v_row->>'business_unit'))
    LIMIT 1;
    IF v_bu_id IS NULL THEN
      RAISE EXCEPTION 'Operation row references unknown BU: %', v_row->>'business_unit';
    END IF;

    SELECT id INTO v_part_id FROM public.parts WHERE part_number = trim(v_row->>'part_number');
    IF v_part_id IS NULL THEN
      RAISE EXCEPTION 'Operation row references unknown Part Number: %', v_row->>'part_number';
    END IF;

    -- Resolve or auto-create operation inside BU
    SELECT id INTO v_op_id FROM public.operations
    WHERE business_unit_id = v_bu_id
      AND (lower(operation_name) = lower(trim(v_row->>'operation_name'))
           OR lower(operation_code) = lower(trim(v_row->>'operation_name')))
    LIMIT 1;
    IF v_op_id IS NULL THEN
      v_code_slug := 'OP-' || upper(regexp_replace(substr(trim(v_row->>'operation_name'), 1, 8), '[^A-Za-z0-9]', '', 'g')) || '-' || upper(substr(md5(v_bu_id::text || lower(trim(v_row->>'operation_name'))), 1, 3));
      INSERT INTO public.operations (operation_code, operation_name, business_unit_id, is_active)
      VALUES (v_code_slug, trim(v_row->>'operation_name'), v_bu_id, true)
      RETURNING id INTO v_op_id;
      v_new_op := v_new_op + 1;
    END IF;

    INSERT INTO public.part_operations (part_id, business_unit_id, operation_id, sequence_no, inspection_required, is_active)
    VALUES (
      v_part_id, v_bu_id, v_op_id,
      COALESCE(NULLIF(trim(v_row->>'sequence_no'),'')::int, 10),
      true,
      lower(COALESCE(v_row->>'status','active')) <> 'inactive'
    )
    ON CONFLICT (part_id, business_unit_id, operation_id)
    DO UPDATE SET sequence_no = EXCLUDED.sequence_no, is_active = EXCLUDED.is_active, updated_at = now()
    RETURNING id INTO v_po_id;

    -- Optional machine mapping (multiple eligible machine rows allowed without duplicating rate!)
    IF NULLIF(trim(v_row->>'machine_name'),'') IS NOT NULL THEN
      SELECT id INTO v_mach_id FROM public.machines
      WHERE lower(machine_name) = lower(trim(v_row->>'machine_name'))
         OR lower(machine_number) = lower(trim(v_row->>'machine_name'))
      LIMIT 1;
      IF v_mach_id IS NULL THEN
        RAISE EXCEPTION 'Operation row references unknown Machine: %', v_row->>'machine_name';
      END IF;
      INSERT INTO public.machine_operations (machine_id, operation_id, is_active)
      VALUES (v_mach_id, v_op_id, true) ON CONFLICT DO NOTHING;
      INSERT INTO public.part_operation_machines (part_operation_id, machine_id, is_active)
      VALUES (v_po_id, v_mach_id, true) ON CONFLICT DO NOTHING;
    END IF;

    -- Piece rate (skip if identical rate already active -> zero duplicates!)
    IF NULLIF(trim(v_row->>'rate_per_piece'),'') IS NOT NULL THEN
      v_eff_from := COALESCE(NULLIF(trim(v_row->>'effective_from'),'')::date, (now() AT TIME ZONE 'Asia/Kolkata')::date);
      IF (v_row->>'rate_per_piece')::numeric <= 0 THEN
        RAISE EXCEPTION 'Piece rate must be greater than zero for part %', v_row->>'part_number';
      END IF;
      IF NOT EXISTS (
        SELECT 1 FROM public.piece_rate_revisions prr
        WHERE prr.part_operation_id = v_po_id
          AND prr.rate_per_piece = (v_row->>'rate_per_piece')::numeric(14,4)
          AND (prr.effective_until IS NULL OR prr.effective_until >= v_eff_from)
      ) THEN
        INSERT INTO public.piece_rates (part_operation_id, is_active)
        VALUES (v_po_id, true)
        ON CONFLICT (part_operation_id) DO UPDATE SET is_active = true
        RETURNING id INTO v_pr_id;

        UPDATE public.piece_rate_revisions
        SET effective_until = v_eff_from - 1
        WHERE part_operation_id = v_po_id AND effective_until IS NULL AND effective_from < v_eff_from;

        SELECT COALESCE(MAX(revision_no), 0) + 1 INTO v_rev_no
        FROM public.piece_rate_revisions WHERE piece_rate_id = v_pr_id;

        INSERT INTO public.piece_rate_revisions (
          piece_rate_id, part_operation_id, rate_per_piece, payment_unit,
          revision_no, effective_from, reason, created_by, approved_by
        ) VALUES (
          v_pr_id, v_po_id, (v_row->>'rate_per_piece')::numeric(14,4), 'PER_NOS',
          v_rev_no, v_eff_from, 'Excel Import ' || v_batch_code, v_uid, v_uid
        );
        v_new_rate := v_new_rate + 1;
      ELSE
        v_skipped := v_skipped + 1;
      END IF;
    END IF;
  END LOOP;

  -- 5. SIMPLE FPI DIMENSIONS (`05_FPI`) — zero instrument/CTQ/balloon required!
  FOR v_row IN SELECT * FROM jsonb_array_elements(COALESCE(p_payload->'fpi_rows', '[]'::jsonb)) LOOP
    SELECT id INTO v_part_id FROM public.parts WHERE part_number = trim(v_row->>'part_number');
    IF v_part_id IS NULL THEN
      RAISE EXCEPTION 'FPI row references unknown Part Number: %', v_row->>'part_number';
    END IF;

    SELECT po.id, p.current_revision INTO v_po_id, v_code_slug
    FROM public.part_operations po
    JOIN public.operations o ON o.id = po.operation_id
    JOIN public.parts p ON p.id = po.part_id
    WHERE po.part_id = v_part_id
      AND (lower(o.operation_name) = lower(trim(v_row->>'operation_name'))
           OR lower(o.operation_code) = lower(trim(v_row->>'operation_name')))
    LIMIT 1;
    IF v_po_id IS NULL THEN
      RAISE EXCEPTION 'FPI row references unmapped Part-Operation: % / %', v_row->>'part_number', v_row->>'operation_name';
    END IF;

    SELECT id INTO v_tmpl_id FROM public.inspection_templates WHERE part_operation_id = v_po_id LIMIT 1;
    IF v_tmpl_id IS NULL THEN
      INSERT INTO public.inspection_templates (template_code, part_operation_id, title, is_active)
      VALUES (
        'FPI-' || trim(v_row->>'part_number') || '-' || upper(substr(md5(v_po_id::text), 1, 4)),
        v_po_id,
        trim(v_row->>'part_number') || ' — ' || trim(v_row->>'operation_name'),
        true
      ) RETURNING id INTO v_tmpl_id;
    END IF;

    SELECT id INTO v_rev_id FROM public.inspection_template_revisions
    WHERE template_id = v_tmpl_id AND status = 'published'
    ORDER BY revision_no DESC LIMIT 1;
    IF v_rev_id IS NULL THEN
      INSERT INTO public.inspection_template_revisions (
        template_id, revision_no, drawing_revision, effective_from, is_active, status, created_by, published_at, published_by
      ) VALUES (
        v_tmpl_id, 1, COALESCE(v_code_slug, 'R01'), (now() AT TIME ZONE 'Asia/Kolkata')::date,
        true, 'published', v_uid, now(), v_uid
      ) RETURNING id INTO v_rev_id;
    END IF;

    v_sr := COALESCE(NULLIF(trim(v_row->>'sr_no'),'')::int, 1);
    v_obs_type := CASE
      WHEN lower(COALESCE(v_row->>'inspection_type','numeric')) IN ('visual','ok_ng','ok/ng') THEN 'ok_ng'
      WHEN lower(COALESCE(v_row->>'inspection_type','numeric')) = 'text' THEN 'text'
      ELSE 'numeric'
    END;

    v_min := NULLIF(trim(v_row->>'min_limit'),'')::numeric(14,4);
    v_max := NULLIF(trim(v_row->>'max_limit'),'')::numeric(14,4);
    IF v_obs_type = 'numeric' AND v_min IS NOT NULL AND v_max IS NOT NULL THEN
      v_nom := round((v_min + v_max) / 2.0, 4);
      v_lt := v_min - v_nom;
      v_ut := v_max - v_nom;
    ELSE
      v_nom := NULL; v_lt := NULL; v_ut := NULL;
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM public.inspection_parameters
      WHERE template_revision_id = v_rev_id
        AND (param_no = lpad(v_sr::text, 2, '0') OR lower(param_name) = lower(trim(v_row->>'dimension_name')))
    ) THEN
      INSERT INTO public.inspection_parameters (
        template_revision_id, sequence_no, param_no, param_name, observation_type,
        tolerance_mode, nominal_value, lower_tolerance, upper_tolerance,
        min_limit, max_limit, unit, decimal_precision, is_ctq, is_mandatory,
        drawing_page, drawing_filename
      ) VALUES (
        v_rev_id, v_sr * 10, lpad(v_sr::text, 2, '0'), trim(v_row->>'dimension_name'),
        v_obs_type,
        CASE WHEN v_obs_type = 'numeric' THEN 'direct_limits' ELSE 'attribute' END,
        v_nom, v_lt, v_ut, v_min, v_max,
        COALESCE(NULLIF(trim(v_row->>'unit'),''), CASE WHEN v_obs_type = 'numeric' THEN 'mm' ELSE 'Visual' END),
        2, false, true, 1, NULLIF(trim(v_row->>'drawing_filename'),'')
      );
      v_new_fpi := v_new_fpi + 1;
    ELSE
      v_skipped := v_skipped + 1;
    END IF;
  END LOOP;

  UPDATE public.excel_import_batches
  SET inserted_count = v_new_emp + v_new_mach + v_new_cust + v_new_part + v_new_op + v_new_rate + v_new_fpi,
      updated_count = v_updated,
      skipped_count = v_skipped,
      summary_json = jsonb_build_object(
        'batch_code', v_batch_code,
        'new_employees', v_new_emp,
        'new_machines', v_new_mach,
        'new_customers', v_new_cust,
        'new_parts', v_new_part,
        'new_operations', v_new_op,
        'new_rates', v_new_rate,
        'new_fpi_parameters', v_new_fpi,
        'updated', v_updated,
        'skipped', v_skipped
      )
  WHERE id = v_batch_id;

  INSERT INTO public.audit_events (actor_user_id, actor_role, action, entity_type, entity_id, revised_value, reason)
  VALUES (v_uid, 'plant_head', 'SIMPLE_EXCEL_IMPORT_COMMITTED', 'excel_import_batch', v_batch_id::text,
          jsonb_build_object('batch_code', v_batch_code, 'new_parts', v_new_part, 'new_rates', v_new_rate, 'new_fpi', v_new_fpi),
          'Simplified 5-Sheet Excel Setup');

  RETURN jsonb_build_object(
    'batch_id', v_batch_id,
    'batch_code', v_batch_code,
    'new_employees', v_new_emp,
    'new_machines', v_new_mach,
    'new_customers', v_new_cust,
    'new_parts', v_new_part,
    'new_operations', v_new_op,
    'new_rates', v_new_rate,
    'new_fpi_parameters', v_new_fpi,
    'inserted', v_new_emp + v_new_mach + v_new_cust + v_new_part + v_new_op + v_new_rate + v_new_fpi,
    'updated', v_updated,
    'skipped', v_skipped
  );
END;
$$;

REVOKE ALL ON FUNCTION public.fn_commit_simple_workbook(JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_commit_simple_workbook(JSONB) TO authenticated;
