-- ═══════════════════════════════════════════════════════════════════════════════
-- Migration 021 Concurrency Demonstration
-- C8X-107BT-A-QA3: AI Retrieval Version Integrity Fix
-- ═══════════════════════════════════════════════════════════════════════════════
--
-- This script demonstrates concurrency safety using two PostgreSQL connections.
-- RUN THIS IN TWO SEPARATE psql SESSIONS to verify advisory locking works.
--
-- SETUP: Run once in either session before testing
-- TEST:  Run in two sessions simultaneously to see locking behavior
--
-- ═══════════════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════════════════════════
-- SETUP (run once before testing)
-- ═══════════════════════════════════════════════════════════════════════════════

-- Create test page and chunks for concurrency testing
-- DO $$
-- DECLARE
--   v_test_page_id UUID := 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';
--   v_conn_id UUID;
--   v_root_id UUID;
-- BEGIN
--   -- Get first active connection
--   SELECT id INTO v_conn_id FROM hr_notion_connections WHERE is_active LIMIT 1;
--   SELECT id INTO v_root_id FROM hr_approved_roots WHERE is_active LIMIT 1;
--
--   -- Create test page if not exists
--   INSERT INTO hr_knowledge_pages (id, connection_id, approved_root_id, notion_page_id,
--     title, page_url, content_hash, sync_status, access_classification)
--   VALUES (v_test_page_id, v_conn_id, v_root_id, 'test-concurrency-page',
--     'Concurrency Test Page', 'https://notion.so/test', 'hash_v1', 'synced', 'employee_safe')
--   ON CONFLICT (id) DO UPDATE SET content_hash = 'hash_v1';
--
--   -- Create test chunk
--   INSERT INTO hr_knowledge_chunks (page_id, chunk_index, content_text, page_content_hash)
--   VALUES (v_test_page_id, 0, 'Test concurrency content', 'hash_v1')
--   ON CONFLICT (page_id, chunk_index, page_content_hash) DO NOTHING;
--
--   RAISE NOTICE 'Test page created: %', v_test_page_id;
-- END $$;

-- ═══════════════════════════════════════════════════════════════════════════════
-- SESSION 1: SYNC OPERATION (Simulates sync engine deleting unapproved chunks)
-- ═══════════════════════════════════════════════════════════════════════════════
-- Run these commands in Session 1:

-- Step 1.1: Start transaction
-- BEGIN;

-- Step 1.2: Call hr_delete_unapproved_chunks (this acquires the advisory lock)
-- This will BLOCK if Session 2 is holding the lock
-- SELECT hr_delete_unapproved_chunks(
--   'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'::UUID,
--   'hash_v2'  -- New hash being synced
-- );

-- Step 1.3: Show lock status
-- SELECT pg_advisory_xact_lock_status();  -- (not a real function, see below)

-- Step 1.4: Commit to release lock
-- COMMIT;

-- ═══════════════════════════════════════════════════════════════════════════════
-- SESSION 2: APPROVAL OPERATION (Simulates approval workflow)
-- ═══════════════════════════════════════════════════════════════════════════════
-- Run these commands in Session 2 WHILE Session 1 is holding the lock:

-- Step 2.1: Start transaction
-- BEGIN;

-- Step 2.2: Try to acquire the same lock (this will BLOCK until Session 1 commits)
-- SELECT hr_acquire_page_sync_lock('aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'::UUID);

-- Step 2.3: If we get here, we have exclusive access to this page
-- INSERT INTO hr_page_approvals (...)
-- VALUES (...);

-- Step 2.4: Commit to release lock
-- COMMIT;

-- ═══════════════════════════════════════════════════════════════════════════════
-- VERIFICATION QUERIES
-- ═══════════════════════════════════════════════════════════════════════════════

-- Check active advisory locks (run from any session)
SELECT 'ACTIVE ADVISORY LOCKS' as section;
SELECT
  pid,
  classid,
  objid,
  mode,
  granted
FROM pg_locks
WHERE locktype = 'advisory';

-- Check which backends are waiting on locks
SELECT 'WAITING BACKENDS' as section;
SELECT
  blocked.pid AS blocked_pid,
  blocked.query AS blocked_query,
  blocking.pid AS blocking_pid,
  blocking.query AS blocking_query
FROM pg_stat_activity blocked
JOIN pg_locks blocked_locks ON blocked.pid = blocked_locks.pid
JOIN pg_locks blocking_locks ON
  blocked_locks.locktype = blocking_locks.locktype AND
  blocked_locks.classid = blocking_locks.classid AND
  blocked_locks.objid = blocking_locks.objid AND
  blocked_locks.pid != blocking_locks.pid
JOIN pg_stat_activity blocking ON blocking.pid = blocking_locks.pid
WHERE NOT blocked_locks.granted;

-- ═══════════════════════════════════════════════════════════════════════════════
-- AUTOMATED CONCURRENCY TEST (run as single connection with pg_background)
-- ═══════════════════════════════════════════════════════════════════════════════
-- Note: This requires pg_background extension which may not be available.
-- For manual testing, use two psql sessions as described above.

-- ═══════════════════════════════════════════════════════════════════════════════
-- DETAILED LOCKING BEHAVIOR EXPLANATION
-- ═══════════════════════════════════════════════════════════════════════════════
--
-- Lock namespace: hashtext('hr_page_sync') = consistent int4 for all page locks
-- Lock key: hashtext(page_id::text) = unique int8 per page
--
-- Timeline when both operations run concurrently:
--
--   T0: Sync starts transaction, calls hr_delete_unapproved_chunks
--   T1: Sync acquires advisory lock for page X
--   T2: Approval starts transaction, calls hr_acquire_page_sync_lock
--   T3: Approval BLOCKS waiting for Sync's lock
--   T4: Sync queries approvals (sees none for new hash)
--   T5: Sync deletes chunks without approval
--   T6: Sync commits, releasing lock
--   T7: Approval acquires lock (finally unblocked)
--   T8: Approval inserts new approval row
--   T9: Approval commits, releasing lock
--
-- Result: Sync deletion saw no approval because it ran BEFORE approval committed.
--         This is correct behavior - the approval wasn't there yet.
--
-- Alternative timeline (Approval first):
--
--   T0: Approval starts transaction, calls hr_acquire_page_sync_lock
--   T1: Approval acquires advisory lock for page X
--   T2: Sync starts transaction, calls hr_delete_unapproved_chunks
--   T3: Sync BLOCKS waiting for Approval's lock
--   T4: Approval inserts new approval row
--   T5: Approval commits, releasing lock
--   T6: Sync acquires lock (finally unblocked)
--   T7: Sync queries approvals (sees new approval!)
--   T8: Sync deletes only chunks WITHOUT approval
--   T9: Sync commits, releasing lock
--
-- Result: Sync deletion saw the approval because it ran AFTER approval committed.
--         Approved chunks are preserved.
--
-- KEY GUARANTEE:
-- The advisory lock ensures that sync and approval operations on the SAME PAGE
-- are serialized. One completes before the other starts its critical section.
--
-- ═══════════════════════════════════════════════════════════════════════════════
-- MANUAL TESTING STEPS
-- ═══════════════════════════════════════════════════════════════════════════════
--
-- 1. Open two psql sessions to the same database
--
-- 2. In Session 1, run:
--    BEGIN;
--    SELECT hr_acquire_page_sync_lock('aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'::UUID);
--    -- Don't commit yet!
--
-- 3. In Session 2, run:
--    BEGIN;
--    SELECT hr_acquire_page_sync_lock('aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'::UUID);
--    -- This will BLOCK (hang) waiting for Session 1
--
-- 4. In a third session (or the original), verify the lock:
--    SELECT * FROM pg_locks WHERE locktype = 'advisory';
--    -- You should see one lock granted=true (Session 1) and one granted=false (Session 2)
--
-- 5. In Session 1, run:
--    COMMIT;
--    -- Session 2 will immediately unblock and proceed
--
-- 6. In Session 2, run:
--    COMMIT;
--    -- Test complete
--
-- ═══════════════════════════════════════════════════════════════════════════════
-- END OF CONCURRENCY DEMONSTRATION
-- ═══════════════════════════════════════════════════════════════════════════════
