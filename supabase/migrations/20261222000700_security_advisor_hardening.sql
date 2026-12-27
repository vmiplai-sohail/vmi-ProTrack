-- =============================================================================
-- VMIPL ProTrack — Migration 007: Security Advisor Hardening
-- Fixes all 3 `function_search_path_mutable` warnings on app_private helpers.
-- Forward-only migration (preserves Migrations 001–006 history untouched).
-- =============================================================================

ALTER FUNCTION app_private.fn_block_audit_mutation()
  SET search_path = pg_catalog, public, app_private;

ALTER FUNCTION app_private.jwt_claims()
  SET search_path = pg_catalog, public, app_private;

ALTER FUNCTION app_private.fn_resolve_ist_shift(TIMESTAMPTZ)
  SET search_path = pg_catalog, public, app_private;
