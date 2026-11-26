-- ═══════════════════════════════════════════════════════════════════════════
-- Migration 020: RLS and Privilege Hardening for Publication Lifecycle Tables
-- ═══════════════════════════════════════════════════════════════════════════
--
-- C8X-107BT-A Security Hardening (follow-up to 019)
-- Target: HR Supabase project vzrlnshdxrupukzhfllf
--
-- Addresses: Tables from migration 011 have REVOKE/GRANT statements but no RLS.
-- Migration 011 revoked privileges from anon/authenticated. This migration:
--   1. Verifies existing REVOKE is in place
--   2. Adds explicit REVOKE for PUBLIC and hr_reader (defense-in-depth)
--   3. Enables RLS with deny policies
--
-- Tables and sensitivity:
--   - hr_compensation_batches (MEDIUM - batch metadata, compensation references)
--   - hr_compensation_batch_entries (MEDIUM - page references, compensation data)
--   - hr_publication_queue (LOW - review workflow state)
--   - hr_notification_outbox (LOW - delivery tracking)
--   - hr_sync_leases (LOW - coordination state)
--
-- Security model:
--   - service_role: Full access (for HR backend operations)
--   - anon: No access (REVOKE from 011 + RLS deny)
--   - authenticated: No access (REVOKE from 011 + RLS deny)
--   - hr_reader: No access (not needed for publication workflow)
--   - PUBLIC: No access (explicit REVOKE)
--
-- Note on service_role and RLS:
--   service_role bypasses RLS unless FORCE ROW LEVEL SECURITY is set.
--   We do NOT use FORCE RLS because service_role needs maintenance access.
--   The primary protection is REVOKE/GRANT; RLS provides defense-in-depth.
--
-- ═══════════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════════════════════
-- PREFLIGHT: Verify tables exist
-- ═══════════════════════════════════════════════════════════════════════════

DO $$
DECLARE
  v_tables text[] := ARRAY[
    'hr_compensation_batches',
    'hr_compensation_batch_entries',
    'hr_publication_queue',
    'hr_notification_outbox',
    'hr_sync_leases'
  ];
  v_table text;
  v_exists boolean;
BEGIN
  RAISE NOTICE 'PREFLIGHT: Checking table existence...';

  FOREACH v_table IN ARRAY v_tables LOOP
    SELECT EXISTS (
      SELECT 1 FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE n.nspname = 'public' AND c.relname = v_table
    ) INTO v_exists;

    IF NOT v_exists THEN
      RAISE EXCEPTION 'PREFLIGHT FAILED: public.% does not exist', v_table;
    END IF;
  END LOOP;

  RAISE NOTICE 'PREFLIGHT: All 5 target tables exist';
END $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 1: Verify and reinforce privilege revocations
-- ═══════════════════════════════════════════════════════════════════════════
-- Migration 011 should have revoked from anon/authenticated.
-- We add explicit REVOKE from PUBLIC and hr_reader for completeness.

-- hr_compensation_batches
REVOKE ALL ON TABLE public.hr_compensation_batches FROM PUBLIC;
REVOKE ALL ON TABLE public.hr_compensation_batches FROM anon;
REVOKE ALL ON TABLE public.hr_compensation_batches FROM authenticated;
REVOKE ALL ON TABLE public.hr_compensation_batches FROM hr_reader;

-- hr_compensation_batch_entries
REVOKE ALL ON TABLE public.hr_compensation_batch_entries FROM PUBLIC;
REVOKE ALL ON TABLE public.hr_compensation_batch_entries FROM anon;
REVOKE ALL ON TABLE public.hr_compensation_batch_entries FROM authenticated;
REVOKE ALL ON TABLE public.hr_compensation_batch_entries FROM hr_reader;

-- hr_publication_queue
REVOKE ALL ON TABLE public.hr_publication_queue FROM PUBLIC;
REVOKE ALL ON TABLE public.hr_publication_queue FROM anon;
REVOKE ALL ON TABLE public.hr_publication_queue FROM authenticated;
REVOKE ALL ON TABLE public.hr_publication_queue FROM hr_reader;

-- hr_notification_outbox
REVOKE ALL ON TABLE public.hr_notification_outbox FROM PUBLIC;
REVOKE ALL ON TABLE public.hr_notification_outbox FROM anon;
REVOKE ALL ON TABLE public.hr_notification_outbox FROM authenticated;
REVOKE ALL ON TABLE public.hr_notification_outbox FROM hr_reader;

-- hr_sync_leases
REVOKE ALL ON TABLE public.hr_sync_leases FROM PUBLIC;
REVOKE ALL ON TABLE public.hr_sync_leases FROM anon;
REVOKE ALL ON TABLE public.hr_sync_leases FROM authenticated;
REVOKE ALL ON TABLE public.hr_sync_leases FROM hr_reader;

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 2: Ensure service_role has full access
-- ═══════════════════════════════════════════════════════════════════════════

GRANT ALL ON TABLE public.hr_compensation_batches TO service_role;
GRANT ALL ON TABLE public.hr_compensation_batch_entries TO service_role;
GRANT ALL ON TABLE public.hr_publication_queue TO service_role;
GRANT ALL ON TABLE public.hr_notification_outbox TO service_role;
GRANT ALL ON TABLE public.hr_sync_leases TO service_role;

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 3: Enable Row Level Security
-- ═══════════════════════════════════════════════════════════════════════════

ALTER TABLE public.hr_compensation_batches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_compensation_batch_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_publication_queue ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_notification_outbox ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hr_sync_leases ENABLE ROW LEVEL SECURITY;

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 4: Create RLS policies (idempotent with DROP IF EXISTS)
-- ═══════════════════════════════════════════════════════════════════════════

-- Drop existing policies if re-running
DROP POLICY IF EXISTS "hr_service_compensation_batches" ON public.hr_compensation_batches;
DROP POLICY IF EXISTS "hr_deny_anon_compensation_batches" ON public.hr_compensation_batches;
DROP POLICY IF EXISTS "hr_deny_auth_compensation_batches" ON public.hr_compensation_batches;

DROP POLICY IF EXISTS "hr_service_compensation_entries" ON public.hr_compensation_batch_entries;
DROP POLICY IF EXISTS "hr_deny_anon_compensation_entries" ON public.hr_compensation_batch_entries;
DROP POLICY IF EXISTS "hr_deny_auth_compensation_entries" ON public.hr_compensation_batch_entries;

DROP POLICY IF EXISTS "hr_service_publication_queue" ON public.hr_publication_queue;
DROP POLICY IF EXISTS "hr_deny_anon_publication_queue" ON public.hr_publication_queue;
DROP POLICY IF EXISTS "hr_deny_auth_publication_queue" ON public.hr_publication_queue;

DROP POLICY IF EXISTS "hr_service_notification_outbox" ON public.hr_notification_outbox;
DROP POLICY IF EXISTS "hr_deny_anon_notification_outbox" ON public.hr_notification_outbox;
DROP POLICY IF EXISTS "hr_deny_auth_notification_outbox" ON public.hr_notification_outbox;

DROP POLICY IF EXISTS "hr_service_sync_leases" ON public.hr_sync_leases;
DROP POLICY IF EXISTS "hr_deny_anon_sync_leases" ON public.hr_sync_leases;
DROP POLICY IF EXISTS "hr_deny_auth_sync_leases" ON public.hr_sync_leases;

-- service_role: Full access (documents intent; service_role bypasses RLS by default)
CREATE POLICY "hr_service_compensation_batches" ON public.hr_compensation_batches
  FOR ALL TO service_role USING (true) WITH CHECK (true);

CREATE POLICY "hr_service_compensation_entries" ON public.hr_compensation_batch_entries
  FOR ALL TO service_role USING (true) WITH CHECK (true);

CREATE POLICY "hr_service_publication_queue" ON public.hr_publication_queue
  FOR ALL TO service_role USING (true) WITH CHECK (true);

CREATE POLICY "hr_service_notification_outbox" ON public.hr_notification_outbox
  FOR ALL TO service_role USING (true) WITH CHECK (true);

CREATE POLICY "hr_service_sync_leases" ON public.hr_sync_leases
  FOR ALL TO service_role USING (true) WITH CHECK (true);

-- anon: Explicit deny (defense-in-depth, supplements REVOKE)
CREATE POLICY "hr_deny_anon_compensation_batches" ON public.hr_compensation_batches
  FOR ALL TO anon USING (false);

CREATE POLICY "hr_deny_anon_compensation_entries" ON public.hr_compensation_batch_entries
  FOR ALL TO anon USING (false);

CREATE POLICY "hr_deny_anon_publication_queue" ON public.hr_publication_queue
  FOR ALL TO anon USING (false);

CREATE POLICY "hr_deny_anon_notification_outbox" ON public.hr_notification_outbox
  FOR ALL TO anon USING (false);

CREATE POLICY "hr_deny_anon_sync_leases" ON public.hr_sync_leases
  FOR ALL TO anon USING (false);

-- authenticated: Explicit deny (defense-in-depth, supplements REVOKE)
CREATE POLICY "hr_deny_auth_compensation_batches" ON public.hr_compensation_batches
  FOR ALL TO authenticated USING (false);

CREATE POLICY "hr_deny_auth_compensation_entries" ON public.hr_compensation_batch_entries
  FOR ALL TO authenticated USING (false);

CREATE POLICY "hr_deny_auth_publication_queue" ON public.hr_publication_queue
  FOR ALL TO authenticated USING (false);

CREATE POLICY "hr_deny_auth_notification_outbox" ON public.hr_notification_outbox
  FOR ALL TO authenticated USING (false);

CREATE POLICY "hr_deny_auth_sync_leases" ON public.hr_sync_leases
  FOR ALL TO authenticated USING (false);

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 5: Comprehensive verification
-- ═══════════════════════════════════════════════════════════════════════════

DO $$
DECLARE
  v_tables text[] := ARRAY[
    'hr_compensation_batches',
    'hr_compensation_batch_entries',
    'hr_publication_queue',
    'hr_notification_outbox',
    'hr_sync_leases'
  ];
  v_table text;
  v_rls_enabled boolean;
  v_policy_count integer;
  v_anon_select boolean;
  v_auth_select boolean;
  v_all_passed boolean := true;
BEGIN
  RAISE NOTICE '';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'MIGRATION 020 VERIFICATION';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';

  FOREACH v_table IN ARRAY v_tables LOOP
    -- Check RLS status
    SELECT c.relrowsecurity INTO v_rls_enabled
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = v_table;

    -- Count policies
    SELECT COUNT(*) INTO v_policy_count
    FROM pg_policy pol
    JOIN pg_class c ON c.oid = pol.polrelid
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = v_table;

    -- Check privilege revocation
    EXECUTE format('SELECT has_table_privilege(''anon'', ''public.%I'', ''SELECT'')', v_table)
      INTO v_anon_select;
    EXECUTE format('SELECT has_table_privilege(''authenticated'', ''public.%I'', ''SELECT'')', v_table)
      INTO v_auth_select;

    -- Report results
    IF v_rls_enabled AND v_policy_count >= 3 AND NOT v_anon_select AND NOT v_auth_select THEN
      RAISE NOTICE '✅ %: RLS=ON, policies=%, anon=DENIED, auth=DENIED', v_table, v_policy_count;
    ELSE
      RAISE NOTICE '❌ %: RLS=%, policies=%, anon=%, auth=%',
        v_table,
        CASE WHEN v_rls_enabled THEN 'ON' ELSE 'OFF' END,
        v_policy_count,
        CASE WHEN v_anon_select THEN 'ALLOWED' ELSE 'DENIED' END,
        CASE WHEN v_auth_select THEN 'ALLOWED' ELSE 'DENIED' END;
      v_all_passed := false;
    END IF;
  END LOOP;

  RAISE NOTICE '═══════════════════════════════════════════════════════════════';

  IF NOT v_all_passed THEN
    RAISE EXCEPTION 'Migration 020 verification FAILED - review output above';
  END IF;

  RAISE NOTICE '✅ Migration 020 verification PASSED';
  RAISE NOTICE '';
  RAISE NOTICE 'Security summary:';
  RAISE NOTICE '  - 5 publication lifecycle tables secured';
  RAISE NOTICE '  - Privileges revoked from PUBLIC, anon, authenticated, hr_reader';
  RAISE NOTICE '  - RLS enabled with deny policies for anon/authenticated';
  RAISE NOTICE '  - Only service_role has direct table access';
END $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- ROLLBACK PLAN
-- ═══════════════════════════════════════════════════════════════════════════
-- To rollback RLS while maintaining REVOKE protections:
--
-- -- Step 1: Drop RLS policies
-- DROP POLICY IF EXISTS "hr_deny_auth_sync_leases" ON public.hr_sync_leases;
-- DROP POLICY IF EXISTS "hr_deny_auth_notification_outbox" ON public.hr_notification_outbox;
-- DROP POLICY IF EXISTS "hr_deny_auth_publication_queue" ON public.hr_publication_queue;
-- DROP POLICY IF EXISTS "hr_deny_auth_compensation_entries" ON public.hr_compensation_batch_entries;
-- DROP POLICY IF EXISTS "hr_deny_auth_compensation_batches" ON public.hr_compensation_batches;
-- DROP POLICY IF EXISTS "hr_deny_anon_sync_leases" ON public.hr_sync_leases;
-- DROP POLICY IF EXISTS "hr_deny_anon_notification_outbox" ON public.hr_notification_outbox;
-- DROP POLICY IF EXISTS "hr_deny_anon_publication_queue" ON public.hr_publication_queue;
-- DROP POLICY IF EXISTS "hr_deny_anon_compensation_entries" ON public.hr_compensation_batch_entries;
-- DROP POLICY IF EXISTS "hr_deny_anon_compensation_batches" ON public.hr_compensation_batches;
-- DROP POLICY IF EXISTS "hr_service_sync_leases" ON public.hr_sync_leases;
-- DROP POLICY IF EXISTS "hr_service_notification_outbox" ON public.hr_notification_outbox;
-- DROP POLICY IF EXISTS "hr_service_publication_queue" ON public.hr_publication_queue;
-- DROP POLICY IF EXISTS "hr_service_compensation_entries" ON public.hr_compensation_batch_entries;
-- DROP POLICY IF EXISTS "hr_service_compensation_batches" ON public.hr_compensation_batches;
--
-- -- Step 2: Disable RLS
-- ALTER TABLE public.hr_sync_leases DISABLE ROW LEVEL SECURITY;
-- ALTER TABLE public.hr_notification_outbox DISABLE ROW LEVEL SECURITY;
-- ALTER TABLE public.hr_publication_queue DISABLE ROW LEVEL SECURITY;
-- ALTER TABLE public.hr_compensation_batch_entries DISABLE ROW LEVEL SECURITY;
-- ALTER TABLE public.hr_compensation_batches DISABLE ROW LEVEL SECURITY;
--
-- NOTE: Rollback keeps REVOKE in place. Only RLS is removed.
-- Tables retain protection from migration 011 and this migration's REVOKE statements.
-- ═══════════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════════════════════
-- END OF MIGRATION 020
-- ═══════════════════════════════════════════════════════════════════════════
