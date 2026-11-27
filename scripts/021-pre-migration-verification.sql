-- ═══════════════════════════════════════════════════════════════════════════════
-- Migration 021 Pre-Migration Verification
-- C8X-107BT-A-QA3: AI Retrieval Version Integrity Fix
-- ═══════════════════════════════════════════════════════════════════════════════
--
-- Run this BEFORE applying migration 021 to verify:
-- 1. Required functions and tables exist
-- 2. Current state of approvals and chunks
-- 3. Healthcare and PTO retrieval capability
--
-- READ-ONLY: No mutations
--
-- ═══════════════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════════════════════════
-- SECTION 1: PREREQUISITES CHECK
-- ═══════════════════════════════════════════════════════════════════════════════

SELECT 'PREREQUISITES' as section;

-- Check hr_retrieve_knowledge_v3 exists
SELECT
  'hr_retrieve_knowledge_v3' as function_name,
  CASE WHEN COUNT(*) > 0 THEN '✓ EXISTS' ELSE '✗ MISSING' END as status
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public' AND p.proname = 'hr_retrieve_knowledge_v3';

-- Check hr_policy_date exists
SELECT
  'hr_policy_date' as function_name,
  CASE WHEN COUNT(*) > 0 THEN '✓ EXISTS' ELSE '✗ MISSING' END as status
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public' AND p.proname = 'hr_policy_date';

-- Check hr_knowledge_chunks.page_content_hash exists
SELECT
  'hr_knowledge_chunks.page_content_hash' as column_name,
  CASE WHEN COUNT(*) > 0 THEN '✓ EXISTS' ELSE '✗ MISSING' END as status
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name = 'hr_knowledge_chunks'
  AND column_name = 'page_content_hash';

-- Check unique constraint
SELECT
  'chunk_uniqueness_constraint' as constraint_name,
  CASE WHEN COUNT(*) > 0 THEN '✓ EXISTS' ELSE '✗ MISSING' END as status
FROM pg_constraint c
JOIN pg_class t ON t.oid = c.conrelid
JOIN pg_namespace n ON n.oid = t.relnamespace
WHERE n.nspname = 'public'
  AND t.relname = 'hr_knowledge_chunks'
  AND c.contype = 'u';

-- ═══════════════════════════════════════════════════════════════════════════════
-- SECTION 2: CURRENT RETRIEVAL FUNCTION ANALYSIS
-- ═══════════════════════════════════════════════════════════════════════════════

SELECT 'CURRENT FUNCTION' as section;

-- Check if function uses page.content_hash (bug) or chunk.page_content_hash (correct)
-- This is a heuristic check based on function source
SELECT
  'hr_retrieve_knowledge_v3' as function_name,
  CASE
    WHEN prosrc LIKE '%a.approved_content_hash = p.content_hash%'
    THEN '⚠ BUG: Uses page.content_hash'
    WHEN prosrc LIKE '%a.approved_content_hash = c.page_content_hash%'
    THEN '✓ CORRECT: Uses chunk.page_content_hash'
    ELSE '? UNKNOWN: Manual inspection needed'
  END as approval_check_method
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public' AND p.proname = 'hr_retrieve_knowledge_v3';

-- ═══════════════════════════════════════════════════════════════════════════════
-- SECTION 3: HEALTHCARE BENEFITS STATUS
-- ═══════════════════════════════════════════════════════════════════════════════

SELECT 'HEALTHCARE STATUS' as section;

-- Healthcare page status
SELECT
  p.id,
  p.title,
  p.sync_status,
  SUBSTRING(p.content_hash, 1, 16) as page_hash_prefix,
  COUNT(DISTINCT c.page_content_hash) as chunk_versions,
  COUNT(DISTINCT a.approved_content_hash) as approval_versions
FROM hr_knowledge_pages p
LEFT JOIN hr_knowledge_chunks c ON c.page_id = p.id
LEFT JOIN hr_page_approvals a ON a.knowledge_page_id = p.id AND a.revoked_at IS NULL
WHERE p.title ILIKE '%healthcare%'
   OR p.title ILIKE '%health benefits%'
GROUP BY p.id, p.title, p.sync_status, p.content_hash;

-- Healthcare chunk-approval alignment
SELECT
  'Healthcare Chunk-Approval Alignment' as check_name,
  c.page_content_hash,
  CASE WHEN a.id IS NOT NULL THEN '✓ HAS APPROVAL' ELSE '✗ NO APPROVAL' END as status,
  SUBSTRING(c.content_text, 1, 60) || '...' as content_preview
FROM hr_knowledge_chunks c
JOIN hr_knowledge_pages p ON p.id = c.page_id
LEFT JOIN hr_page_approvals a ON a.knowledge_page_id = c.page_id
  AND a.approved_content_hash = c.page_content_hash
  AND a.revoked_at IS NULL
WHERE p.title ILIKE '%healthcare%'
   OR p.title ILIKE '%health benefits%'
ORDER BY c.page_content_hash;

-- ═══════════════════════════════════════════════════════════════════════════════
-- SECTION 4: PTO POLICY STATUS
-- ═══════════════════════════════════════════════════════════════════════════════

SELECT 'PTO STATUS' as section;

-- PTO page and version status
SELECT
  p.id,
  p.title,
  p.sync_status,
  SUBSTRING(p.content_hash, 1, 16) as page_hash_prefix,
  COUNT(DISTINCT c.page_content_hash) as chunk_versions,
  COUNT(DISTINCT a.approved_content_hash) as approval_versions
FROM hr_knowledge_pages p
LEFT JOIN hr_knowledge_chunks c ON c.page_id = p.id
LEFT JOIN hr_page_approvals a ON a.knowledge_page_id = p.id AND a.revoked_at IS NULL
WHERE p.title ILIKE '%pto%'
   OR p.title ILIKE '%paid time off%'
GROUP BY p.id, p.title, p.sync_status, p.content_hash;

-- PTO date-aware approvals
SELECT
  'PTO Approvals' as check_name,
  SUBSTRING(a.approved_content_hash, 1, 16) as hash_prefix,
  a.valid_from,
  a.valid_until,
  CASE
    WHEN a.valid_from <= CURRENT_DATE AND (a.valid_until IS NULL OR a.valid_until >= CURRENT_DATE)
    THEN '✓ CURRENT'
    WHEN a.valid_from > CURRENT_DATE THEN '○ FUTURE'
    ELSE '✗ PAST'
  END as status,
  COUNT(c.id) as chunk_count
FROM hr_page_approvals a
JOIN hr_knowledge_pages p ON p.id = a.knowledge_page_id
LEFT JOIN hr_knowledge_chunks c ON c.page_id = a.knowledge_page_id
  AND c.page_content_hash = a.approved_content_hash
WHERE (p.title ILIKE '%pto%' OR p.title ILIKE '%paid time off%')
  AND a.revoked_at IS NULL
GROUP BY a.id, a.approved_content_hash, a.valid_from, a.valid_until
ORDER BY a.valid_from;

-- ═══════════════════════════════════════════════════════════════════════════════
-- SECTION 5: VERSION COEXISTENCE CHECK
-- ═══════════════════════════════════════════════════════════════════════════════

SELECT 'VERSION COEXISTENCE' as section;

-- Pages with multiple chunk versions
SELECT
  p.title,
  COUNT(DISTINCT c.page_content_hash) as distinct_chunk_versions,
  COUNT(DISTINCT a.approved_content_hash) as distinct_approval_versions,
  CASE
    WHEN COUNT(DISTINCT c.page_content_hash) > 1 THEN '✓ MULTIPLE VERSIONS'
    ELSE '○ SINGLE VERSION'
  END as status
FROM hr_knowledge_pages p
JOIN hr_knowledge_chunks c ON c.page_id = p.id
LEFT JOIN hr_page_approvals a ON a.knowledge_page_id = p.id AND a.revoked_at IS NULL
WHERE p.sync_status = 'synced'
  AND NOT p.is_excluded
GROUP BY p.id, p.title
HAVING COUNT(DISTINCT c.page_content_hash) > 1
ORDER BY COUNT(DISTINCT c.page_content_hash) DESC
LIMIT 10;

-- ═══════════════════════════════════════════════════════════════════════════════
-- SECTION 6: APPROVAL SUMMARY
-- ═══════════════════════════════════════════════════════════════════════════════

SELECT 'APPROVAL SUMMARY' as section;

SELECT
  COUNT(*) FILTER (WHERE revoked_at IS NULL
    AND valid_from <= CURRENT_DATE
    AND (valid_until IS NULL OR valid_until >= CURRENT_DATE)) as active_approvals,
  COUNT(*) FILTER (WHERE revoked_at IS NULL
    AND valid_from > CURRENT_DATE) as future_approvals,
  COUNT(*) FILTER (WHERE revoked_at IS NOT NULL) as revoked_approvals,
  COUNT(*) as total_approvals
FROM hr_page_approvals;

-- ═══════════════════════════════════════════════════════════════════════════════
-- END OF PRE-MIGRATION VERIFICATION
-- ═══════════════════════════════════════════════════════════════════════════════
