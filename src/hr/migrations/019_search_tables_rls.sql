-- ═══════════════════════════════════════════════════════════════════════════
-- Migration 019: RLS and Privilege Hardening for Search Tables
-- ═══════════════════════════════════════════════════════════════════════════
--
-- C8X-107BT-A Security Remediation
-- Target: HR Supabase project vzrlnshdxrupukzhfllf
--
-- Addresses: Tables public.hr_search_analytics and public.hr_search_rate_limits
-- were created in migration 017 without Row Level Security and may have
-- inherited default PUBLIC privileges.
--
-- Data at risk:
--   - hr_search_analytics: User IDs + hashed queries (privacy concern)
--   - hr_search_rate_limits: User IDs + rate counters (low risk)
--
-- Intended access model:
--   - Both tables accessed ONLY via SECURITY DEFINER functions:
--     * hr_search_knowledge() - inserts analytics, updates rate limits
--     * hr_check_search_rate_limit() - manages rate limiting
--     * hr_search_analytics_summary() - reads analytics (service_role only)
--   - Direct table access is NOT required by any role.
--
-- Security measures applied:
--   1. REVOKE all table privileges from PUBLIC, anon, authenticated, hr_reader
--   2. GRANT table access only to service_role (for maintenance/debugging)
--   3. Enable RLS with restrictive default-deny policies
--   4. Explicit deny policies for anon and authenticated (defense-in-depth)
--
-- Note on service_role and RLS:
--   service_role bypasses RLS unless the table uses FORCE ROW LEVEL SECURITY.
--   We do NOT use FORCE RLS here because service_role needs maintenance access.
--   The primary protection is REVOKE/GRANT; RLS provides defense-in-depth.
--
-- ═══════════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════════════════════
-- PREFLIGHT: Verify tables exist and capture current state
-- ═══════════════════════════════════════════════════════════════════════════

DO $$
DECLARE
  v_analytics_exists boolean;
  v_rate_limits_exists boolean;
BEGIN
  SELECT EXISTS (
    SELECT 1 FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = 'hr_search_analytics'
  ) INTO v_analytics_exists;

  SELECT EXISTS (
    SELECT 1 FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = 'hr_search_rate_limits'
  ) INTO v_rate_limits_exists;

  IF NOT v_analytics_exists THEN
    RAISE EXCEPTION 'PREFLIGHT FAILED: public.hr_search_analytics does not exist';
  END IF;

  IF NOT v_rate_limits_exists THEN
    RAISE EXCEPTION 'PREFLIGHT FAILED: public.hr_search_rate_limits does not exist';
  END IF;

  RAISE NOTICE 'PREFLIGHT: Both target tables exist';
END $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 1: Revoke all table privileges (primary protection)
-- ═══════════════════════════════════════════════════════════════════════════
-- Direct table access is not required. All access goes through SECURITY DEFINER
-- functions which execute with the function owner's privileges.

-- hr_search_analytics
REVOKE ALL ON TABLE public.hr_search_analytics FROM PUBLIC;
REVOKE ALL ON TABLE public.hr_search_analytics FROM anon;
REVOKE ALL ON TABLE public.hr_search_analytics FROM authenticated;
REVOKE ALL ON TABLE public.hr_search_analytics FROM hr_reader;

-- hr_search_rate_limits
REVOKE ALL ON TABLE public.hr_search_rate_limits FROM PUBLIC;
REVOKE ALL ON TABLE public.hr_search_rate_limits FROM anon;
REVOKE ALL ON TABLE public.hr_search_rate_limits FROM authenticated;
REVOKE ALL ON TABLE public.hr_search_rate_limits FROM hr_reader;

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 2: Grant service_role access (for maintenance/debugging only)
-- ═══════════════════════════════════════════════════════════════════════════

GRANT ALL ON TABLE public.hr_search_analytics TO service_role;
GRANT ALL ON TABLE public.hr_search_rate_limits TO service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 3: Enable Row Level Security (defense-in-depth)
-- ═══════════════════════════════════════════════════════════════════════════

ALTER TABLE public.hr_search_analytics ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_search_rate_limits ENABLE ROW LEVEL SECURITY;

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 4: Create RLS policies (idempotent with DROP IF EXISTS)
-- ═══════════════════════════════════════════════════════════════════════════

-- Drop existing policies if re-running migration
DROP POLICY IF EXISTS "hr_service_search_analytics" ON public.hr_search_analytics;
DROP POLICY IF EXISTS "hr_deny_anon_search_analytics" ON public.hr_search_analytics;
DROP POLICY IF EXISTS "hr_deny_auth_search_analytics" ON public.hr_search_analytics;
DROP POLICY IF EXISTS "hr_service_rate_limits" ON public.hr_search_rate_limits;
DROP POLICY IF EXISTS "hr_deny_anon_rate_limits" ON public.hr_search_rate_limits;
DROP POLICY IF EXISTS "hr_deny_auth_rate_limits" ON public.hr_search_rate_limits;

-- service_role: Full access
-- (service_role bypasses RLS by default, but explicit policy documents intent)
CREATE POLICY "hr_service_search_analytics" ON public.hr_search_analytics
  FOR ALL TO service_role USING (true) WITH CHECK (true);

CREATE POLICY "hr_service_rate_limits" ON public.hr_search_rate_limits
  FOR ALL TO service_role USING (true) WITH CHECK (true);

-- anon: Explicit deny (defense-in-depth, supplements REVOKE)
CREATE POLICY "hr_deny_anon_search_analytics" ON public.hr_search_analytics
  FOR ALL TO anon USING (false);

CREATE POLICY "hr_deny_anon_rate_limits" ON public.hr_search_rate_limits
  FOR ALL TO anon USING (false);

-- authenticated: Explicit deny (defense-in-depth, supplements REVOKE)
CREATE POLICY "hr_deny_auth_search_analytics" ON public.hr_search_analytics
  FOR ALL TO authenticated USING (false);

CREATE POLICY "hr_deny_auth_rate_limits" ON public.hr_search_rate_limits
  FOR ALL TO authenticated USING (false);

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 5: Verify SECURITY DEFINER function security
-- ═══════════════════════════════════════════════════════════════════════════

DO $$
DECLARE
  v_fn RECORD;
  v_issues text := '';
BEGIN
  RAISE NOTICE '';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'SECURITY DEFINER FUNCTION AUDIT';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';

  FOR v_fn IN
    SELECT
      p.proname AS fn_name,
      p.prosecdef AS is_secdef,
      p.proconfig AS config,
      CASE WHEN has_function_privilege('anon', p.oid, 'EXECUTE') THEN 'YES' ELSE 'NO' END AS anon_exec,
      CASE WHEN has_function_privilege('authenticated', p.oid, 'EXECUTE') THEN 'YES' ELSE 'NO' END AS auth_exec,
      CASE WHEN has_function_privilege('hr_reader', p.oid, 'EXECUTE') THEN 'YES' ELSE 'NO' END AS reader_exec
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname IN ('hr_search_knowledge', 'hr_check_search_rate_limit', 'hr_search_analytics_summary')
  LOOP
    RAISE NOTICE '  % | SECDEF=% | anon=% | auth=% | hr_reader=%',
      v_fn.fn_name, v_fn.is_secdef, v_fn.anon_exec, v_fn.auth_exec, v_fn.reader_exec;

    -- Check search_path is set
    IF v_fn.config IS NULL OR NOT (v_fn.config::text LIKE '%search_path%') THEN
      v_issues := v_issues || v_fn.fn_name || ': missing search_path config; ';
    END IF;

    -- Check SECURITY DEFINER
    IF NOT v_fn.is_secdef THEN
      v_issues := v_issues || v_fn.fn_name || ': not SECURITY DEFINER; ';
    END IF;

    -- hr_check_search_rate_limit and hr_search_analytics_summary should NOT be callable by anon/auth/hr_reader
    IF v_fn.fn_name IN ('hr_check_search_rate_limit', 'hr_search_analytics_summary') THEN
      IF v_fn.anon_exec = 'YES' OR v_fn.auth_exec = 'YES' OR v_fn.reader_exec = 'YES' THEN
        v_issues := v_issues || v_fn.fn_name || ': should not be executable by anon/auth/hr_reader; ';
      END IF;
    END IF;

    -- hr_search_knowledge should only be callable by hr_reader (not anon/auth directly)
    IF v_fn.fn_name = 'hr_search_knowledge' THEN
      IF v_fn.anon_exec = 'YES' OR v_fn.auth_exec = 'YES' THEN
        v_issues := v_issues || v_fn.fn_name || ': should not be directly executable by anon/auth; ';
      END IF;
    END IF;
  END LOOP;

  IF v_issues <> '' THEN
    RAISE WARNING 'FUNCTION SECURITY ISSUES: %', v_issues;
  ELSE
    RAISE NOTICE '✅ All SECURITY DEFINER functions have proper configuration';
  END IF;
END $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 6: Comprehensive verification
-- ═══════════════════════════════════════════════════════════════════════════

DO $$
DECLARE
  v_table RECORD;
  v_all_passed boolean := true;
  v_anon_select boolean;
  v_auth_select boolean;
  v_reader_select boolean;
BEGIN
  RAISE NOTICE '';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'MIGRATION 019 VERIFICATION';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';

  -- Check RLS status and policy counts
  FOR v_table IN
    SELECT
      c.relname AS table_name,
      c.relrowsecurity AS rls_enabled,
      (SELECT COUNT(*) FROM pg_policy WHERE polrelid = c.oid) AS policy_count
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relname IN ('hr_search_analytics', 'hr_search_rate_limits')
    ORDER BY c.relname
  LOOP
    IF v_table.rls_enabled AND v_table.policy_count >= 3 THEN
      RAISE NOTICE '✅ %: RLS=ON, policies=%', v_table.table_name, v_table.policy_count;
    ELSE
      RAISE NOTICE '❌ %: RLS=%, policies=%', v_table.table_name,
        CASE WHEN v_table.rls_enabled THEN 'ON' ELSE 'OFF' END, v_table.policy_count;
      v_all_passed := false;
    END IF;
  END LOOP;

  -- Check privilege revocation (anon should NOT have SELECT)
  SELECT has_table_privilege('anon', 'public.hr_search_analytics', 'SELECT') INTO v_anon_select;
  SELECT has_table_privilege('authenticated', 'public.hr_search_analytics', 'SELECT') INTO v_auth_select;
  SELECT has_table_privilege('hr_reader', 'public.hr_search_analytics', 'SELECT') INTO v_reader_select;

  IF NOT v_anon_select THEN
    RAISE NOTICE '✅ anon cannot SELECT hr_search_analytics';
  ELSE
    RAISE NOTICE '❌ anon CAN SELECT hr_search_analytics (REVOKE failed)';
    v_all_passed := false;
  END IF;

  IF NOT v_auth_select THEN
    RAISE NOTICE '✅ authenticated cannot SELECT hr_search_analytics';
  ELSE
    RAISE NOTICE '❌ authenticated CAN SELECT hr_search_analytics (REVOKE failed)';
    v_all_passed := false;
  END IF;

  IF NOT v_reader_select THEN
    RAISE NOTICE '✅ hr_reader cannot SELECT hr_search_analytics';
  ELSE
    RAISE NOTICE '❌ hr_reader CAN SELECT hr_search_analytics (REVOKE failed)';
    v_all_passed := false;
  END IF;

  -- Check rate_limits table privileges
  SELECT has_table_privilege('anon', 'public.hr_search_rate_limits', 'SELECT') INTO v_anon_select;
  SELECT has_table_privilege('authenticated', 'public.hr_search_rate_limits', 'SELECT') INTO v_auth_select;

  IF NOT v_anon_select THEN
    RAISE NOTICE '✅ anon cannot SELECT hr_search_rate_limits';
  ELSE
    RAISE NOTICE '❌ anon CAN SELECT hr_search_rate_limits (REVOKE failed)';
    v_all_passed := false;
  END IF;

  IF NOT v_auth_select THEN
    RAISE NOTICE '✅ authenticated cannot SELECT hr_search_rate_limits';
  ELSE
    RAISE NOTICE '❌ authenticated CAN SELECT hr_search_rate_limits (REVOKE failed)';
    v_all_passed := false;
  END IF;

  RAISE NOTICE '═══════════════════════════════════════════════════════════════';

  IF NOT v_all_passed THEN
    RAISE EXCEPTION 'Migration 019 verification FAILED - review output above';
  END IF;

  RAISE NOTICE '✅ Migration 019 verification PASSED';
  RAISE NOTICE '';
  RAISE NOTICE 'Security summary:';
  RAISE NOTICE '  - Table privileges revoked from PUBLIC, anon, authenticated, hr_reader';
  RAISE NOTICE '  - RLS enabled with deny policies for anon/authenticated';
  RAISE NOTICE '  - Only service_role has direct table access';
  RAISE NOTICE '  - Application access via SECURITY DEFINER functions only';
END $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- ROLLBACK PLAN
-- ═══════════════════════════════════════════════════════════════════════════
-- To rollback this migration while maintaining function operability:
--
-- -- Step 1: Drop RLS policies
-- DROP POLICY IF EXISTS "hr_deny_auth_rate_limits" ON public.hr_search_rate_limits;
-- DROP POLICY IF EXISTS "hr_deny_auth_search_analytics" ON public.hr_search_analytics;
-- DROP POLICY IF EXISTS "hr_deny_anon_rate_limits" ON public.hr_search_rate_limits;
-- DROP POLICY IF EXISTS "hr_deny_anon_search_analytics" ON public.hr_search_analytics;
-- DROP POLICY IF EXISTS "hr_service_rate_limits" ON public.hr_search_rate_limits;
-- DROP POLICY IF EXISTS "hr_service_search_analytics" ON public.hr_search_analytics;
--
-- -- Step 2: Disable RLS
-- ALTER TABLE public.hr_search_rate_limits DISABLE ROW LEVEL SECURITY;
-- ALTER TABLE public.hr_search_analytics DISABLE ROW LEVEL SECURITY;
--
-- -- Step 3: Restore function owner table access (for SECURITY DEFINER functions)
-- -- The function owner (typically postgres or supabase_admin) needs access.
-- -- service_role access is already granted and will remain.
-- -- Do NOT grant to PUBLIC/anon/authenticated - keep privilege revocations.
--
-- NOTE: Rollback keeps REVOKE in place. Only RLS is removed.
-- To fully revert to pre-migration state (not recommended):
-- GRANT ALL ON TABLE public.hr_search_analytics TO PUBLIC;
-- GRANT ALL ON TABLE public.hr_search_rate_limits TO PUBLIC;
-- ═══════════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════════════════════
-- END OF MIGRATION 019
-- ═══════════════════════════════════════════════════════════════════════════
