-- =============================================================================
-- VMIPL ProTrack — Migration 009: Grant service_role access for Edge Functions
-- Migration 005 revoked ALL from PUBLIC/anon and only granted SELECT to
-- `authenticated`. Trusted server-side Edge Functions run as `service_role`
-- (NEVER exposed to Flutter) and need table access in `public`.
-- =============================================================================

GRANT USAGE ON SCHEMA public TO service_role;
GRANT ALL ON ALL TABLES IN SCHEMA public TO service_role;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT USAGE, SELECT ON SEQUENCES TO service_role;
