-- =============================================================================
-- VMIPL ProTrack — Migration 010: Support native Supabase Auth app_metadata
-- Allows Edge Function `employee-pin-auth` to mint real Supabase-signed JWTs
-- (ES256/HS256/RS256 compatible, zero manual JWT secret required) carrying
-- server-only `app_metadata` claims: app_role, employee_id, device_id, session_id.
-- Still re-validates open unexpired row in app_private.employee_sessions +
-- active employee + authorized non-revoked device on EVERY query!
-- =============================================================================

CREATE OR REPLACE FUNCTION app_private.employee_claim(p_key TEXT)
RETURNS TEXT
LANGUAGE sql STABLE SET search_path = pg_catalog, public, app_private AS $$
  SELECT COALESCE(
    NULLIF(app_private.jwt_claims() -> 'app_metadata' ->> p_key, ''),
    NULLIF(app_private.jwt_claims() ->> p_key, '')
  );
$$;

CREATE OR REPLACE FUNCTION app_private.is_employee_session()
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  SELECT EXISTS (
    SELECT 1
    FROM app_private.employee_sessions s
    JOIN public.employees e ON e.id = s.employee_id
    JOIN public.registered_devices d ON d.id = s.device_id
    WHERE app_private.employee_claim('app_role') = 'employee'
      AND s.id = NULLIF(app_private.employee_claim('session_id'), '')::uuid
      AND s.employee_id = NULLIF(app_private.employee_claim('employee_id'), '')::uuid
      AND s.device_id = NULLIF(app_private.employee_claim('device_id'), '')::uuid
      AND s.ended_at IS NULL
      AND s.expires_at > now()
      AND e.is_active = true
      AND d.status = 'authorized'
      AND d.revoked_at IS NULL
  );
$$;

CREATE OR REPLACE FUNCTION app_private.current_employee_id()
RETURNS UUID
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  SELECT CASE
    WHEN app_private.is_employee_session()
      THEN NULLIF(app_private.employee_claim('employee_id'), '')::uuid
    ELSE NULL
  END;
$$;

CREATE OR REPLACE FUNCTION app_private.current_device_id()
RETURNS UUID
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, app_private AS $$
  SELECT CASE
    WHEN app_private.is_employee_session()
      THEN NULLIF(app_private.employee_claim('device_id'), '')::uuid
    ELSE NULL
  END;
$$;
