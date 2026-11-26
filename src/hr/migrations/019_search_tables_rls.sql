-- ═══════════════════════════════════════════════════════════════════════════
-- Migration 019: RLS for Search Tables
-- ═══════════════════════════════════════════════════════════════════════════
--
-- C8X-107BT-A Security Remediation
--
-- Addresses: Tables hr_search_analytics and hr_search_rate_limits were
-- created in migration 017 without Row Level Security.
--
-- Impact: Without RLS, these tables could be accessed directly by:
--   - anon role (via public Supabase URL)
--   - authenticated role (any logged-in user)
--
-- Data exposure risk:
--   - hr_search_analytics: User IDs + hashed queries (privacy concern)
--   - hr_search_rate_limits: User IDs + rate counters (low risk)
--
-- Mitigation: Both tables are accessed ONLY via SECURITY DEFINER functions:
--   - hr_search_knowledge() inserts analytics and updates rate limits
--   - hr_check_search_rate_limit() manages rate limiting
--   - hr_search_analytics_summary() reads analytics (admin only)
--
-- Security model (matches 003_hr_security.sql pattern):
--   - service_role: Full access (bypasses RLS by design)
--   - anon: No access (defense-in-depth)
--   - authenticated: No access (defense-in-depth)
--   - hr_reader: No access (not needed; functions use SECURITY DEFINER)
--
-- ═══════════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 1: Enable RLS on search tables
-- ═══════════════════════════════════════════════════════════════════════════

ALTER TABLE hr_search_analytics ENABLE ROW LEVEL SECURITY;
ALTER TABLE hr_search_rate_limits ENABLE ROW LEVEL SECURITY;

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 2: service_role policies (full access for HR service)
-- ═══════════════════════════════════════════════════════════════════════════
-- Note: service_role bypasses RLS by design in Supabase, but explicit
-- policies provide documentation and ensure consistent behavior if
-- RLS FORCE is ever enabled.

CREATE POLICY "hr_service_search_analytics" ON hr_search_analytics
  FOR ALL TO service_role USING (true) WITH CHECK (true);

CREATE POLICY "hr_service_rate_limits" ON hr_search_rate_limits
  FOR ALL TO service_role USING (true) WITH CHECK (true);

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 3: Deny anon access (defense-in-depth)
-- ═══════════════════════════════════════════════════════════════════════════

CREATE POLICY "hr_deny_anon_search_analytics" ON hr_search_analytics
  FOR ALL TO anon USING (false);

CREATE POLICY "hr_deny_anon_rate_limits" ON hr_search_rate_limits
  FOR ALL TO anon USING (false);

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 4: Deny authenticated access (defense-in-depth)
-- ═══════════════════════════════════════════════════════════════════════════

CREATE POLICY "hr_deny_auth_search_analytics" ON hr_search_analytics
  FOR ALL TO authenticated USING (false);

CREATE POLICY "hr_deny_auth_rate_limits" ON hr_search_rate_limits
  FOR ALL TO authenticated USING (false);

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 5: Verification
-- ═══════════════════════════════════════════════════════════════════════════

DO $$
DECLARE
  v_analytics_rls boolean;
  v_rate_limits_rls boolean;
  v_analytics_policies integer;
  v_rate_limits_policies integer;
BEGIN
  -- Check RLS enabled
  SELECT relrowsecurity INTO v_analytics_rls
  FROM pg_class WHERE relname = 'hr_search_analytics';

  SELECT relrowsecurity INTO v_rate_limits_rls
  FROM pg_class WHERE relname = 'hr_search_rate_limits';

  -- Count policies
  SELECT COUNT(*) INTO v_analytics_policies
  FROM pg_policy pol
  JOIN pg_class c ON c.oid = pol.polrelid
  WHERE c.relname = 'hr_search_analytics';

  SELECT COUNT(*) INTO v_rate_limits_policies
  FROM pg_policy pol
  JOIN pg_class c ON c.oid = pol.polrelid
  WHERE c.relname = 'hr_search_rate_limits';

  -- Report
  RAISE NOTICE '';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'MIGRATION 019 VERIFICATION - RLS for Search Tables';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'hr_search_analytics RLS:   %', CASE WHEN v_analytics_rls THEN 'ENABLED' ELSE 'DISABLED' END;
  RAISE NOTICE 'hr_search_analytics policies: %', v_analytics_policies;
  RAISE NOTICE 'hr_search_rate_limits RLS: %', CASE WHEN v_rate_limits_rls THEN 'ENABLED' ELSE 'DISABLED' END;
  RAISE NOTICE 'hr_search_rate_limits policies: %', v_rate_limits_policies;
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';

  -- Fail if verification doesn't pass
  IF NOT v_analytics_rls OR NOT v_rate_limits_rls THEN
    RAISE EXCEPTION 'Migration 019 failed: RLS not enabled on all tables';
  END IF;

  IF v_analytics_policies < 3 OR v_rate_limits_policies < 3 THEN
    RAISE EXCEPTION 'Migration 019 failed: Expected 3 policies per table (service_role, anon, authenticated)';
  END IF;

  RAISE NOTICE '✅ Migration 019 verification passed';
END $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- ROLLBACK PLAN
-- ═══════════════════════════════════════════════════════════════════════════
-- To rollback this migration (if needed):
--
-- DROP POLICY IF EXISTS "hr_deny_auth_rate_limits" ON hr_search_rate_limits;
-- DROP POLICY IF EXISTS "hr_deny_auth_search_analytics" ON hr_search_analytics;
-- DROP POLICY IF EXISTS "hr_deny_anon_rate_limits" ON hr_search_rate_limits;
-- DROP POLICY IF EXISTS "hr_deny_anon_search_analytics" ON hr_search_analytics;
-- DROP POLICY IF EXISTS "hr_service_rate_limits" ON hr_search_rate_limits;
-- DROP POLICY IF EXISTS "hr_service_search_analytics" ON hr_search_analytics;
-- ALTER TABLE hr_search_rate_limits DISABLE ROW LEVEL SECURITY;
-- ALTER TABLE hr_search_analytics DISABLE ROW LEVEL SECURITY;
--
-- Note: Rollback returns tables to the insecure state. Only use if the
-- migration causes functionality issues that cannot be otherwise resolved.
-- ═══════════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════════════════════
-- END OF MIGRATION 019
-- ═══════════════════════════════════════════════════════════════════════════
