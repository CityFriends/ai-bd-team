-- ═══════════════════════════════════════════════════════════════════════════════
-- Migration 021 Post-Migration Verification
-- C8X-107BT-A-QA3: AI Retrieval Version Integrity Fix
-- ═══════════════════════════════════════════════════════════════════════════════
--
-- Run this AFTER applying migration 021 to verify:
-- 1. Function was updated correctly
-- 2. hr_delete_unapproved_chunks was created
-- 3. Permissions are correct
-- 4. Healthcare and PTO retrieval simulation works
--
-- READ-ONLY: No mutations
--
-- ═══════════════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════════════════════════
-- SECTION 1: FUNCTION VERIFICATION
-- ═══════════════════════════════════════════════════════════════════════════════

SELECT 'FUNCTION VERIFICATION' as section;

-- Check hr_retrieve_knowledge_v3 uses CHUNK hash (not PAGE hash)
SELECT
  'hr_retrieve_knowledge_v3' as function_name,
  CASE
    WHEN prosrc LIKE '%a.approved_content_hash = c.page_content_hash%'
    THEN '✓ CORRECT: Uses chunk.page_content_hash'
    WHEN prosrc LIKE '%a.approved_content_hash = p.content_hash%'
    THEN '✗ BUG: Still uses page.content_hash'
    ELSE '? UNKNOWN: Manual inspection needed'
  END as approval_check_method,
  CASE WHEN prosecdef THEN '✓ SECURITY DEFINER' ELSE '✗ NOT SECURITY DEFINER' END as security
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public' AND p.proname = 'hr_retrieve_knowledge_v3';

-- Check hr_delete_unapproved_chunks was created
SELECT
  'hr_delete_unapproved_chunks' as function_name,
  CASE WHEN COUNT(*) > 0 THEN '✓ EXISTS' ELSE '✗ MISSING' END as status
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public' AND p.proname = 'hr_delete_unapproved_chunks';

-- ═══════════════════════════════════════════════════════════════════════════════
-- SECTION 2: PERMISSION VERIFICATION
-- ═══════════════════════════════════════════════════════════════════════════════

SELECT 'PERMISSION VERIFICATION' as section;

-- hr_retrieve_knowledge_v3 permissions
SELECT
  'hr_retrieve_knowledge_v3' as function_name,
  'hr_reader' as role,
  CASE WHEN has_function_privilege('hr_reader', 'hr_retrieve_knowledge_v3(TEXT, TEXT, INT, INT)', 'EXECUTE')
    THEN '✓ CAN EXECUTE' ELSE '✗ CANNOT EXECUTE' END as permission;

SELECT
  'hr_retrieve_knowledge_v3' as function_name,
  'anon' as role,
  CASE WHEN has_function_privilege('anon', 'hr_retrieve_knowledge_v3(TEXT, TEXT, INT, INT)', 'EXECUTE')
    THEN '✗ CAN EXECUTE (security issue!)' ELSE '✓ CANNOT EXECUTE' END as permission;

SELECT
  'hr_retrieve_knowledge_v3' as function_name,
  'authenticated' as role,
  CASE WHEN has_function_privilege('authenticated', 'hr_retrieve_knowledge_v3(TEXT, TEXT, INT, INT)', 'EXECUTE')
    THEN '✗ CAN EXECUTE (security issue!)' ELSE '✓ CANNOT EXECUTE' END as permission;

-- hr_delete_unapproved_chunks permissions
SELECT
  'hr_delete_unapproved_chunks' as function_name,
  'service_role' as role,
  CASE WHEN has_function_privilege('service_role', 'hr_delete_unapproved_chunks(UUID, TEXT)', 'EXECUTE')
    THEN '✓ CAN EXECUTE' ELSE '✗ CANNOT EXECUTE' END as permission;

SELECT
  'hr_delete_unapproved_chunks' as function_name,
  'anon' as role,
  CASE WHEN has_function_privilege('anon', 'hr_delete_unapproved_chunks(UUID, TEXT)', 'EXECUTE')
    THEN '✗ CAN EXECUTE (security issue!)' ELSE '✓ CANNOT EXECUTE' END as permission;

-- ═══════════════════════════════════════════════════════════════════════════════
-- SECTION 3: HEALTHCARE RETRIEVAL SIMULATION
-- ═══════════════════════════════════════════════════════════════════════════════

SELECT 'HEALTHCARE RETRIEVAL SIMULATION' as section;

-- Simulate the NEW retrieval logic (chunk-level hash check)
-- This should return approved content even if page hash drifted
WITH retrieval_simulation AS (
  SELECT
    c.id AS chunk_id,
    p.title,
    c.page_content_hash,
    p.content_hash AS page_hash,
    a.approved_content_hash,
    a.valid_from,
    a.valid_until,
    SUBSTRING(c.content_text, 1, 80) || '...' AS content_preview,
    -- KEY CHECK: Does chunk hash match approval?
    c.page_content_hash = a.approved_content_hash AS chunk_matches_approval,
    -- OLD (broken) check: Does page hash match approval?
    p.content_hash = a.approved_content_hash AS page_matches_approval
  FROM hr_knowledge_chunks c
  JOIN hr_knowledge_pages p ON p.id = c.page_id
  JOIN hr_page_approvals a ON a.knowledge_page_id = c.page_id
    AND a.approved_content_hash = c.page_content_hash  -- NEW: chunk-level
    AND a.revoked_at IS NULL
    AND a.valid_from <= CURRENT_DATE
    AND (a.valid_until IS NULL OR a.valid_until >= CURRENT_DATE)
  WHERE c.content_text ILIKE '%healthcare%'
    AND p.sync_status = 'synced'
    AND NOT p.is_excluded
)
SELECT
  'Healthcare Retrieval (NEW logic)' as check_name,
  COUNT(*) as chunks_retrieved,
  CASE WHEN COUNT(*) > 0 THEN '✓ CONTENT FOUND' ELSE '✗ NO CONTENT' END as status
FROM retrieval_simulation;

-- Show details
SELECT
  title,
  chunk_matches_approval,
  page_matches_approval,
  CASE
    WHEN chunk_matches_approval AND NOT page_matches_approval
    THEN '✓ FIX WORKING: Page drifted but chunk approved'
    WHEN chunk_matches_approval AND page_matches_approval
    THEN '✓ ALIGNED: Both match'
    ELSE '? CHECK'
  END as diagnosis,
  content_preview
FROM (
  SELECT
    p.title,
    c.page_content_hash = a.approved_content_hash AS chunk_matches_approval,
    p.content_hash = a.approved_content_hash AS page_matches_approval,
    SUBSTRING(c.content_text, 1, 80) || '...' AS content_preview,
    ROW_NUMBER() OVER (PARTITION BY p.id ORDER BY c.chunk_index) as rn
  FROM hr_knowledge_chunks c
  JOIN hr_knowledge_pages p ON p.id = c.page_id
  JOIN hr_page_approvals a ON a.knowledge_page_id = c.page_id
    AND a.approved_content_hash = c.page_content_hash
    AND a.revoked_at IS NULL
    AND a.valid_from <= CURRENT_DATE
    AND (a.valid_until IS NULL OR a.valid_until >= CURRENT_DATE)
  WHERE (p.title ILIKE '%healthcare%' OR p.title ILIKE '%health benefits%')
    AND p.sync_status = 'synced'
    AND NOT p.is_excluded
) sub
WHERE rn = 1;

-- ═══════════════════════════════════════════════════════════════════════════════
-- SECTION 4: PTO RETRIEVAL SIMULATION
-- ═══════════════════════════════════════════════════════════════════════════════

SELECT 'PTO RETRIEVAL SIMULATION' as section;

-- PTO with date-aware filtering
WITH pto_retrieval AS (
  SELECT
    p.title,
    c.page_content_hash,
    a.valid_from,
    a.valid_until,
    SUBSTRING(c.content_text, 1, 80) || '...' AS content_preview,
    ROW_NUMBER() OVER (PARTITION BY p.id ORDER BY c.chunk_index) as rn
  FROM hr_knowledge_chunks c
  JOIN hr_knowledge_pages p ON p.id = c.page_id
  JOIN hr_page_approvals a ON a.knowledge_page_id = c.page_id
    AND a.approved_content_hash = c.page_content_hash  -- Chunk-level
    AND a.revoked_at IS NULL
    AND a.valid_from <= CURRENT_DATE
    AND (a.valid_until IS NULL OR a.valid_until >= CURRENT_DATE)
  WHERE (p.title ILIKE '%pto%' OR p.title ILIKE '%paid time off%')
    AND p.sync_status = 'synced'
    AND NOT p.is_excluded
)
SELECT
  'PTO Retrieval' as check_name,
  title,
  valid_from,
  valid_until,
  content_preview
FROM pto_retrieval
WHERE rn = 1;

-- Count PTO versions that would be returned
SELECT
  'PTO Version Check' as check_name,
  COUNT(*) as approved_versions_retrievable,
  CASE WHEN COUNT(*) > 0 THEN '✓ PTO CONTENT FOUND' ELSE '✗ NO PTO CONTENT' END as status
FROM (
  SELECT DISTINCT a.approved_content_hash
  FROM hr_page_approvals a
  JOIN hr_knowledge_pages p ON p.id = a.knowledge_page_id
  JOIN hr_knowledge_chunks c ON c.page_id = p.id
    AND c.page_content_hash = a.approved_content_hash
  WHERE (p.title ILIKE '%pto%' OR p.title ILIKE '%paid time off%')
    AND a.revoked_at IS NULL
    AND a.valid_from <= CURRENT_DATE
    AND (a.valid_until IS NULL OR a.valid_until >= CURRENT_DATE)
    AND p.sync_status = 'synced'
    AND NOT p.is_excluded
) sub;

-- ═══════════════════════════════════════════════════════════════════════════════
-- SECTION 5: UNAPPROVED CONTENT EXCLUSION
-- ═══════════════════════════════════════════════════════════════════════════════

SELECT 'UNAPPROVED EXCLUSION' as section;

-- Find chunks that exist but have no effective approval
SELECT
  'Unapproved Chunks' as check_name,
  p.title,
  SUBSTRING(c.page_content_hash, 1, 16) as chunk_hash,
  'NO EFFECTIVE APPROVAL' as status
FROM hr_knowledge_chunks c
JOIN hr_knowledge_pages p ON p.id = c.page_id
WHERE p.sync_status = 'synced'
  AND NOT p.is_excluded
  AND p.access_classification = 'employee_safe'
  AND NOT EXISTS (
    SELECT 1 FROM hr_page_approvals a
    WHERE a.knowledge_page_id = c.page_id
      AND a.approved_content_hash = c.page_content_hash
      AND a.revoked_at IS NULL
      AND a.valid_from <= CURRENT_DATE
      AND (a.valid_until IS NULL OR a.valid_until >= CURRENT_DATE)
  )
LIMIT 10;

-- ═══════════════════════════════════════════════════════════════════════════════
-- SECTION 6: SUMMARY
-- ═══════════════════════════════════════════════════════════════════════════════

SELECT 'MIGRATION 021 SUMMARY' as section;

SELECT
  'Function Updated' as check_item,
  CASE
    WHEN prosrc LIKE '%a.approved_content_hash = c.page_content_hash%'
    THEN '✓ PASS'
    ELSE '✗ FAIL'
  END as result
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public' AND p.proname = 'hr_retrieve_knowledge_v3';

SELECT
  'Atomic Deletion Function' as check_item,
  CASE WHEN COUNT(*) > 0 THEN '✓ PASS' ELSE '✗ FAIL' END as result
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public' AND p.proname = 'hr_delete_unapproved_chunks';

SELECT
  'Healthcare Retrievable' as check_item,
  CASE WHEN COUNT(*) > 0 THEN '✓ PASS' ELSE '✗ FAIL' END as result
FROM hr_knowledge_chunks c
JOIN hr_knowledge_pages p ON p.id = c.page_id
JOIN hr_page_approvals a ON a.knowledge_page_id = c.page_id
  AND a.approved_content_hash = c.page_content_hash
  AND a.revoked_at IS NULL
  AND a.valid_from <= CURRENT_DATE
WHERE (p.title ILIKE '%healthcare%' OR p.title ILIKE '%health benefits%')
  AND p.sync_status = 'synced';

SELECT
  'PTO Retrievable' as check_item,
  CASE WHEN COUNT(*) > 0 THEN '✓ PASS' ELSE '✗ FAIL' END as result
FROM hr_knowledge_chunks c
JOIN hr_knowledge_pages p ON p.id = c.page_id
JOIN hr_page_approvals a ON a.knowledge_page_id = c.page_id
  AND a.approved_content_hash = c.page_content_hash
  AND a.revoked_at IS NULL
  AND a.valid_from <= CURRENT_DATE
WHERE (p.title ILIKE '%pto%' OR p.title ILIKE '%paid time off%')
  AND p.sync_status = 'synced';

-- ═══════════════════════════════════════════════════════════════════════════════
-- END OF POST-MIGRATION VERIFICATION
-- ═══════════════════════════════════════════════════════════════════════════════
