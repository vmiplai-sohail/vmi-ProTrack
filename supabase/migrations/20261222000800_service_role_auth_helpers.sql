-- =============================================================================
-- VMIPL ProTrack — Migration 008: service_role-ONLY Auth/Device Bridge RPCs
--
-- Keeps `app_private` 100% SEALED from PostgREST exposed schemas while letting
-- Edge Functions (`service_role` key only) read/write PIN hashes, device
-- credentials, auth attempts, and tablet sessions safely.
--
-- EVERY function below revokes EXECUTE from PUBLIC, anon, and authenticated!
-- =============================================================================

CREATE OR REPLACE FUNCTION public.srv_get_device_credential(p_device_id UUID)
RETURNS TABLE(
  device_id UUID,
  device_name TEXT,
  business_unit_id UUID,
  status TEXT,
  device_revoked_at TIMESTAMPTZ,
  secret_hash TEXT,
  cred_revoked_at TIMESTAMPTZ
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  SELECT
    d.id, d.device_name, d.business_unit_id, d.status, d.revoked_at,
    c.secret_hash, c.revoked_at
  FROM public.registered_devices d
  LEFT JOIN app_private.device_credentials c ON c.device_id = d.id
  WHERE d.id = p_device_id;
$$;

CREATE OR REPLACE FUNCTION public.srv_store_device_credential(p_device_id UUID, p_secret_hash TEXT)
RETURNS VOID
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  INSERT INTO app_private.device_credentials (device_id, secret_hash, issued_at, revoked_at)
  VALUES (p_device_id, p_secret_hash, now(), NULL)
  ON CONFLICT (device_id) DO UPDATE
    SET secret_hash = EXCLUDED.secret_hash,
        rotated_at = now(),
        revoked_at = NULL;
$$;

CREATE OR REPLACE FUNCTION public.srv_count_device_failures(p_device_id UUID, p_since TIMESTAMPTZ)
RETURNS INT
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  SELECT COUNT(*)::INT
  FROM app_private.auth_attempts
  WHERE device_id = p_device_id
    AND succeeded = false
    AND attempted_at >= p_since;
$$;

CREATE OR REPLACE FUNCTION public.srv_record_auth_attempt(
  p_employee_code TEXT,
  p_device_id UUID,
  p_succeeded BOOLEAN,
  p_reason TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  INSERT INTO app_private.auth_attempts (employee_code, device_id, succeeded, failure_reason)
  VALUES (p_employee_code, p_device_id, p_succeeded, p_reason);
$$;

CREATE OR REPLACE FUNCTION public.srv_get_employee_auth(p_employee_id UUID)
RETURNS TABLE(pin_hash TEXT, failed_attempts INT, locked_until TIMESTAMPTZ)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  SELECT ea.pin_hash, ea.failed_attempts, ea.locked_until
  FROM app_private.employee_authentication ea
  WHERE ea.employee_id = p_employee_id;
$$;

CREATE OR REPLACE FUNCTION public.srv_upsert_employee_auth(
  p_employee_id UUID,
  p_pin_hash TEXT,
  p_failed_attempts INT,
  p_locked_until TIMESTAMPTZ,
  p_updated_by UUID DEFAULT NULL
)
RETURNS VOID
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  INSERT INTO app_private.employee_authentication (
    employee_id, pin_hash, failed_attempts, locked_until, pin_updated_at, pin_updated_by
  ) VALUES (
    p_employee_id, p_pin_hash, p_failed_attempts, p_locked_until, now(), p_updated_by
  )
  ON CONFLICT (employee_id) DO UPDATE SET
    pin_hash = EXCLUDED.pin_hash,
    failed_attempts = EXCLUDED.failed_attempts,
    locked_until = EXCLUDED.locked_until,
    pin_updated_at = now(),
    pin_updated_by = COALESCE(EXCLUDED.pin_updated_by, app_private.employee_authentication.pin_updated_by);
$$;

CREATE OR REPLACE FUNCTION public.srv_update_employee_failures(
  p_employee_id UUID,
  p_failed_attempts INT,
  p_locked_until TIMESTAMPTZ
)
RETURNS VOID
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  UPDATE app_private.employee_authentication
  SET failed_attempts = p_failed_attempts, locked_until = p_locked_until
  WHERE employee_id = p_employee_id;
$$;

CREATE OR REPLACE FUNCTION public.srv_create_employee_session(
  p_employee_id UUID,
  p_device_id UUID,
  p_token_hash TEXT,
  p_expires_at TIMESTAMPTZ,
  p_offline_expires_at TIMESTAMPTZ
)
RETURNS UUID
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  INSERT INTO app_private.employee_sessions (
    employee_id, device_id, session_token_hash, expires_at, offline_expires_at
  ) VALUES (
    p_employee_id, p_device_id, p_token_hash, p_expires_at, p_offline_expires_at
  )
  RETURNING id;
$$;

CREATE OR REPLACE FUNCTION public.srv_end_employee_session(
  p_session_id UUID,
  p_device_id UUID,
  p_reason TEXT
)
RETURNS VOID
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  UPDATE app_private.employee_sessions
  SET ended_at = now(), end_reason = p_reason
  WHERE id = p_session_id AND device_id = p_device_id AND ended_at IS NULL;
$$;

CREATE OR REPLACE FUNCTION public.srv_end_all_employee_sessions(
  p_employee_id UUID,
  p_reason TEXT
)
RETURNS VOID
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  UPDATE app_private.employee_sessions
  SET ended_at = now(), end_reason = p_reason
  WHERE employee_id = p_employee_id AND ended_at IS NULL;
$$;

CREATE OR REPLACE FUNCTION public.srv_revoke_device_sessions(
  p_device_id UUID,
  p_reason TEXT
)
RETURNS VOID
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  UPDATE app_private.employee_sessions
  SET ended_at = now(), end_reason = p_reason
  WHERE device_id = p_device_id AND ended_at IS NULL;
  UPDATE app_private.device_credentials
  SET revoked_at = now()
  WHERE device_id = p_device_id AND revoked_at IS NULL;
$$;

-- Plant Head RPC to suspend/revoke/re-authorize a tablet cleanly (also revokes sessions immediately)
CREATE OR REPLACE FUNCTION public.fn_set_device_status(
  p_device_id UUID,
  p_status TEXT,
  p_reason TEXT
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
DECLARE
  v_user_id UUID := app_private.current_management_user_id();
  v_dev public.registered_devices%ROWTYPE;
BEGIN
  IF NOT app_private.is_plant_head() THEN
    RAISE EXCEPTION 'Only Plant Head can change tablet authorization status';
  END IF;
  IF p_status NOT IN ('authorized', 'suspended', 'revoked') THEN
    RAISE EXCEPTION 'Invalid device status: %', p_status;
  END IF;
  IF p_reason IS NULL OR length(trim(p_reason)) < 3 THEN
    RAISE EXCEPTION 'Reason is required';
  END IF;
  SELECT * INTO v_dev FROM public.registered_devices WHERE id = p_device_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Device not found'; END IF;

  UPDATE public.registered_devices
  SET status = p_status,
      revoked_at = CASE WHEN p_status = 'revoked' THEN now() ELSE NULL END,
      revocation_reason = CASE WHEN p_status = 'revoked' THEN p_reason ELSE revocation_reason END,
      updated_at = now()
  WHERE id = p_device_id;

  IF p_status IN ('suspended', 'revoked') THEN
    PERFORM public.srv_revoke_device_sessions(p_device_id, 'device_' || p_status);
  END IF;
  IF p_status = 'revoked' THEN
    INSERT INTO public.device_revocations (device_id, revoked_by, reason)
    VALUES (p_device_id, v_user_id, p_reason);
  END IF;

  PERFORM app_private.fn_write_audit('device.status_' || p_status, 'registered_devices', p_device_id::TEXT,
    jsonb_build_object('status', v_dev.status), jsonb_build_object('status', p_status), p_reason);
  RETURN jsonb_build_object('device_id', p_device_id, 'status', p_status);
END;
$$;

-- Lock ALL srv_* helpers strictly to service_role ONLY!
REVOKE ALL ON FUNCTION public.srv_get_device_credential(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.srv_store_device_credential(UUID, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.srv_count_device_failures(UUID, TIMESTAMPTZ) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.srv_record_auth_attempt(TEXT, UUID, BOOLEAN, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.srv_get_employee_auth(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.srv_upsert_employee_auth(UUID, TEXT, INT, TIMESTAMPTZ, UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.srv_update_employee_failures(UUID, INT, TIMESTAMPTZ) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.srv_create_employee_session(UUID, UUID, TEXT, TIMESTAMPTZ, TIMESTAMPTZ) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.srv_end_employee_session(UUID, UUID, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.srv_end_all_employee_sessions(UUID, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.srv_revoke_device_sessions(UUID, TEXT) FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.srv_get_device_credential(UUID) TO service_role;
GRANT EXECUTE ON FUNCTION public.srv_store_device_credential(UUID, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.srv_count_device_failures(UUID, TIMESTAMPTZ) TO service_role;
GRANT EXECUTE ON FUNCTION public.srv_record_auth_attempt(TEXT, UUID, BOOLEAN, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.srv_get_employee_auth(UUID) TO service_role;
GRANT EXECUTE ON FUNCTION public.srv_upsert_employee_auth(UUID, TEXT, INT, TIMESTAMPTZ, UUID) TO service_role;
GRANT EXECUTE ON FUNCTION public.srv_update_employee_failures(UUID, INT, TIMESTAMPTZ) TO service_role;
GRANT EXECUTE ON FUNCTION public.srv_create_employee_session(UUID, UUID, TEXT, TIMESTAMPTZ, TIMESTAMPTZ) TO service_role;
GRANT EXECUTE ON FUNCTION public.srv_end_employee_session(UUID, UUID, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.srv_end_all_employee_sessions(UUID, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.srv_revoke_device_sessions(UUID, TEXT) TO service_role;

REVOKE ALL ON FUNCTION public.fn_set_device_status(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_set_device_status(UUID, TEXT, TEXT) TO authenticated;
