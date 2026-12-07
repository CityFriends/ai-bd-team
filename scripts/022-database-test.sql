-- Migration 022 database test (RISK-01)
-- Run against a TEST database only, after 021 and 022 are applied.
-- Asserts: approving a new current version revokes the prior current approval
-- but PRESERVES a scheduled future approval. Raises EXCEPTION on failure.
-- Leaves no fixtures behind (transaction rolled back).

BEGIN;

DO $$
DECLARE
  v_conn UUID := '11111111-1111-1111-1111-111111111111';
  v_root UUID := '22222222-2222-2222-2222-222222222222';
  v_page UUID := gen_random_uuid();
  v_result JSONB;
  v_current_revoked BOOLEAN;
  v_future_revoked BOOLEAN;
  v_new_active BOOLEAN;
BEGIN
  INSERT INTO hr_knowledge_pages (id, connection_id, approved_root_id, notion_page_id,
    title, page_url, content_hash, sync_status, access_classification, last_verified_at)
  VALUES (v_page, v_conn, v_root, 'test-022-' || v_page::text,
    'Test Page 022', 'https://notion.so/test-022', 'hash_v2', 'synced', 'employee_safe', NOW());

  INSERT INTO hr_knowledge_chunks (page_id, chunk_index, page_content_hash, content_text, content_hash)
  VALUES
    (v_page, 0, 'hash_v1', 'Version 1 (current)', 'c1'),
    (v_page, 0, 'hash_v2', 'Version 2 (new current)', 'c2'),
    (v_page, 0, 'hash_future', 'Future version', 'cf');

  INSERT INTO hr_page_approvals (knowledge_page_id, approved_content_hash, approved_by, valid_from)
  VALUES
    (v_page, 'hash_v1', 'UTEST12345', hr_policy_date()),
    (v_page, 'hash_future', 'UTEST12345', hr_policy_date() + 30);

  v_result := hr_approve_knowledge_page('UTEST12345', ARRAY[v_page], ARRAY['hash_v2']);
  IF (v_result->>'approved')::int <> 1 THEN
    RAISE EXCEPTION 'FAIL: expected 1 approval, got %', v_result;
  END IF;

  SELECT revoked_at IS NOT NULL INTO v_current_revoked FROM hr_page_approvals
   WHERE knowledge_page_id = v_page AND approved_content_hash = 'hash_v1';
  SELECT revoked_at IS NOT NULL INTO v_future_revoked FROM hr_page_approvals
   WHERE knowledge_page_id = v_page AND approved_content_hash = 'hash_future';
  SELECT revoked_at IS NULL INTO v_new_active FROM hr_page_approvals
   WHERE knowledge_page_id = v_page AND approved_content_hash = 'hash_v2';

  IF NOT v_current_revoked THEN RAISE EXCEPTION 'FAIL: prior current approval not revoked'; END IF;
  IF NOT v_new_active THEN RAISE EXCEPTION 'FAIL: new approval not active'; END IF;
  IF v_future_revoked THEN RAISE EXCEPTION 'FAIL (RISK-01): scheduled future approval was revoked'; END IF;

  RAISE NOTICE 'PASS: 022 preserves scheduled future approval; prior current revoked; new current active';
END $$;

ROLLBACK;
