-- =============================================================================
-- VMI ProTrack — Migration 018: Final Factory Implementation Schema
--
-- Forward-only, additive, zero destructive operations on history/earnings.
-- Includes:
--   1. Deduplicate `user_business_units` where `business_unit_id IS NULL` + unique index
--   2. Optional `employees.profile_photo_url`
--   3. Notification escalation settings on `organization_settings`
--   4. Persistent `public.app_notifications` table (RLS + sound flag + dedupe)
--   5. Supervisor quantity verification columns (`employee_entered_qty`, etc.)
--   6. Final FPI-first gate, In-Process Inspector primary approval, Hold escalation
--   7. `fn_verify_and_decide_production` (verified_qty * rate, zero rework pay!)
--   8. Durable `google_sheets_config` + `google_sheets_sync_outbox` (20-tab one-way sync)
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. P1 Fix: Deduplicate duplicate role assignments where business_unit_id IS NULL
-- -----------------------------------------------------------------------------
DELETE FROM public.user_business_units a
USING public.user_business_units b
WHERE a.business_unit_id IS NULL
  AND b.business_unit_id IS NULL
  AND a.user_id = b.user_id
  AND a.role_id = b.role_id
  AND a.created_at > b.created_at;

CREATE UNIQUE INDEX IF NOT EXISTS uq_ubu_user_role_null_bu
  ON public.user_business_units (user_id, role_id)
  WHERE business_unit_id IS NULL;

-- -----------------------------------------------------------------------------
-- 2. Optional Employee Profile Photograph URL (never compulsory!)
-- -----------------------------------------------------------------------------
ALTER TABLE public.employees
  ADD COLUMN IF NOT EXISTS profile_photo_url TEXT;

-- -----------------------------------------------------------------------------
-- 3. Notification & Escalation Settings on organization_settings
-- -----------------------------------------------------------------------------
ALTER TABLE public.organization_settings
  ADD COLUMN IF NOT EXISTS fpi_reminder_1_minutes INT NOT NULL DEFAULT 5
    CHECK (fpi_reminder_1_minutes BETWEEN 1 AND 60),
  ADD COLUMN IF NOT EXISTS fpi_reminder_2_minutes INT NOT NULL DEFAULT 10
    CHECK (fpi_reminder_2_minutes BETWEEN 2 AND 120),
  ADD COLUMN IF NOT EXISTS fpi_escalation_minutes INT NOT NULL DEFAULT 15
    CHECK (fpi_escalation_minutes BETWEEN 3 AND 240),
  ADD COLUMN IF NOT EXISTS notification_sound_enabled BOOLEAN NOT NULL DEFAULT true;

CREATE OR REPLACE FUNCTION public.fn_get_org_settings_public()
RETURNS JSONB
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public AS $$
  SELECT jsonb_build_object(
    'company_name', company_name,
    'app_name', 'VMI ProTrack',
    'timezone', timezone,
    'currency_code', currency_code,
    'employee_idle_timeout_seconds', employee_idle_timeout_seconds,
    'pin_max_failed_attempts', pin_max_failed_attempts,
    'pin_lockout_minutes', pin_lockout_minutes,
    'fpi_reminder_1_minutes', fpi_reminder_1_minutes,
    'fpi_reminder_2_minutes', fpi_reminder_2_minutes,
    'fpi_escalation_minutes', fpi_escalation_minutes,
    'notification_sound_enabled', notification_sound_enabled
  )
  FROM public.organization_settings
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.fn_update_notification_settings(
  p_reminder_1_min INT,
  p_reminder_2_min INT,
  p_escalation_min INT,
  p_sound_enabled BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_uid UUID := app_private.assert_plant_head();
BEGIN
  IF p_reminder_1_min < 1 OR p_reminder_2_min <= p_reminder_1_min OR p_escalation_min <= p_reminder_2_min THEN
    RAISE EXCEPTION 'Escalation thresholds must satisfy 1 <= reminder 1 < reminder 2 < escalation';
  END IF;
  UPDATE public.organization_settings
  SET fpi_reminder_1_minutes = p_reminder_1_min,
      fpi_reminder_2_minutes = p_reminder_2_min,
      fpi_escalation_minutes = p_escalation_min,
      notification_sound_enabled = COALESCE(p_sound_enabled, true),
      updated_by = v_uid,
      updated_at = now()
  WHERE id IS NOT NULL;

  INSERT INTO public.audit_events (actor_user_id, actor_role, action, entity_type, revised_value, reason)
  VALUES (v_uid, 'plant_head', 'SETTINGS_NOTIFICATIONS_UPDATED', 'organization_settings',
          jsonb_build_object(
            'fpi_reminder_1_minutes', p_reminder_1_min,
            'fpi_reminder_2_minutes', p_reminder_2_min,
            'fpi_escalation_minutes', p_escalation_min,
            'notification_sound_enabled', COALESCE(p_sound_enabled, true)
          ), 'Plant Head Notification Settings Update');

  RETURN jsonb_build_object('ok', true);
END;
$$;

REVOKE ALL ON FUNCTION public.fn_update_notification_settings(INT, INT, INT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_update_notification_settings(INT, INT, INT, BOOLEAN) TO authenticated;

-- -----------------------------------------------------------------------------
-- 4. Persistent Real-Time In-App Notifications
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.app_notifications (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  event_key TEXT NOT NULL UNIQUE,
  event_type TEXT NOT NULL,
  target_role TEXT,
  target_user_id UUID REFERENCES public.management_profiles(id) ON DELETE CASCADE,
  target_employee_id UUID REFERENCES public.employees(id) ON DELETE CASCADE,
  business_unit_id UUID REFERENCES public.business_units(id) ON DELETE RESTRICT,
  title TEXT NOT NULL,
  message TEXT NOT NULL,
  severity TEXT NOT NULL DEFAULT 'info' CHECK (severity IN ('info', 'warning', 'critical', 'success')),
  entity_type TEXT,
  entity_id TEXT,
  route_hint TEXT,
  requires_sound BOOLEAN NOT NULL DEFAULT false,
  is_read BOOLEAN NOT NULL DEFAULT false,
  read_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_notif_target_role ON public.app_notifications(target_role, is_read, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_notif_target_emp ON public.app_notifications(target_employee_id, is_read, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_notif_bu ON public.app_notifications(business_unit_id, created_at DESC);

ALTER TABLE public.app_notifications ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS notifications_select ON public.app_notifications;
CREATE POLICY notifications_select ON public.app_notifications
  FOR SELECT TO authenticated
  USING (
    (app_private.is_employee_session() AND target_employee_id = app_private.current_employee_id())
    OR (
      app_private.is_management()
      AND (
        app_private.is_plant_head()
        OR target_user_id = app_private.current_management_user_id()
        OR (
          target_role = ANY(app_private.current_role_codes())
          AND (business_unit_id IS NULL OR app_private.can_access_bu(business_unit_id))
        )
      )
    )
  );

DROP POLICY IF EXISTS notifications_update ON public.app_notifications;
CREATE POLICY notifications_update ON public.app_notifications
  FOR UPDATE TO authenticated
  USING (
    (app_private.is_employee_session() AND target_employee_id = app_private.current_employee_id())
    OR (app_private.is_management() AND (app_private.is_plant_head() OR target_user_id = app_private.current_management_user_id() OR target_role = ANY(app_private.current_role_codes())))
  )
  WITH CHECK (true);

CREATE OR REPLACE FUNCTION app_private.fn_push_notification(
  p_event_key TEXT,
  p_event_type TEXT,
  p_target_role TEXT,
  p_target_employee_id UUID,
  p_bu_id UUID,
  p_title TEXT,
  p_message TEXT,
  p_severity TEXT DEFAULT 'info',
  p_entity_type TEXT DEFAULT NULL,
  p_entity_id TEXT DEFAULT NULL,
  p_route_hint TEXT DEFAULT NULL,
  p_requires_sound BOOLEAN DEFAULT false
)
RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public AS $$
BEGIN
  INSERT INTO public.app_notifications (
    event_key, event_type, target_role, target_employee_id, business_unit_id,
    title, message, severity, entity_type, entity_id, route_hint, requires_sound
  ) VALUES (
    p_event_key, p_event_type, p_target_role, p_target_employee_id, p_bu_id,
    p_title, p_message, p_severity, p_entity_type, p_entity_id, p_route_hint, p_requires_sound
  )
  ON CONFLICT (event_key) DO NOTHING;
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_mark_notification_read(p_notification_id UUID)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
BEGIN
  UPDATE public.app_notifications
  SET is_read = true, read_at = now()
  WHERE id = p_notification_id
    AND (
      (app_private.is_employee_session() AND target_employee_id = app_private.current_employee_id())
      OR (app_private.is_management() AND (
            app_private.is_plant_head()
            OR target_user_id = app_private.current_management_user_id()
            OR target_role = ANY(app_private.current_role_codes())
         ))
    );
  RETURN jsonb_build_object('ok', true);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_mark_all_notifications_read()
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
BEGIN
  UPDATE public.app_notifications
  SET is_read = true, read_at = now()
  WHERE is_read = false
    AND (
      (app_private.is_employee_session() AND target_employee_id = app_private.current_employee_id())
      OR (app_private.is_management() AND (
            app_private.is_plant_head()
            OR target_user_id = app_private.current_management_user_id()
            OR target_role = ANY(app_private.current_role_codes())
         ))
    );
  RETURN jsonb_build_object('ok', true);
END;
$$;

REVOKE ALL ON FUNCTION public.fn_mark_notification_read(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_mark_notification_read(UUID) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_mark_all_notifications_read() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_mark_all_notifications_read() TO authenticated;

-- Check overdue FPI inspections and emit escalation reminders (idempotent by event_key!)
CREATE OR REPLACE FUNCTION public.fn_check_fpi_escalations()
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_r1 INT; v_r2 INT; v_esc INT;
  v_ir RECORD;
  v_created INT := 0;
BEGIN
  SELECT fpi_reminder_1_minutes, fpi_reminder_2_minutes, fpi_escalation_minutes
  INTO v_r1, v_r2, v_esc
  FROM public.organization_settings LIMIT 1;

  FOR v_ir IN
    SELECT ir.id, ir.report_code, ir.business_unit_id, m.machine_number, p.part_number,
           EXTRACT(EPOCH FROM (now() - COALESCE(ir.submitted_at, ir.created_at)))::INT / 60 AS mins_elapsed
    FROM public.inspection_reports ir
    LEFT JOIN public.production_batches pb ON pb.id = ir.batch_id
    LEFT JOIN public.machines m ON m.id = pb.machine_id
    LEFT JOIN public.parts p ON p.id = pb.part_id
    WHERE ir.status = 'pending_quality_approval'
      AND (app_private.is_plant_head() OR app_private.can_access_bu(ir.business_unit_id))
  LOOP
    IF v_ir.mins_elapsed >= v_esc THEN
      PERFORM app_private.fn_push_notification(
        'fpi-esc-' || v_ir.id::text, 'fpi_overdue', 'quality_supervisor', NULL, v_ir.business_unit_id,
        'FPI Overdue (' || v_ir.mins_elapsed || 'm)',
        v_ir.report_code || ' • ' || COALESCE(v_ir.machine_number,'') || ' • ' || COALESCE(v_ir.part_number,'') || ' escalated after ' || v_esc || ' min.',
        'critical', 'inspection_report', v_ir.id::text, '/management/qc/pending', true
      );
      v_created := v_created + 1;
    ELSIF v_ir.mins_elapsed >= v_r2 THEN
      PERFORM app_private.fn_push_notification(
        'fpi-rem2-' || v_ir.id::text, 'fpi_reminder_2', 'in_process_inspection', NULL, v_ir.business_unit_id,
        'FPI Reminder #2 (' || v_ir.mins_elapsed || 'm)',
        v_ir.report_code || ' • ' || COALESCE(v_ir.machine_number,'') || ' awaiting inspection.',
        'warning', 'inspection_report', v_ir.id::text, '/management/in-process-inspection', true
      );
    ELSIF v_ir.mins_elapsed >= v_r1 THEN
      PERFORM app_private.fn_push_notification(
        'fpi-rem1-' || v_ir.id::text, 'fpi_reminder_1', 'in_process_inspection', NULL, v_ir.business_unit_id,
        'FPI Reminder #1 (' || v_ir.mins_elapsed || 'm)',
        v_ir.report_code || ' • ' || COALESCE(v_ir.machine_number,'') || ' awaiting inspection.',
        'warning', 'inspection_report', v_ir.id::text, '/management/in-process-inspection', true
      );
    END IF;
  END LOOP;
  RETURN jsonb_build_object('escalations_checked', v_created);
END;
$$;

REVOKE ALL ON FUNCTION public.fn_check_fpi_escalations() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_check_fpi_escalations() TO authenticated;

-- New RPC: persistent unread/recent notifications + live actionable items (deduplicated)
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
    -- Persistent notifications targeted to caller's role or user id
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
    -- Live pending FPI queue items (only when role inspects/monitors quality)
    SELECT COALESCE(ir.submitted_at, ir.created_at) AS created_at, jsonb_build_object(
      'id', 'fpi-' || ir.id::text,
      'category', 'fpi_pending',
      'title', 'FPI Pending Review',
      'detail', ir.report_code || ' • ' || COALESCE(p.part_number,'') || ' on ' || COALESCE(m.machine_number,''),
      'severity', 'warning',
      'is_read', false,
      'requires_sound', false,
      'entity_id', ir.id::text,
      'created_at', COALESCE(ir.submitted_at, ir.created_at),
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
    -- Live pending production approvals (excluded from QC/In-Process)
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
  ) combined
  ORDER BY created_at DESC
  LIMIT 50;

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.fn_get_app_notifications() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_get_app_notifications() TO authenticated;

-- -----------------------------------------------------------------------------
-- 5. Supervisor Quantity Verification Columns (preserve original employee qty!)
-- -----------------------------------------------------------------------------
ALTER TABLE public.production_submissions
  ADD COLUMN IF NOT EXISTS employee_entered_qty INT,
  ADD COLUMN IF NOT EXISTS supervisor_verified_qty INT,
  ADD COLUMN IF NOT EXISTS verification_remarks TEXT,
  ADD COLUMN IF NOT EXISTS rejection_reason TEXT,
  ADD COLUMN IF NOT EXISTS verified_by_user_id UUID REFERENCES public.management_profiles(id),
  ADD COLUMN IF NOT EXISTS verified_at TIMESTAMPTZ;

UPDATE public.production_submissions
SET employee_entered_qty = total_qty
WHERE employee_entered_qty IS NULL;

-- -----------------------------------------------------------------------------
-- 6. Google Sheets One-Way Reporting Outbox & Configuration (20 tabs)
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.google_sheets_config (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  spreadsheet_id TEXT,
  spreadsheet_name TEXT NOT NULL DEFAULT 'VMI ProTrack – Central Production Database',
  spreadsheet_url TEXT,
  service_account_email TEXT, -- Non-secret identifier for owner to share sheet with
  connection_status TEXT NOT NULL DEFAULT 'not_configured'
    CHECK (connection_status IN ('not_configured', 'pending_auth', 'connected', 'error')),
  is_enabled BOOLEAN NOT NULL DEFAULT false,
  last_sync_at TIMESTAMPTZ,
  last_error TEXT,
  updated_by UUID REFERENCES public.management_profiles(id),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Seed single default config row safely
INSERT INTO public.google_sheets_config (spreadsheet_name, connection_status, is_enabled)
SELECT 'VMI ProTrack – Central Production Database', 'not_configured', false
WHERE NOT EXISTS (SELECT 1 FROM public.google_sheets_config);

CREATE TABLE IF NOT EXISTS public.google_sheets_sync_outbox (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  idempotency_key TEXT NOT NULL UNIQUE,
  tab_name TEXT NOT NULL,
  record_id TEXT NOT NULL,
  operation TEXT NOT NULL DEFAULT 'upsert' CHECK (operation IN ('upsert', 'append')),
  payload JSONB NOT NULL DEFAULT '{}'::jsonb,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'synced', 'failed')),
  retry_count INT NOT NULL DEFAULT 0,
  next_retry_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_error TEXT,
  synced_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_gs_outbox_status ON public.google_sheets_sync_outbox(status, next_retry_at);
CREATE INDEX IF NOT EXISTS idx_gs_outbox_tab ON public.google_sheets_sync_outbox(tab_name, record_id);

ALTER TABLE public.google_sheets_config ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.google_sheets_sync_outbox ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS gs_cfg_ph ON public.google_sheets_config;
CREATE POLICY gs_cfg_ph ON public.google_sheets_config
  FOR ALL TO authenticated
  USING (app_private.is_plant_head())
  WITH CHECK (app_private.is_plant_head());

DROP POLICY IF EXISTS gs_outbox_ph ON public.google_sheets_sync_outbox;
CREATE POLICY gs_outbox_ph ON public.google_sheets_sync_outbox
  FOR SELECT TO authenticated
  USING (app_private.is_plant_head());

CREATE OR REPLACE FUNCTION app_private.fn_enqueue_sheets_event(
  p_tab TEXT,
  p_record_id TEXT,
  p_payload JSONB,
  p_event_tag TEXT DEFAULT 'v1'
)
RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public AS $$
BEGIN
  INSERT INTO public.google_sheets_sync_outbox (
    idempotency_key, tab_name, record_id, operation, payload, status
  ) VALUES (
    p_tab || ':' || p_record_id || ':' || p_event_tag,
    p_tab,
    p_record_id,
    'upsert',
    COALESCE(p_payload, '{}'::jsonb),
    'pending'
  )
  ON CONFLICT (idempotency_key) DO UPDATE
    SET payload = EXCLUDED.payload,
        status = 'pending',
        next_retry_at = now(),
        updated_at = now();
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_get_google_sheets_status()
RETURNS JSONB
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_cfg public.google_sheets_config%ROWTYPE;
  v_pending INT; v_synced INT; v_failed INT;
  v_recent_errors JSONB;
BEGIN
  PERFORM app_private.assert_plant_head();
  SELECT * INTO v_cfg FROM public.google_sheets_config LIMIT 1;
  SELECT
    COUNT(*) FILTER (WHERE status = 'pending'),
    COUNT(*) FILTER (WHERE status = 'synced'),
    COUNT(*) FILTER (WHERE status = 'failed')
  INTO v_pending, v_synced, v_failed
  FROM public.google_sheets_sync_outbox;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'tab_name', tab_name, 'record_id', record_id, 'retry_count', retry_count,
    'last_error', last_error, 'updated_at', updated_at
  ) ORDER BY updated_at DESC), '[]'::jsonb)
  INTO v_recent_errors
  FROM (
    SELECT * FROM public.google_sheets_sync_outbox
    WHERE status = 'failed' ORDER BY updated_at DESC LIMIT 10
  ) t;

  RETURN jsonb_build_object(
    'spreadsheet_id', v_cfg.spreadsheet_id,
    'spreadsheet_name', v_cfg.spreadsheet_name,
    'spreadsheet_url', v_cfg.spreadsheet_url,
    'service_account_email', v_cfg.service_account_email,
    'connection_status', v_cfg.connection_status,
    'is_enabled', v_cfg.is_enabled,
    'last_sync_at', v_cfg.last_sync_at,
    'last_error', v_cfg.last_error,
    'pending_count', v_pending,
    'synced_count', v_synced,
    'failed_count', v_failed,
    'recent_errors', v_recent_errors
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_update_google_sheets_config(p_data JSONB)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_uid UUID := app_private.assert_plant_head();
  v_sid TEXT := NULLIF(trim(p_data->>'spreadsheet_id'),'');
  v_url TEXT := NULLIF(trim(p_data->>'spreadsheet_url'),'');
BEGIN
  IF v_sid IS NULL AND v_url IS NOT NULL THEN
    -- Extract ID from standard https://docs.google.com/spreadsheets/d/<ID>/... URL
    v_sid := (regexp_match(v_url, '/spreadsheets/d/([a-zA-Z0-9_-]+)'))[1];
  END IF;
  IF v_url IS NULL AND v_sid IS NOT NULL THEN
    v_url := 'https://docs.google.com/spreadsheets/d/' || v_sid;
  END IF;

  UPDATE public.google_sheets_config
  SET spreadsheet_id = v_sid,
      spreadsheet_name = COALESCE(NULLIF(trim(p_data->>'spreadsheet_name'),''), spreadsheet_name),
      spreadsheet_url = v_url,
      service_account_email = CASE WHEN p_data ? 'service_account_email' THEN NULLIF(trim(p_data->>'service_account_email'),'') ELSE service_account_email END,
      is_enabled = COALESCE((p_data->>'is_enabled')::boolean, is_enabled),
      connection_status = CASE WHEN v_sid IS NULL THEN 'not_configured' ELSE 'pending_auth' END,
      updated_by = v_uid,
      updated_at = now()
  WHERE id IS NOT NULL;

  INSERT INTO public.audit_events (actor_user_id, actor_role, action, entity_type, revised_value, reason)
  VALUES (v_uid, 'plant_head', 'GOOGLE_SHEETS_CONFIG_UPDATED', 'google_sheets_config',
          jsonb_build_object('spreadsheet_id', v_sid, 'is_enabled', p_data->>'is_enabled'), 'Plant Head Config Update');

  RETURN public.fn_get_google_sheets_status();
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_retry_failed_sheets_sync()
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_uid UUID := app_private.assert_plant_head();
  v_count INT;
BEGIN
  UPDATE public.google_sheets_sync_outbox
  SET status = 'pending', next_retry_at = now(), updated_at = now()
  WHERE status = 'failed';
  GET DIAGNOSTICS v_count = ROW_COUNT;

  INSERT INTO public.audit_events (actor_user_id, actor_role, action, entity_type, revised_value, reason)
  VALUES (v_uid, 'plant_head', 'GOOGLE_SHEETS_RETRY_TRIGGERED', 'google_sheets_sync_outbox',
          jsonb_build_object('retried', v_count), 'Plant Head Manual Retry');
  RETURN jsonb_build_object('retried', v_count);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_enqueue_sheets_full_sync()
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_uid UUID := app_private.assert_plant_head();
  v_enqueued INT := 0;
BEGIN
  -- Enqueue Employees (ZERO PINs, hashes, or secrets!)
  INSERT INTO public.google_sheets_sync_outbox (idempotency_key, tab_name, record_id, operation, payload, status)
  SELECT 'Employee Master:' || e.id::text || ':full', 'Employee Master', e.id::text, 'upsert',
         jsonb_build_object('record_id', e.id, 'employee_code', e.employee_code, 'employee_name', e.full_name,
           'employment_type', e.employment_type, 'business_unit', bu.name, 'is_active', e.is_active), 'pending'
  FROM public.employees e LEFT JOIN public.business_units bu ON bu.id = e.default_bu_id
  ON CONFLICT (idempotency_key) DO UPDATE SET payload = EXCLUDED.payload, status = 'pending', updated_at = now();
  GET DIAGNOSTICS v_enqueued = ROW_COUNT;

  -- Enqueue Production History (non-secret reporting copy)
  INSERT INTO public.google_sheets_sync_outbox (idempotency_key, tab_name, record_id, operation, payload, status)
  SELECT 'Production History:' || pj.id::text || ':full', 'Production History', pj.id::text, 'upsert',
         jsonb_build_object(
           'record_id', pj.id, 'job_code', pj.job_code, 'batch_number', pb.display_batch_number,
           'production_date', pj.shift_date, 'shift', sh.code, 'business_unit', bu.name,
           'employee_code', e.employee_code, 'employee_name', e.full_name, 'part_number', p.part_number,
           'part_name', p.part_name, 'machine', m.machine_number, 'operation', o.operation_name,
           'fpi_status', pb.inspection_status, 'status', pj.status,
           'employee_entered_qty', COALESCE(ps.employee_entered_qty, ps.total_qty),
           'supervisor_verified_qty', ps.supervisor_verified_qty,
           'rejection_qty', ps.rejected_qty, 'rework_qty', ps.rework_qty,
           'accepted_qty', ps.accepted_qty, 'piece_rate', pj.rate_per_piece_snapshot
         ), 'pending'
  FROM public.production_jobs pj
  LEFT JOIN public.production_batches pb ON pb.id = pj.batch_id
  LEFT JOIN public.business_units bu ON bu.id = pj.business_unit_id
  LEFT JOIN public.shifts sh ON sh.id = pj.shift_id
  LEFT JOIN public.employees e ON e.id = pj.started_by_employee_id
  LEFT JOIN public.parts p ON p.id = pj.part_id
  LEFT JOIN public.machines m ON m.id = pj.machine_id
  LEFT JOIN public.operations o ON o.id = pj.operation_id
  LEFT JOIN public.production_submissions ps ON ps.job_id = pj.id AND ps.is_current = true
  ON CONFLICT (idempotency_key) DO UPDATE SET payload = EXCLUDED.payload, status = 'pending', updated_at = now();

  -- Enqueue Employee Earnings (zero credentials!)
  INSERT INTO public.google_sheets_sync_outbox (idempotency_key, tab_name, record_id, operation, payload, status)
  SELECT 'Employee Earnings:' || et.id::text || ':full', 'Employee Earnings', et.id::text, 'upsert',
         jsonb_build_object(
           'record_id', et.id, 'job_id', et.job_id, 'shift_date', et.shift_date,
           'employee_code', e.employee_code, 'employee_name', e.full_name,
           'job_type', et.job_type, 'payable_qty', et.original_qty, 'rework_qty', et.rework_qty,
           'piece_rate', et.rate_per_piece, 'share_bps', et.share_percentage_bps,
           'amount_inr', et.amount, 'state', et.state
         ), 'pending'
  FROM public.earnings_transactions et JOIN public.employees e ON e.id = et.employee_id
  ON CONFLICT (idempotency_key) DO UPDATE SET payload = EXCLUDED.payload, status = 'pending', updated_at = now();

  -- Enqueue Part Master
  INSERT INTO public.google_sheets_sync_outbox (idempotency_key, tab_name, record_id, operation, payload, status)
  SELECT 'Part Master:' || p.id::text || ':full', 'Part Master', p.id::text, 'upsert',
         jsonb_build_object('record_id', p.id, 'part_number', p.part_number, 'part_name', p.part_name,
           'drawing_number', p.drawing_number, 'revision', p.current_revision, 'is_active', p.is_active), 'pending'
  FROM public.parts p
  ON CONFLICT (idempotency_key) DO UPDATE SET payload = EXCLUDED.payload, status = 'pending', updated_at = now();

  -- Enqueue Machine Master
  INSERT INTO public.google_sheets_sync_outbox (idempotency_key, tab_name, record_id, operation, payload, status)
  SELECT 'Machine Master:' || m.id::text || ':full', 'Machine Master', m.id::text, 'upsert',
         jsonb_build_object('record_id', m.id, 'machine_code', m.machine_number, 'machine_name', m.machine_name,
           'business_unit', bu.name, 'is_active', m.is_active), 'pending'
  FROM public.machines m LEFT JOIN public.business_units bu ON bu.id = m.business_unit_id
  ON CONFLICT (idempotency_key) DO UPDATE SET payload = EXCLUDED.payload, status = 'pending', updated_at = now();

  RETURN jsonb_build_object('enqueued_employees', v_enqueued, 'ok', true);
END;
$$;

REVOKE ALL ON FUNCTION public.fn_get_google_sheets_status() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_get_google_sheets_status() TO authenticated;
REVOKE ALL ON FUNCTION public.fn_update_google_sheets_config(JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_update_google_sheets_config(JSONB) TO authenticated;
REVOKE ALL ON FUNCTION public.fn_retry_failed_sheets_sync() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_retry_failed_sheets_sync() TO authenticated;
REVOKE ALL ON FUNCTION public.fn_enqueue_sheets_full_sync() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_enqueue_sheets_full_sync() TO authenticated;

-- -----------------------------------------------------------------------------
-- 7. Upgrade fn_decide_fpi: In-Process Inspector is Primary Approver + Quality Hold
--    after production start + Auto-promote verified earnings + Notifications!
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
  v_emp_id UUID;
  v_machine_no TEXT;
  v_part_no TEXT;
BEGIN
  -- In-Process Inspector is PRIMARY FPI approver; Quality Supervisor handles escalations.
  -- Plant Head and Production Supervisor CANNOT bypass physical inspection approval!
  IF v_user_id IS NULL OR NOT (app_private.is_in_process_inspector() OR app_private.is_quality_supervisor()) THEN
    RAISE EXCEPTION 'Only an authorized In-Process Inspector or Quality Supervisor can approve, reject, or request reinspection for FPI';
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
  UPDATE public.production_batches SET inspection_status = p_decision WHERE id = v_ir.batch_id;

  SELECT pb.created_by_employee_id, m.machine_number, p.part_number
  INTO v_emp_id, v_machine_no, v_part_no
  FROM public.production_batches pb
  LEFT JOIN public.machines m ON m.id = pb.machine_id
  LEFT JOIN public.parts p ON p.id = pb.part_id
  WHERE pb.id = v_ir.batch_id;

  IF p_decision = 'approved' THEN
    -- Promote any earnings rows already verified by Production Supervisor (if no active hold!)
    IF NOT EXISTS (SELECT 1 FROM public.quality_holds WHERE batch_id = v_ir.batch_id AND status = 'active') THEN
      UPDATE public.earnings_transactions et
      SET state = 'approved', posted_at = now()
      FROM public.production_jobs pj
      WHERE et.job_id = pj.id
        AND pj.batch_id = v_ir.batch_id
        AND et.state = 'pending_quality_approval';
    END IF;

    IF v_emp_id IS NOT NULL THEN
      PERFORM app_private.fn_push_notification(
        'fpi-app-' || v_ir.id::text, 'fpi_approved', NULL, v_emp_id, v_ir.business_unit_id,
        'FPI Approved',
        'First Piece Inspection approved for ' || COALESCE(v_part_no,'') || ' on ' || COALESCE(v_machine_no,'') || '.',
        'success', 'inspection_report', v_ir.id::text, '/employee/dashboard', false
      );
    END IF;
  ELSE
    -- Rejection or reinspection AFTER production started -> immediate Quality Hold!
    UPDATE public.production_jobs
    SET status = 'on_hold'
    WHERE batch_id = v_ir.batch_id
      AND status IN ('active', 'submitted');

    INSERT INTO public.quality_holds (
      business_unit_id, batch_id, job_id, inspection_report_id, reason, status, placed_by_user_id
    ) VALUES (
      v_ir.business_unit_id, v_ir.batch_id, v_ir.job_id, v_ir.id,
      COALESCE(p_remarks, 'FPI ' || p_decision), 'active', v_user_id
    );

    -- Hold any pending earnings linked to this batch
    UPDATE public.earnings_transactions et
    SET state = 'quality_hold'
    FROM public.production_jobs pj
    WHERE et.job_id = pj.id
      AND pj.batch_id = v_ir.batch_id
      AND et.state IN ('pending_quality_approval', 'pending_production_approval', 'pending_both_approvals');

    IF v_emp_id IS NOT NULL THEN
      PERFORM app_private.fn_push_notification(
        'fpi-hold-emp-' || v_ir.id::text, 'quality_hold', NULL, v_emp_id, v_ir.business_unit_id,
        'STOP PRODUCTION — Quality Hold',
        COALESCE(v_machine_no,'') || ' • ' || COALESCE(v_part_no,'') || ': ' || COALESCE(p_remarks, p_decision),
        'critical', 'inspection_report', v_ir.id::text, '/employee/dashboard', true
      );
    END IF;
    PERFORM app_private.fn_push_notification(
      'fpi-hold-ps-' || v_ir.id::text, 'quality_hold', 'production_supervisor', NULL, v_ir.business_unit_id,
      'Quality Hold Alert',
      COALESCE(v_machine_no,'') || ' • ' || COALESCE(v_part_no,'') || ': ' || COALESCE(p_remarks, p_decision),
      'critical', 'inspection_report', v_ir.id::text, '/management/prod/quality', true
    );
    PERFORM app_private.fn_push_notification(
      'fpi-hold-qc-' || v_ir.id::text, 'quality_hold', 'quality_supervisor', NULL, v_ir.business_unit_id,
      'Quality Hold Escalation',
      COALESCE(v_machine_no,'') || ' • ' || COALESCE(v_part_no,'') || ': ' || COALESCE(p_remarks, p_decision),
      'critical', 'inspection_report', v_ir.id::text, '/management/qc/holds', true
    );
  END IF;

  PERFORM app_private.fn_enqueue_sheets_event(
    'Quality Approvals', v_ir.id::text,
    jsonb_build_object('inspection_report_id', v_ir.id, 'report_code', v_ir.report_code,
      'decision', p_decision, 'remarks', p_remarks, 'decided_at', now()),
    p_decision
  );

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
-- 8. fn_verify_and_decide_production — Supervisor Quantity Verification
--    Preserves immutable employee_entered_qty; pays on supervisor_verified_qty!
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_verify_and_decide_production(
  p_submission_id UUID,
  p_verified_qty INT,
  p_rejected_qty INT DEFAULT 0,
  p_rework_qty INT DEFAULT 0,
  p_rejection_reason TEXT DEFAULT NULL,
  p_remarks TEXT DEFAULT NULL,
  p_decision TEXT DEFAULT 'approved' -- 'approved' | 'returned' | 'hold'
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, app_private
AS $$
DECLARE
  v_user_id UUID := app_private.current_management_user_id();
  v_sub public.production_submissions%ROWTYPE;
  v_job public.production_jobs%ROWTYPE;
  v_batch public.production_batches%ROWTYPE;
  v_emp_qty INT;
  v_period_id UUID;
  v_gross_paise BIGINT;
  v_hold_active BOOLEAN;
  v_tx_state TEXT;
BEGIN
  IF v_user_id IS NULL OR NOT (app_private.is_production_supervisor() OR app_private.is_operational_head() OR app_private.is_plant_head()) THEN
    RAISE EXCEPTION 'Only Production Supervisor, Operational Head, or Plant Head can verify production quantities';
  END IF;

  SELECT * INTO v_sub FROM public.production_submissions WHERE id = p_submission_id FOR UPDATE;
  IF NOT FOUND OR NOT v_sub.is_current THEN
    RAISE EXCEPTION 'Current production submission not found';
  END IF;

  IF p_decision NOT IN ('approved', 'returned', 'hold') THEN
    RAISE EXCEPTION 'Invalid decision: %', p_decision;
  END IF;

  IF p_decision = 'approved' AND EXISTS (
    SELECT 1 FROM public.production_approvals WHERE submission_id = p_submission_id AND decision = 'approved'
  ) THEN
    RAISE EXCEPTION 'Submission already approved (duplicate approval prevented)';
  END IF;

  SELECT * INTO v_job FROM public.production_jobs WHERE id = v_sub.job_id FOR UPDATE;
  IF NOT app_private.can_access_bu(v_job.business_unit_id) THEN
    RAISE EXCEPTION 'Not authorized for this business unit';
  END IF;

  v_emp_qty := COALESCE(v_sub.employee_entered_qty, v_sub.total_qty);

  IF p_decision = 'returned' THEN
    IF p_remarks IS NULL OR length(trim(p_remarks)) = 0 THEN
      RAISE EXCEPTION 'Mandatory remark required when returning production for correction';
    END IF;
    UPDATE public.production_submissions
    SET employee_entered_qty = v_emp_qty,
        verification_remarks = p_remarks,
        verified_by_user_id = v_user_id,
        verified_at = now()
    WHERE id = v_sub.id;

    INSERT INTO public.production_approvals (submission_id, decision, decided_by, remarks)
    VALUES (v_sub.id, 'returned', v_user_id, p_remarks);
    UPDATE public.production_jobs SET status = 'returned' WHERE id = v_job.id;

    PERFORM app_private.fn_push_notification(
      'prod-ret-' || v_sub.id::text || '-' || now()::text, 'production_returned', NULL,
      v_job.started_by_employee_id, v_job.business_unit_id,
      'Production Returned for Correction',
      v_job.job_code || ': ' || p_remarks, 'warning',
      'production_job', v_job.id::text, '/employee/dashboard', true
    );
    RETURN jsonb_build_object('submission_id', v_sub.id, 'status', 'returned');
  END IF;

  -- Validate quantities for Approve or Hold
  IF p_verified_qty < 0 OR p_rejected_qty < 0 OR p_rework_qty < 0 THEN
    RAISE EXCEPTION 'Quantities cannot be negative';
  END IF;
  IF p_verified_qty = 0 THEN
    RAISE EXCEPTION 'Verified quantity must be greater than zero';
  END IF;
  IF (p_rejected_qty + p_rework_qty) > p_verified_qty THEN
    RAISE EXCEPTION 'Rejection (%) + Rework (%) cannot exceed verified quantity (%)',
      p_rejected_qty, p_rework_qty, p_verified_qty;
  END IF;
  IF p_verified_qty <> v_emp_qty AND (p_remarks IS NULL OR length(trim(p_remarks)) = 0) THEN
    RAISE EXCEPTION 'Correction remarks are mandatory when verified quantity differs from employee-entered quantity';
  END IF;
  IF p_rejected_qty > 0 AND (p_rejection_reason IS NULL OR length(trim(p_rejection_reason)) = 0) THEN
    RAISE EXCEPTION 'Rejection reason is mandatory when rejection quantity is greater than zero';
  END IF;

  UPDATE public.production_submissions
  SET employee_entered_qty = v_emp_qty,
      supervisor_verified_qty = p_verified_qty,
      total_qty = p_verified_qty,
      rejected_qty = p_rejected_qty,
      rework_qty = p_rework_qty,
      rejection_reason = NULLIF(trim(COALESCE(p_rejection_reason,'')), ''),
      verification_remarks = NULLIF(trim(COALESCE(p_remarks,'')), ''),
      verified_by_user_id = v_user_id,
      verified_at = now()
  WHERE id = v_sub.id;

  IF p_decision = 'hold' THEN
    UPDATE public.production_jobs SET status = 'on_hold' WHERE id = v_job.id;
    RETURN jsonb_build_object('submission_id', v_sub.id, 'status', 'on_hold');
  END IF;

  SELECT * INTO v_batch FROM public.production_batches WHERE id = v_job.batch_id FOR SHARE;
  v_period_id := app_private.fn_ensure_open_earning_period(v_job.shift_date);

  INSERT INTO public.production_approvals (submission_id, decision, decided_by, remarks)
  VALUES (v_sub.id, 'approved', v_user_id, p_remarks);
  UPDATE public.production_jobs SET status = 'approved' WHERE id = v_job.id;

  SELECT EXISTS (
    SELECT 1 FROM public.quality_holds qh WHERE qh.batch_id = v_batch.id AND qh.status = 'active'
  ) INTO v_hold_active;

  IF v_hold_active THEN
    v_tx_state := 'quality_hold';
  ELSIF v_batch.inspection_status = 'approved' THEN
    v_tx_state := 'approved';
  ELSE
    v_tx_state := 'pending_quality_approval';
  END IF;

  -- Final confirmed rule: Approved earnings = Supervisor-verified qty × Applicable piece rate!
  -- Rejected quantity is NOT deducted; rework receives ₹0 additional pay!
  v_gross_paise := ROUND(p_verified_qty::NUMERIC * v_job.rate_per_piece_snapshot * 100)::BIGINT;

  INSERT INTO public.earnings_transactions (
    submission_id, job_id, employee_id, business_unit_id, earning_period_id,
    shift_date, job_type, original_qty, rework_qty, rework_amount,
    rate_per_piece, gross_job_amount, share_percentage_bps, amount, state,
    idempotency_key, posted_at
  ) VALUES (
    v_sub.id, v_job.id, v_job.started_by_employee_id, v_job.business_unit_id, v_period_id,
    v_job.shift_date, v_job.job_type, p_verified_qty, p_rework_qty, 0.00,
    v_job.rate_per_piece_snapshot, (v_gross_paise::NUMERIC / 100.00)::NUMERIC(14,2),
    10000, (v_gross_paise::NUMERIC / 100.00)::NUMERIC(14,2), v_tx_state,
    v_sub.id::TEXT || ':' || v_job.started_by_employee_id::TEXT,
    CASE WHEN v_tx_state = 'approved' THEN now() ELSE NULL END
  ) ON CONFLICT (submission_id, employee_id) DO NOTHING;

  PERFORM app_private.fn_push_notification(
    'prod-app-' || v_sub.id::text, 'production_approved', NULL,
    v_job.started_by_employee_id, v_job.business_unit_id,
    CASE WHEN v_tx_state = 'approved' THEN 'Production Approved' ELSE 'Qty Verified — Quality Pending' END,
    v_job.job_code || ': ' || p_verified_qty || ' Nos verified' ||
      CASE WHEN p_rejected_qty > 0 THEN ' (' || p_rejected_qty || ' rejected)' ELSE '' END || '.',
    CASE WHEN v_tx_state = 'approved' THEN 'success' ELSE 'info' END,
    'production_job', v_job.id::text, '/employee/dashboard', false
  );

  PERFORM app_private.fn_enqueue_sheets_event(
    'Supervisor Approvals', v_sub.id::text,
    jsonb_build_object(
      'submission_id', v_sub.id, 'job_id', v_job.id, 'job_code', v_job.job_code,
      'employee_entered_qty', v_emp_qty, 'supervisor_verified_qty', p_verified_qty,
      'rejection_qty', p_rejected_qty, 'rework_qty', p_rework_qty,
      'accepted_qty', p_verified_qty - p_rejected_qty - p_rework_qty,
      'rejection_reason', p_rejection_reason, 'remarks', p_remarks,
      'earnings_state', v_tx_state, 'decided_at', now()
    ),
    'verified'
  );

  PERFORM app_private.fn_write_audit(
    'production.verified_approved', 'production_submissions', v_sub.id::TEXT,
    jsonb_build_object('employee_entered_qty', v_emp_qty),
    jsonb_build_object('verified_qty', p_verified_qty, 'rejected_qty', p_rejected_qty, 'rework_qty', p_rework_qty, 'earnings_state', v_tx_state),
    p_remarks
  );

  IF app_private.can_view_financials() THEN
    RETURN jsonb_build_object(
      'submission_id', v_sub.id, 'status', 'approved', 'earnings_state', v_tx_state,
      'verified_qty', p_verified_qty, 'gross_job_amount', (v_gross_paise::NUMERIC / 100.00)::NUMERIC(14,2)
    );
  ELSE
    RETURN jsonb_build_object(
      'submission_id', v_sub.id, 'status', 'approved', 'quality_clearance_status', v_tx_state,
      'verified_qty', p_verified_qty
    );
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.fn_verify_and_decide_production(UUID, INT, INT, INT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_verify_and_decide_production(UUID, INT, INT, INT, TEXT, TEXT, TEXT) TO authenticated;

-- -----------------------------------------------------------------------------
-- 9. Harden fn_submit_production: Strict FPI gate + employee_entered_qty snapshot
--    + immediate notification to Production Supervisor + Sheets outbox!
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_submit_production(
  p_idempotency_key UUID,
  p_job_id UUID,
  p_total_qty INT,
  p_rejected_qty INT DEFAULT 0,
  p_rework_qty INT DEFAULT 0,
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
  v_batch public.production_batches%ROWTYPE;
  v_sub_id UUID;
  v_part_no TEXT;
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

  -- STRICT P0 FIX: Block submission if no FPI was submitted for this batch!
  SELECT * INTO v_batch FROM public.production_batches WHERE id = v_job.batch_id;
  IF v_batch.inspection_status = 'not_submitted' THEN
    RAISE EXCEPTION 'First Piece Inspection (FPI) must be submitted before ending production for batch %', v_batch.display_batch_number;
  END IF;

  IF p_total_qty <= 0 OR p_rejected_qty < 0 OR p_rework_qty < 0
     OR (p_rejected_qty + p_rework_qty) > p_total_qty THEN
    RAISE EXCEPTION 'Invalid quantities: total=%, rejected=%, rework=%', p_total_qty, p_rejected_qty, p_rework_qty;
  END IF;

  INSERT INTO public.production_submissions (
    job_id, submission_version, submitted_by_employee_id, submitted_device_id,
    total_qty, employee_entered_qty, rejected_qty, rework_qty, remarks, is_current, idempotency_key
  ) VALUES (
    v_job.id, 1, v_emp_id, v_dev_id,
    p_total_qty, p_total_qty, p_rejected_qty, p_rework_qty, p_remarks, true, p_idempotency_key
  ) RETURNING id INTO v_sub_id;

  UPDATE public.production_jobs SET status = 'submitted', ended_at = now() WHERE id = v_job.id;

  IF p_close_batch THEN
    PERFORM public.fn_close_batch(v_job.batch_id);
  END IF;

  SELECT part_number INTO v_part_no FROM public.parts WHERE id = v_job.part_id;
  PERFORM app_private.fn_push_notification(
    'prod-sub-' || v_sub_id::text, 'production_submitted', 'production_supervisor', NULL, v_job.business_unit_id,
    'Production Submitted for Verification',
    v_job.job_code || ' • ' || COALESCE(v_part_no,'') || ' — ' || p_total_qty || ' Nos',
    'info', 'production_job', v_job.id::text, '/management/prod/approvals', true
  );

  PERFORM app_private.fn_enqueue_sheets_event(
    'Live Production', v_job.id::text,
    jsonb_build_object('job_id', v_job.id, 'job_code', v_job.job_code, 'batch_number', v_batch.display_batch_number,
      'employee_entered_qty', p_total_qty, 'status', 'submitted', 'submitted_at', now()),
    'submitted'
  );

  PERFORM app_private.fn_write_audit(
    'production.submitted', 'production_submissions', v_sub_id::TEXT,
    NULL,
    jsonb_build_object('job_id', v_job.id, 'employee_entered_qty', p_total_qty)
  );

  RETURN jsonb_build_object(
    'submission_id', v_sub_id,
    'accepted_qty', p_total_qty - p_rejected_qty - p_rework_qty,
    'payable_qty', p_total_qty
  );
END;
$$;

-- -----------------------------------------------------------------------------
-- 10. Expose verification columns on v_supervisor_production_jobs (ZERO money!)
-- -----------------------------------------------------------------------------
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
  pa.decided_at AS approval_decided_at,
  COALESCE(ps.employee_entered_qty, ps.total_qty) AS employee_entered_qty,
  ps.supervisor_verified_qty,
  ps.verification_remarks,
  ps.rejection_reason,
  ps.verified_at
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
