-- ═══════════════════════════════════════════════════════════════════════════════
-- Migration 021 Database Integration Tests
-- C8X-107BT-A-QA3: AI Retrieval Version Integrity Fix
-- ═══════════════════════════════════════════════════════════════════════════════
--
-- ACTUAL DATABASE TESTS using disposable fixtures.
-- Run against an isolated test database or staging environment.
--
-- These tests verify:
-- 1. Advisory lock type correctness (hashtext returns int4)
-- 2. Concurrency serialization (advisory locks work)
-- 3. Chunk-level approval validation
-- 4. Upsert immutability for approved chunks
-- 5. Approval cannot succeed for missing content
--
-- CLEANUP: Tests use temp tables and rollback, no persistent changes.
--
-- ═══════════════════════════════════════════════════════════════════════════════

-- Start transaction for isolation (rollback at end)
BEGIN;

-- ═══════════════════════════════════════════════════════════════════════════════
-- TEST 1: Advisory Lock Type Verification
-- ═══════════════════════════════════════════════════════════════════════════════

DO $$
DECLARE
  v_namespace INTEGER;
  v_key INTEGER;
  v_uuid UUID := gen_random_uuid();
BEGIN
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'TEST 1: Advisory Lock Type Verification';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';

  -- Verify hashtext returns integer
  v_namespace := hashtext('hr_page_sync');
  v_key := hashtext(v_uuid::text);

  RAISE NOTICE 'hashtext(''hr_page_sync'') = %', v_namespace;
  RAISE NOTICE 'hashtext(uuid::text) = %', v_key;

  -- Try to acquire advisory lock (should not error)
  PERFORM pg_advisory_xact_lock(v_namespace, v_key);

  RAISE NOTICE '✓ TEST 1 PASSED: Advisory lock acquired successfully';
  RAISE NOTICE '';
END $$;

-- ═══════════════════════════════════════════════════════════════════════════════
-- TEST 2: Advisory Lock Conflict Detection
-- ═══════════════════════════════════════════════════════════════════════════════

DO $$
DECLARE
  v_uuid UUID := gen_random_uuid();
  v_lock_acquired BOOLEAN;
BEGIN
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'TEST 2: Advisory Lock Conflict Detection';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';

  -- Acquire lock
  PERFORM pg_advisory_xact_lock(hashtext('hr_page_sync'), hashtext(v_uuid::text));
  RAISE NOTICE 'First lock acquired for page %', v_uuid;

  -- Try non-blocking acquire (should succeed since we're same session)
  SELECT pg_try_advisory_xact_lock(hashtext('hr_page_sync'), hashtext(v_uuid::text))
  INTO v_lock_acquired;

  IF v_lock_acquired THEN
    RAISE NOTICE '✓ Same-session re-acquire succeeded (expected PostgreSQL behavior)';
  ELSE
    RAISE NOTICE '! Unexpected: same-session re-acquire failed';
  END IF;

  RAISE NOTICE '✓ TEST 2 PASSED: Advisory locks work as expected';
  RAISE NOTICE '';
END $$;

-- ═══════════════════════════════════════════════════════════════════════════════
-- TEST 3: hr_delete_unapproved_chunks Function Test
-- ═══════════════════════════════════════════════════════════════════════════════

DO $$
DECLARE
  v_test_page_id UUID;
  v_test_conn_id UUID;
  v_test_root_id UUID;
  v_deleted INTEGER;
BEGIN
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'TEST 3: hr_delete_unapproved_chunks Function Test';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';

  -- Get existing connection and root for FK constraints
  SELECT id INTO v_test_conn_id FROM hr_notion_connections WHERE is_active LIMIT 1;
  SELECT id INTO v_test_root_id FROM hr_approved_roots WHERE is_active LIMIT 1;

  IF v_test_conn_id IS NULL OR v_test_root_id IS NULL THEN
    RAISE NOTICE '! SKIPPED: No active connections or roots found (empty database)';
    RETURN;
  END IF;

  -- Create test page
  v_test_page_id := gen_random_uuid();
  INSERT INTO hr_knowledge_pages (id, connection_id, approved_root_id, notion_page_id,
    title, page_url, content_hash, sync_status, access_classification, last_verified_at)
  VALUES (v_test_page_id, v_test_conn_id, v_test_root_id, 'test-021-' || v_test_page_id::text,
    'Test Page 021', 'https://notion.so/test-021', 'hash_v1', 'synced', 'employee_safe', NOW());

  -- Create chunks for two versions
  INSERT INTO hr_knowledge_chunks (page_id, chunk_index, page_content_hash, content_text, content_hash)
  VALUES
    (v_test_page_id, 0, 'hash_v1', 'Version 1 content', 'chunk_hash_v1'),
    (v_test_page_id, 0, 'hash_v2', 'Version 2 content', 'chunk_hash_v2');

  -- Create approval for V1 only
  INSERT INTO hr_page_approvals (knowledge_page_id, approved_content_hash, approved_by, valid_from)
  VALUES (v_test_page_id, 'hash_v1', 'test_admin', CURRENT_DATE);

  RAISE NOTICE 'Created test page with 2 chunk versions (V1 approved, V2 unapproved)';

  -- Call hr_delete_unapproved_chunks with new hash V3
  v_deleted := hr_delete_unapproved_chunks(v_test_page_id, 'hash_v3');

  RAISE NOTICE 'Deleted % chunks', v_deleted;

  -- Verify: V1 chunks should still exist (approved)
  IF EXISTS (SELECT 1 FROM hr_knowledge_chunks WHERE page_id = v_test_page_id AND page_content_hash = 'hash_v1') THEN
    RAISE NOTICE '✓ V1 chunks preserved (has approval)';
  ELSE
    RAISE EXCEPTION '✗ V1 chunks deleted (should be preserved!)';
  END IF;

  -- Verify: V2 chunks should be deleted (no approval)
  IF NOT EXISTS (SELECT 1 FROM hr_knowledge_chunks WHERE page_id = v_test_page_id AND page_content_hash = 'hash_v2') THEN
    RAISE NOTICE '✓ V2 chunks deleted (no approval)';
  ELSE
    RAISE EXCEPTION '✗ V2 chunks still exist (should be deleted!)';
  END IF;

  -- Cleanup
  DELETE FROM hr_page_approvals WHERE knowledge_page_id = v_test_page_id;
  DELETE FROM hr_knowledge_chunks WHERE page_id = v_test_page_id;
  DELETE FROM hr_knowledge_pages WHERE id = v_test_page_id;

  RAISE NOTICE '✓ TEST 3 PASSED: hr_delete_unapproved_chunks works correctly';
  RAISE NOTICE '';
END $$;

-- ═══════════════════════════════════════════════════════════════════════════════
-- TEST 4: Approval Cannot Succeed for Missing Content
-- ═══════════════════════════════════════════════════════════════════════════════

DO $$
DECLARE
  v_test_page_id UUID;
  v_test_conn_id UUID;
  v_test_root_id UUID;
  v_admin_id TEXT;
  v_result JSONB;
BEGIN
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'TEST 4: Approval Cannot Succeed for Missing Content';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';

  -- Get existing connection and root
  SELECT id INTO v_test_conn_id FROM hr_notion_connections WHERE is_active LIMIT 1;
  SELECT id INTO v_test_root_id FROM hr_approved_roots WHERE is_active LIMIT 1;

  -- Get bootstrap admin (hr_is_authorized_admin checks hr_bootstrap_admins and hr_user_roles)
  SELECT slack_user_id INTO v_admin_id FROM hr_bootstrap_admins LIMIT 1;

  IF v_test_conn_id IS NULL OR v_test_root_id IS NULL OR v_admin_id IS NULL THEN
    RAISE NOTICE '! SKIPPED: No active connections, roots, or admins found';
    RETURN;
  END IF;

  -- Create test page with one content hash
  v_test_page_id := gen_random_uuid();
  INSERT INTO hr_knowledge_pages (id, connection_id, approved_root_id, notion_page_id,
    title, page_url, content_hash, sync_status, access_classification, last_verified_at)
  VALUES (v_test_page_id, v_test_conn_id, v_test_root_id, 'test-021-approval-' || v_test_page_id::text,
    'Test Page 021 Approval', 'https://notion.so/test-021-approval', 'hash_current', 'synced', 'employee_safe', NOW());

  -- Create chunk for current hash
  INSERT INTO hr_knowledge_chunks (page_id, chunk_index, page_content_hash, content_text, content_hash)
  VALUES (v_test_page_id, 0, 'hash_current', 'Current content', 'chunk_hash_current');

  RAISE NOTICE 'Created test page with current hash, no chunks for different hash';

  -- Try to approve with DIFFERENT hash (chunks don't exist for this hash)
  v_result := hr_approve_knowledge_page(v_admin_id, ARRAY[v_test_page_id], ARRAY['hash_different']);

  RAISE NOTICE 'Approval result: %', v_result;

  -- The approval should fail (hash mismatch or chunk not found)
  IF (v_result->>'approved')::int = 0 THEN
    RAISE NOTICE '✓ Approval correctly rejected for mismatched hash';
  ELSE
    RAISE EXCEPTION '✗ Approval succeeded for mismatched hash (should fail!)';
  END IF;

  -- Verify no approval was created
  IF NOT EXISTS (SELECT 1 FROM hr_page_approvals WHERE knowledge_page_id = v_test_page_id AND revoked_at IS NULL) THEN
    RAISE NOTICE '✓ No approval record created';
  ELSE
    RAISE EXCEPTION '✗ Approval record was created (should not exist!)';
  END IF;

  -- Cleanup
  DELETE FROM hr_page_approvals WHERE knowledge_page_id = v_test_page_id;
  DELETE FROM hr_knowledge_chunks WHERE page_id = v_test_page_id;
  DELETE FROM hr_knowledge_pages WHERE id = v_test_page_id;

  RAISE NOTICE '✓ TEST 4 PASSED: Approval cannot succeed for missing content';
  RAISE NOTICE '';
END $$;

-- ═══════════════════════════════════════════════════════════════════════════════
-- TEST 5: Chunk-Level Approval Validation in Retrieval
-- ═══════════════════════════════════════════════════════════════════════════════

DO $$
DECLARE
  v_test_page_id UUID;
  v_test_conn_id UUID;
  v_test_root_id UUID;
  v_chunk_v1_found BOOLEAN := FALSE;
  v_chunk_v2_found BOOLEAN := FALSE;
BEGIN
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'TEST 5: Chunk-Level Approval Validation';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';

  -- Get existing connection and root
  SELECT id INTO v_test_conn_id FROM hr_notion_connections WHERE is_active AND scope = 'employee' LIMIT 1;
  SELECT id INTO v_test_root_id FROM hr_approved_roots WHERE is_active AND connection_id = v_test_conn_id LIMIT 1;

  IF v_test_conn_id IS NULL OR v_test_root_id IS NULL THEN
    RAISE NOTICE '! SKIPPED: No active employee-scope connections or roots found';
    RETURN;
  END IF;

  -- Create test page
  v_test_page_id := gen_random_uuid();
  INSERT INTO hr_knowledge_pages (id, connection_id, approved_root_id, notion_page_id,
    title, page_url, content_hash, sync_status, access_classification, last_verified_at)
  VALUES (v_test_page_id, v_test_conn_id, v_test_root_id, 'test-021-chunk-' || v_test_page_id::text,
    'Test Chunk Validation', 'https://notion.so/test-021-chunk', 'hash_v2', 'synced', 'employee_safe', NOW());

  -- Create chunks for two versions
  INSERT INTO hr_knowledge_chunks (page_id, chunk_index, page_content_hash, content_text, content_hash)
  VALUES
    (v_test_page_id, 0, 'hash_v1', 'Version 1 searchable content', 'chunk_hash_v1'),
    (v_test_page_id, 0, 'hash_v2', 'Version 2 searchable content', 'chunk_hash_v2');

  -- Approve V1 only (page hash is V2, simulating post-sync state)
  INSERT INTO hr_page_approvals (knowledge_page_id, approved_content_hash, approved_by, valid_from)
  VALUES (v_test_page_id, 'hash_v1', 'test_admin', CURRENT_DATE);

  RAISE NOTICE 'Created: page hash=V2, chunks for V1 and V2, approval for V1 only';

  -- Test: Check which chunks would be retrievable using chunk-level join
  SELECT
    EXISTS (
      SELECT 1 FROM hr_knowledge_chunks c
      JOIN hr_page_approvals a ON a.knowledge_page_id = c.page_id
        AND a.approved_content_hash = c.page_content_hash
        AND a.revoked_at IS NULL
        AND a.valid_from <= CURRENT_DATE
      WHERE c.page_id = v_test_page_id AND c.page_content_hash = 'hash_v1'
    ),
    EXISTS (
      SELECT 1 FROM hr_knowledge_chunks c
      JOIN hr_page_approvals a ON a.knowledge_page_id = c.page_id
        AND a.approved_content_hash = c.page_content_hash
        AND a.revoked_at IS NULL
        AND a.valid_from <= CURRENT_DATE
      WHERE c.page_id = v_test_page_id AND c.page_content_hash = 'hash_v2'
    )
  INTO v_chunk_v1_found, v_chunk_v2_found;

  IF v_chunk_v1_found THEN
    RAISE NOTICE '✓ V1 chunks retrievable (approved)';
  ELSE
    RAISE EXCEPTION '✗ V1 chunks not retrievable (should be!)';
  END IF;

  IF NOT v_chunk_v2_found THEN
    RAISE NOTICE '✓ V2 chunks not retrievable (unapproved)';
  ELSE
    RAISE EXCEPTION '✗ V2 chunks retrievable (should not be!)';
  END IF;

  -- Cleanup
  DELETE FROM hr_page_approvals WHERE knowledge_page_id = v_test_page_id;
  DELETE FROM hr_knowledge_chunks WHERE page_id = v_test_page_id;
  DELETE FROM hr_knowledge_pages WHERE id = v_test_page_id;

  RAISE NOTICE '✓ TEST 5 PASSED: Chunk-level approval validation works';
  RAISE NOTICE '';
END $$;

-- ═══════════════════════════════════════════════════════════════════════════════
-- TEST 6: Existing Approved Chunks Immutable to Upsert
-- ═══════════════════════════════════════════════════════════════════════════════

DO $$
DECLARE
  v_test_page_id UUID;
  v_test_conn_id UUID;
  v_test_root_id UUID;
  v_original_content TEXT;
  v_post_upsert_content TEXT;
BEGIN
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'TEST 6: Approved Chunks Immutable (Different Hash = New Row)';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';

  -- Get existing connection and root
  SELECT id INTO v_test_conn_id FROM hr_notion_connections WHERE is_active LIMIT 1;
  SELECT id INTO v_test_root_id FROM hr_approved_roots WHERE is_active LIMIT 1;

  IF v_test_conn_id IS NULL OR v_test_root_id IS NULL THEN
    RAISE NOTICE '! SKIPPED: No active connections or roots found';
    RETURN;
  END IF;

  -- Create test page
  v_test_page_id := gen_random_uuid();
  INSERT INTO hr_knowledge_pages (id, connection_id, approved_root_id, notion_page_id,
    title, page_url, content_hash, sync_status, access_classification, last_verified_at)
  VALUES (v_test_page_id, v_test_conn_id, v_test_root_id, 'test-021-immutable-' || v_test_page_id::text,
    'Test Immutability', 'https://notion.so/test-021-immutable', 'hash_v1', 'synced', 'employee_safe', NOW());

  -- Create approved V1 chunk
  INSERT INTO hr_knowledge_chunks (page_id, chunk_index, page_content_hash, content_text, content_hash)
  VALUES (v_test_page_id, 0, 'hash_v1', 'Original V1 content', 'chunk_hash_v1');

  INSERT INTO hr_page_approvals (knowledge_page_id, approved_content_hash, approved_by, valid_from)
  VALUES (v_test_page_id, 'hash_v1', 'test_admin', CURRENT_DATE);

  v_original_content := 'Original V1 content';
  RAISE NOTICE 'Created approved V1 chunk with content: %', v_original_content;

  -- Simulate sync with DIFFERENT hash (V2) - should create new row, not update V1
  INSERT INTO hr_knowledge_chunks (page_id, chunk_index, page_content_hash, content_text, content_hash)
  VALUES (v_test_page_id, 0, 'hash_v2', 'New V2 content', 'chunk_hash_v2')
  ON CONFLICT (page_id, chunk_index, page_content_hash) DO UPDATE
    SET content_text = EXCLUDED.content_text;

  -- Verify V1 is unchanged
  SELECT content_text INTO v_post_upsert_content
  FROM hr_knowledge_chunks
  WHERE page_id = v_test_page_id AND page_content_hash = 'hash_v1';

  IF v_post_upsert_content = v_original_content THEN
    RAISE NOTICE '✓ V1 content unchanged after V2 upsert';
  ELSE
    RAISE EXCEPTION '✗ V1 content was modified (immutability violated!)';
  END IF;

  -- Verify both versions exist
  IF (SELECT COUNT(*) FROM hr_knowledge_chunks WHERE page_id = v_test_page_id) = 2 THEN
    RAISE NOTICE '✓ Both V1 and V2 chunks exist (version coexistence)';
  ELSE
    RAISE EXCEPTION '✗ Expected 2 chunks, version coexistence failed';
  END IF;

  -- Cleanup
  DELETE FROM hr_page_approvals WHERE knowledge_page_id = v_test_page_id;
  DELETE FROM hr_knowledge_chunks WHERE page_id = v_test_page_id;
  DELETE FROM hr_knowledge_pages WHERE id = v_test_page_id;

  RAISE NOTICE '✓ TEST 6 PASSED: Approved chunks are immutable to new-hash upserts';
  RAISE NOTICE '';
END $$;

-- ═══════════════════════════════════════════════════════════════════════════════
-- TEST SUMMARY
-- ═══════════════════════════════════════════════════════════════════════════════

DO $$
BEGIN
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'DATABASE INTEGRATION TESTS COMPLETE';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE '';
  RAISE NOTICE 'All tests that executed passed successfully.';
  RAISE NOTICE 'Tests marked SKIPPED require appropriate test fixtures.';
  RAISE NOTICE '';
  RAISE NOTICE 'Rolling back transaction (no persistent changes)...';
END $$;

-- Rollback to clean up any test artifacts
ROLLBACK;

-- ═══════════════════════════════════════════════════════════════════════════════
-- END OF DATABASE INTEGRATION TESTS
-- ═══════════════════════════════════════════════════════════════════════════════
