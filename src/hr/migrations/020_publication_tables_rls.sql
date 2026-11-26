-- ═══════════════════════════════════════════════════════════════════════════
-- Migration 020: RLS for Publication Lifecycle Tables
-- ═══════════════════════════════════════════════════════════════════════════
--
-- C8X-107BT-A Security Hardening (follow-up to 019)
--
-- Addresses: Tables from migration 011 have REVOKE/GRANT but no RLS.
-- While REVOKE/GRANT blocks Supabase API access via anon/authenticated,
-- RLS provides defense-in-depth.
--
-- Tables:
--   - hr_compensation_batches (MEDIUM sensitivity - batch metadata)
--   - hr_compensation_batch_entries (MEDIUM sensitivity - page references)
--   - hr_publication_queue (LOW sensitivity - review workflow)
--   - hr_notification_outbox (LOW sensitivity - delivery state)
--   - hr_sync_leases (LOW sensitivity - coordination)
--
-- Security model (matches 003_hr_security.sql pattern):
--   - service_role: Full access (bypasses RLS by design)
--   - anon: No access (defense-in-depth, already REVOKEd in 011)
--   - authenticated: No access (defense-in-depth, already REVOKEd in 011)
--
-- ═══════════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 1: Enable RLS on all publication lifecycle tables
-- ═══════════════════════════════════════════════════════════════════════════

ALTER TABLE hr_compensation_batches ENABLE ROW LEVEL SECURITY;
ALTER TABLE hr_compensation_batch_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE hr_publication_queue ENABLE ROW LEVEL SECURITY;
ALTER TABLE hr_notification_outbox ENABLE ROW LEVEL SECURITY;
ALTER TABLE hr_sync_leases ENABLE ROW LEVEL SECURITY;

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 2: service_role policies (full access for HR service)
-- ═══════════════════════════════════════════════════════════════════════════

CREATE POLICY "hr_service_compensation_batches" ON hr_compensation_batches
  FOR ALL TO service_role USING (true) WITH CHECK (true);

CREATE POLICY "hr_service_compensation_entries" ON hr_compensation_batch_entries
  FOR ALL TO service_role USING (true) WITH CHECK (true);

CREATE POLICY "hr_service_publication_queue" ON hr_publication_queue
  FOR ALL TO service_role USING (true) WITH CHECK (true);

CREATE POLICY "hr_service_notification_outbox" ON hr_notification_outbox
  FOR ALL TO service_role USING (true) WITH CHECK (true);

CREATE POLICY "hr_service_sync_leases" ON hr_sync_leases
  FOR ALL TO service_role USING (true) WITH CHECK (true);

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 3: Deny anon access (defense-in-depth)
-- ═══════════════════════════════════════════════════════════════════════════

CREATE POLICY "hr_deny_anon_compensation_batches" ON hr_compensation_batches
  FOR ALL TO anon USING (false);

CREATE POLICY "hr_deny_anon_compensation_entries" ON hr_compensation_batch_entries
  FOR ALL TO anon USING (false);

CREATE POLICY "hr_deny_anon_publication_queue" ON hr_publication_queue
  FOR ALL TO anon USING (false);

CREATE POLICY "hr_deny_anon_notification_outbox" ON hr_notification_outbox
  FOR ALL TO anon USING (false);

CREATE POLICY "hr_deny_anon_sync_leases" ON hr_sync_leases
  FOR ALL TO anon USING (false);

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 4: Deny authenticated access (defense-in-depth)
-- ═══════════════════════════════════════════════════════════════════════════

CREATE POLICY "hr_deny_auth_compensation_batches" ON hr_compensation_batches
  FOR ALL TO authenticated USING (false);

CREATE POLICY "hr_deny_auth_compensation_entries" ON hr_compensation_batch_entries
  FOR ALL TO authenticated USING (false);

CREATE POLICY "hr_deny_auth_publication_queue" ON hr_publication_queue
  FOR ALL TO authenticated USING (false);

CREATE POLICY "hr_deny_auth_notification_outbox" ON hr_notification_outbox
  FOR ALL TO authenticated USING (false);

CREATE POLICY "hr_deny_auth_sync_leases" ON hr_sync_leases
  FOR ALL TO authenticated USING (false);

-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 5: Verification
-- ═══════════════════════════════════════════════════════════════════════════

DO $$
DECLARE
  v_table RECORD;
  v_all_passed boolean := true;
BEGIN
  RAISE NOTICE '';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'MIGRATION 020 VERIFICATION - RLS for Publication Tables';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';

  FOR v_table IN
    SELECT
      c.relname AS table_name,
      c.relrowsecurity AS rls_enabled,
      (SELECT COUNT(*) FROM pg_policy WHERE polrelid = c.oid) AS policy_count
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relname IN (
        'hr_compensation_batches',
        'hr_compensation_batch_entries',
        'hr_publication_queue',
        'hr_notification_outbox',
        'hr_sync_leases'
      )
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

  RAISE NOTICE '═══════════════════════════════════════════════════════════════';

  IF NOT v_all_passed THEN
    RAISE EXCEPTION 'Migration 020 verification failed';
  END IF;

  RAISE NOTICE '✅ Migration 020 verification passed';
END $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- ROLLBACK PLAN
-- ═══════════════════════════════════════════════════════════════════════════
-- To rollback this migration (if needed):
--
-- DROP POLICY IF EXISTS "hr_deny_auth_sync_leases" ON hr_sync_leases;
-- DROP POLICY IF EXISTS "hr_deny_auth_notification_outbox" ON hr_notification_outbox;
-- DROP POLICY IF EXISTS "hr_deny_auth_publication_queue" ON hr_publication_queue;
-- DROP POLICY IF EXISTS "hr_deny_auth_compensation_entries" ON hr_compensation_batch_entries;
-- DROP POLICY IF EXISTS "hr_deny_auth_compensation_batches" ON hr_compensation_batches;
-- DROP POLICY IF EXISTS "hr_deny_anon_sync_leases" ON hr_sync_leases;
-- DROP POLICY IF EXISTS "hr_deny_anon_notification_outbox" ON hr_notification_outbox;
-- DROP POLICY IF EXISTS "hr_deny_anon_publication_queue" ON hr_publication_queue;
-- DROP POLICY IF EXISTS "hr_deny_anon_compensation_entries" ON hr_compensation_batch_entries;
-- DROP POLICY IF EXISTS "hr_deny_anon_compensation_batches" ON hr_compensation_batches;
-- DROP POLICY IF EXISTS "hr_service_sync_leases" ON hr_sync_leases;
-- DROP POLICY IF EXISTS "hr_service_notification_outbox" ON hr_notification_outbox;
-- DROP POLICY IF EXISTS "hr_service_publication_queue" ON hr_publication_queue;
-- DROP POLICY IF EXISTS "hr_service_compensation_entries" ON hr_compensation_batch_entries;
-- DROP POLICY IF EXISTS "hr_service_compensation_batches" ON hr_compensation_batches;
-- ALTER TABLE hr_sync_leases DISABLE ROW LEVEL SECURITY;
-- ALTER TABLE hr_notification_outbox DISABLE ROW LEVEL SECURITY;
-- ALTER TABLE hr_publication_queue DISABLE ROW LEVEL SECURITY;
-- ALTER TABLE hr_compensation_batch_entries DISABLE ROW LEVEL SECURITY;
-- ALTER TABLE hr_compensation_batches DISABLE ROW LEVEL SECURITY;
--
-- Note: Tables will still have REVOKE/GRANT protection from migration 011.
-- ═══════════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════════════════════
-- END OF MIGRATION 020
-- ═══════════════════════════════════════════════════════════════════════════
