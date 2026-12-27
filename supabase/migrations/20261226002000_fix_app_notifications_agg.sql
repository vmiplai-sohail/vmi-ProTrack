-- Fix outer ORDER BY on aggregate in fn_get_app_notifications
CREATE OR REPLACE FUNCTION public.fn_get_app_notifications()
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_out JSONB;
BEGIN
  IF app_private.is_employee_session() THEN
    SELECT COALESCE(jsonb_agg(row_obj ORDER BY created_at DESC), '[]'::jsonb)
    INTO v_out
    FROM (
      SELECT n.created_at, jsonb_build_object(
        'id', n.id::text,
        'category', n.event_type,
        'title', n.title,
        'detail', n.message,
        'severity', n.severity,
        'is_read', n.is_read,
        'requires_sound', n.requires_sound,
        'entity_id', n.entity_id,
        'created_at', n.created_at,
        'route_hint', COALESCE(n.route_hint, '/employee/dashboard')
      ) AS row_obj
      FROM public.app_notifications n
      WHERE n.target_employee_id = app_private.current_employee_id()
      ORDER BY n.created_at DESC
      LIMIT 40
    ) e;
    RETURN v_out;
  END IF;

  IF NOT app_private.is_management() THEN
    RETURN '[]'::jsonb;
  END IF;

  SELECT COALESCE(jsonb_agg(row_obj ORDER BY created_at DESC), '[]'::jsonb)
  INTO v_out
  FROM (
    SELECT created_at, row_obj
    FROM (
      SELECT n.created_at, jsonb_build_object(
        'id', n.id::text,
        'category', n.event_type,
        'title', n.title,
        'detail', n.message,
        'severity', n.severity,
        'is_read', n.is_read,
        'requires_sound', n.requires_sound,
        'entity_id', n.entity_id,
        'created_at', n.created_at,
        'route_hint', COALESCE(n.route_hint, '/management/plant-head')
      ) AS row_obj
      FROM public.app_notifications n
      WHERE (
        app_private.is_plant_head()
        OR n.target_user_id = app_private.current_management_user_id()
        OR n.target_role = ANY(app_private.current_role_codes())
      )
      AND (n.business_unit_id IS NULL OR app_private.is_plant_head() OR app_private.can_access_bu(n.business_unit_id))
      UNION ALL
      SELECT COALESCE(ir.submitted_at, now()) AS created_at, jsonb_build_object(
        'id', 'fpi-' || ir.id::text,
        'category', 'fpi_pending',
        'title', 'FPI Pending Review',
        'detail', ir.report_code || ' • ' || COALESCE(p.part_number,'') || ' on ' || COALESCE(m.machine_number,''),
        'severity', 'warning',
        'is_read', false,
        'requires_sound', false,
        'entity_id', ir.id::text,
        'created_at', COALESCE(ir.submitted_at, now()),
        'route_hint', CASE
          WHEN app_private.is_in_process_inspector() THEN '/management/in-process-inspection'
          WHEN app_private.is_quality_supervisor() THEN '/management/qc/pending'
          ELSE '/management/quality-management'
        END
      )
      FROM public.inspection_reports ir
      LEFT JOIN public.production_batches pb ON pb.id = ir.batch_id
      LEFT JOIN public.parts p ON p.id = pb.part_id
      LEFT JOIN public.machines m ON m.id = pb.machine_id
      WHERE ir.status = 'pending_quality_approval'
        AND (app_private.is_plant_head() OR app_private.is_operational_head()
             OR app_private.is_quality_supervisor() OR app_private.is_in_process_inspector())
        AND (app_private.is_plant_head() OR app_private.can_access_bu(ir.business_unit_id))
      UNION ALL
      SELECT COALESCE(ps.submitted_at, pj.started_at) AS created_at, jsonb_build_object(
        'id', 'prod-' || pj.id::text,
        'category', 'approval_pending',
        'title', 'Production Awaiting Approval',
        'detail', pj.job_code || ' • ' || COALESCE(p.part_number,'') || ' (' || COALESCE(ps.total_qty,0)::text || ' Nos)',
        'severity', 'info',
        'is_read', false,
        'requires_sound', false,
        'entity_id', pj.id::text,
        'created_at', COALESCE(ps.submitted_at, pj.started_at),
        'route_hint', CASE
          WHEN app_private.is_production_supervisor() THEN '/management/prod/approvals'
          WHEN app_private.is_operational_head() THEN '/management/ops/approvals'
          ELSE '/management/production-approvals'
        END
      )
      FROM public.production_jobs pj
      JOIN public.production_submissions ps ON ps.job_id = pj.id AND ps.is_current = true
      LEFT JOIN public.parts p ON p.id = pj.part_id
      WHERE pj.status = 'submitted'
        AND (app_private.is_plant_head() OR app_private.is_operational_head() OR app_private.is_production_supervisor())
        AND (app_private.is_plant_head() OR app_private.can_access_bu(pj.business_unit_id))
    ) u
    ORDER BY created_at DESC
    LIMIT 50
  ) combined;

  RETURN v_out;
END;
$$;
