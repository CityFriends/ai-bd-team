-- Migration 022 permissions and future-policy preservation test
-- Run against a TEST database only, after 021 and 022 are applied.
-- Raises EXCEPTION on any failure. Leaves no fixtures behind (transaction rolled back).
--
-- Asserts:
--   P1  hr_approve_knowledge_page EXECUTE: service_role yes; anon, authenticated, hr_reader, PUBLIC no
--   P2  hr_approve_knowledge_page stays SECURITY DEFINER with search_path=public
--   P3  hr_retrieve_knowledge_v3 EXECUTE for hr_reader is unchanged (retrieval path intact)
--   F1  unauthorized admin cannot approve (and cannot revoke anything)
--   F2  a scheduled future approval survives two successive current approvals
--   F3  the future approval keeps its original valid_from (not reset to policy date)
--   F4  stale-hash approval is rejected and revokes nothing

BEGIN;

DO $$
DECLARE
  v_fn TEXT := 'hr_approve_knowledge_page(TEXT, UUID[], TEXT[])';
  v_secdef BOOLEAN;
  v_config TEXT[];
BEGIN
  IF NOT has_function_privilege('service_role', v_fn, 'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL P1: service_role lost EXECUTE';
  END IF;
  IF has_function_privilege('anon', v_fn, 'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL P1: anon has EXECUTE';
  END IF;
  IF has_function_privilege('authenticated', v_fn, 'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL P1: authenticated has EXECUTE';
  END IF;
  IF has_function_privilege('hr_reader', v_fn, 'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL P1: hr_reader has EXECUTE';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_proc p, aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
    WHERE p.oid = v_fn::regprocedure AND a.grantee = 0 AND a.privilege_type = 'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'FAIL P1: PUBLIC has EXECUTE';
  END IF;

  SELECT prosecdef, proconfig INTO v_secdef, v_config FROM pg_proc WHERE oid = v_fn::regprocedure;
  IF NOT v_secdef THEN RAISE EXCEPTION 'FAIL P2: not SECURITY DEFINER'; END IF;
  IF v_config IS NULL OR NOT ('search_path=public' = ANY (v_config)) THEN
    RAISE EXCEPTION 'FAIL P2: search_path not pinned to public (got %)', v_config;
  END IF;

  IF NOT has_function_privilege('hr_reader', 'hr_retrieve_knowledge_v3(TEXT, TEXT, INT, INT)', 'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL P3: hr_reader lost EXECUTE on hr_retrieve_knowledge_v3';
  END IF;

  RAISE NOTICE 'PASS P1-P3: permissions preserved';
END $$;

DO $$
DECLARE
  v_conn UUID := '11111111-1111-1111-1111-111111111111';
  v_root UUID := '22222222-2222-2222-2222-222222222222';
  v_page UUID := gen_random_uuid();
  v_future_date DATE := hr_policy_date() + 30;
  v_result JSONB;
  v_future_revoked BOOLEAN;
  v_future_valid_from DATE;
  v_active INT;
BEGIN
  INSERT INTO hr_knowledge_pages (id, connection_id, approved_root_id, notion_page_id,
    title, page_url, content_hash, sync_status, access_classification, last_verified_at)
  VALUES (v_page, v_conn, v_root, 'test-022p-' || v_page::text,
    'Test Page 022P', 'https://notion.so/test-022p', 'hash_v2', 'synced', 'employee_safe', NOW());

  INSERT INTO hr_knowledge_chunks (page_id, chunk_index, page_content_hash, content_text, content_hash)
  VALUES
    (v_page, 0, 'hash_v1', 'Version 1', 'p1'),
    (v_page, 0, 'hash_v2', 'Version 2', 'p2'),
    (v_page, 0, 'hash_v3', 'Version 3', 'p3'),
    (v_page, 0, 'hash_future', 'Future version', 'pf');

  INSERT INTO hr_page_approvals (knowledge_page_id, approved_content_hash, approved_by, valid_from)
  VALUES
    (v_page, 'hash_v1', 'UTEST12345', hr_policy_date()),
    (v_page, 'hash_future', 'UTEST12345', v_future_date);

  -- F1: unauthorized admin
  v_result := hr_approve_knowledge_page('UNOTADMIN', ARRAY[v_page], ARRAY['hash_v2']);
  IF (v_result->>'approved')::int <> 0 OR v_result->>'error' IS NULL THEN
    RAISE EXCEPTION 'FAIL F1: unauthorized approval not rejected: %', v_result;
  END IF;
  SELECT count(*) INTO v_active FROM hr_page_approvals WHERE knowledge_page_id = v_page AND revoked_at IS NULL;
  IF v_active <> 2 THEN RAISE EXCEPTION 'FAIL F1: unauthorized call changed approvals (active=%)', v_active; END IF;

  -- F4: stale hash
  v_result := hr_approve_knowledge_page('UTEST12345', ARRAY[v_page], ARRAY['hash_v3']);
  IF (v_result->>'approved')::int <> 0 THEN
    RAISE EXCEPTION 'FAIL F4: stale hash approved: %', v_result;
  END IF;
  SELECT count(*) INTO v_active FROM hr_page_approvals WHERE knowledge_page_id = v_page AND revoked_at IS NULL;
  IF v_active <> 2 THEN RAISE EXCEPTION 'FAIL F4: stale-hash call changed approvals (active=%)', v_active; END IF;

  -- F2: two successive current approvals (v2, then v3)
  v_result := hr_approve_knowledge_page('UTEST12345', ARRAY[v_page], ARRAY['hash_v2']);
  IF (v_result->>'approved')::int <> 1 THEN RAISE EXCEPTION 'FAIL F2: v2 approval: %', v_result; END IF;
  UPDATE hr_knowledge_pages SET content_hash = 'hash_v3' WHERE id = v_page;
  v_result := hr_approve_knowledge_page('UTEST12345', ARRAY[v_page], ARRAY['hash_v3']);
  IF (v_result->>'approved')::int <> 1 THEN RAISE EXCEPTION 'FAIL F2: v3 approval: %', v_result; END IF;

  SELECT revoked_at IS NOT NULL, valid_from INTO v_future_revoked, v_future_valid_from
  FROM hr_page_approvals WHERE knowledge_page_id = v_page AND approved_content_hash = 'hash_future';
  IF v_future_revoked THEN RAISE EXCEPTION 'FAIL F2 (RISK-01): future approval revoked'; END IF;
  IF v_future_valid_from <> v_future_date THEN
    RAISE EXCEPTION 'FAIL F3: future valid_from changed (% -> %)', v_future_date, v_future_valid_from;
  END IF;

  -- Exactly one current approval (v3) plus the future one
  SELECT count(*) INTO v_active FROM hr_page_approvals
   WHERE knowledge_page_id = v_page AND revoked_at IS NULL AND valid_from <= hr_policy_date();
  IF v_active <> 1 THEN RAISE EXCEPTION 'FAIL F2: expected 1 current approval, got %', v_active; END IF;

  RAISE NOTICE 'PASS F1-F4: future policy preserved; unauthorized and stale approvals rejected';
END $$;

ROLLBACK;
