-- ============================================================
-- C8X-107BT-A QA2 — Read-Only Verification SQL
-- Run in Supabase SQL Editor (read-only, no mutations)
-- ============================================================

-- ═══════════════════════════════════════════════════════════
-- PART B: HEALTHCARE RETRIEVAL VERIFICATION
-- ═══════════════════════════════════════════════════════════

-- B1. Healthcare Benefits Page Status
-- Check if page exists and is properly synced
SELECT
  'B1. Healthcare Page Status' as section,
  p.id,
  p.title,
  p.sync_status,
  p.is_excluded,
  SUBSTRING(p.synced_content_hash, 1, 24) || '...' as synced_hash,
  p.last_synced_at,
  p.notion_last_edited
FROM hr_knowledge_pages p
WHERE p.id = '1afe2fa6-7b34-4bed-b0ef-e2bb2c9fdf2d'
   OR p.title ILIKE '%healthcare%'
   OR p.title ILIKE '%health benefits%'
   OR p.title ILIKE '%employee benefits%';

-- B2. Healthcare Page Approvals
-- Verify active approval exists with matching hash
SELECT
  'B2. Healthcare Approvals' as section,
  a.id as approval_id,
  p.title,
  SUBSTRING(a.approved_content_hash, 1, 24) || '...' as approved_hash,
  SUBSTRING(p.synced_content_hash, 1, 24) || '...' as synced_hash,
  a.approved_content_hash = p.synced_content_hash as hash_matches,
  a.valid_from,
  a.valid_until,
  a.revoked_at IS NULL as is_active,
  a.valid_from <= CURRENT_DATE AND (a.valid_until IS NULL OR a.valid_until >= CURRENT_DATE) as is_current
FROM hr_page_approvals a
JOIN hr_knowledge_pages p ON p.id = a.knowledge_page_id
WHERE a.knowledge_page_id = '1afe2fa6-7b34-4bed-b0ef-e2bb2c9fdf2d'
   OR p.title ILIKE '%healthcare%'
   OR p.title ILIKE '%health benefits%'
   OR p.title ILIKE '%employee benefits%'
ORDER BY a.approved_at DESC;

-- B3. Healthcare Content Chunks
-- Verify content is extracted and available
SELECT
  'B3. Healthcare Chunks' as section,
  c.page_id,
  p.title,
  c.chunk_index,
  LENGTH(c.content_text) as content_length,
  SUBSTRING(c.content_text, 1, 100) || '...' as preview
FROM hr_knowledge_chunks c
JOIN hr_knowledge_pages p ON p.id = c.page_id
WHERE c.page_id = '1afe2fa6-7b34-4bed-b0ef-e2bb2c9fdf2d'
   OR p.title ILIKE '%healthcare%'
   OR p.title ILIKE '%employee benefits%'
ORDER BY c.page_id, c.chunk_index
LIMIT 10;

-- B4. Keyword Search Simulation for Healthcare
-- Check if "healthcare" or "benefits" matches any approved content
SELECT
  'B4. Keyword Match Check' as section,
  p.id,
  p.title,
  CASE
    WHEN p.title ILIKE '%healthcare%' THEN 'title:healthcare'
    WHEN p.title ILIKE '%health%' THEN 'title:health'
    WHEN p.title ILIKE '%benefit%' THEN 'title:benefit'
    ELSE 'chunk_content'
  END as match_type
FROM hr_knowledge_pages p
LEFT JOIN hr_knowledge_chunks c ON c.page_id = p.id
WHERE p.sync_status = 'synced'
  AND NOT p.is_excluded
  AND (
    p.title ILIKE '%healthcare%'
    OR p.title ILIKE '%health insurance%'
    OR p.title ILIKE '%health benefits%'
    OR p.title ILIKE '%employee benefits%'
    OR c.content_text ILIKE '%healthcare%'
    OR c.content_text ILIKE '%health insurance%'
    OR c.content_text ILIKE '%dependent%'
  )
GROUP BY p.id, p.title;

-- B5. PTO Policy 2027 Version Check
-- Verify correct version is active for rollover/accrual claims
SELECT
  'B5. PTO Policy Versions' as section,
  p.title,
  a.id as approval_id,
  a.valid_from,
  a.valid_until,
  a.revoked_at IS NULL as is_active,
  CASE
    WHEN a.valid_from <= CURRENT_DATE AND (a.valid_until IS NULL OR a.valid_until >= CURRENT_DATE)
    THEN '✓ CURRENT'
    WHEN a.valid_from > CURRENT_DATE THEN '○ FUTURE'
    ELSE '✗ PAST'
  END as status,
  SUBSTRING(a.approved_content_hash, 1, 16) || '...' as hash_prefix
FROM hr_page_approvals a
JOIN hr_knowledge_pages p ON p.id = a.knowledge_page_id
WHERE p.title ILIKE '%pto%'
   OR p.title ILIKE '%paid time off%'
   OR p.title ILIKE '%vacation%'
ORDER BY p.title, a.valid_from DESC;

-- ═══════════════════════════════════════════════════════════
-- PART C: NOTION FRESHNESS AND APPROVAL WORKFLOW
-- ═══════════════════════════════════════════════════════════

-- C1. Last Successful Notion Synchronization
SELECT
  'C1. Last Sync' as section,
  c.id as connection_id,
  c.workspace_name,
  c.last_sync_at,
  c.last_sync_status,
  c.last_sync_error,
  c.last_auth_verified_at,
  c.is_active
FROM hr_notion_connections c
WHERE c.is_active = true
ORDER BY c.last_sync_at DESC;

-- C2. Pages Modified Since Approval (Content Drift)
-- Shows pages where synced hash differs from approved hash
SELECT
  'C2. Content Drift' as section,
  p.title,
  p.last_synced_at,
  a.approved_at,
  CASE
    WHEN p.synced_content_hash != a.approved_content_hash THEN '⚠ DRIFTED'
    ELSE '✓ MATCHES'
  END as hash_status,
  SUBSTRING(p.synced_content_hash, 1, 16) as synced_prefix,
  SUBSTRING(a.approved_content_hash, 1, 16) as approved_prefix
FROM hr_knowledge_pages p
JOIN hr_page_approvals a ON a.knowledge_page_id = p.id
WHERE a.revoked_at IS NULL
  AND a.valid_from <= CURRENT_DATE
  AND (a.valid_until IS NULL OR a.valid_until >= CURRENT_DATE)
  AND p.sync_status = 'synced'
ORDER BY p.last_synced_at DESC
LIMIT 20;

-- C3. Pages with Pending Revisions (Changed After Approval)
SELECT
  'C3. Pending Revisions' as section,
  p.id,
  p.title,
  p.notion_last_edited,
  a.approved_at,
  p.notion_last_edited > a.approved_at as needs_re_approval,
  p.synced_content_hash != a.approved_content_hash as content_changed
FROM hr_knowledge_pages p
JOIN hr_page_approvals a ON a.knowledge_page_id = p.id
WHERE a.revoked_at IS NULL
  AND a.valid_from <= CURRENT_DATE
  AND (a.valid_until IS NULL OR a.valid_until >= CURRENT_DATE)
  AND p.sync_status = 'synced'
  AND (
    p.notion_last_edited > a.approved_at
    OR p.synced_content_hash != a.approved_content_hash
  )
ORDER BY p.notion_last_edited DESC;

-- C4. Approval Workflow Status
-- Check counts of active, pending, revoked approvals
SELECT
  'C4. Approval Status Summary' as section,
  COUNT(*) FILTER (WHERE revoked_at IS NULL
    AND valid_from <= CURRENT_DATE
    AND (valid_until IS NULL OR valid_until >= CURRENT_DATE)) as active_approvals,
  COUNT(*) FILTER (WHERE revoked_at IS NULL
    AND valid_from > CURRENT_DATE) as future_approvals,
  COUNT(*) FILTER (WHERE revoked_at IS NOT NULL) as revoked_approvals,
  COUNT(*) as total_approvals
FROM hr_page_approvals;

-- C5. All Synced Pages Status
-- Overview of all pages in the HR knowledge base
SELECT
  'C5. All Pages Summary' as section,
  COUNT(*) FILTER (WHERE sync_status = 'synced' AND NOT is_excluded) as synced_pages,
  COUNT(*) FILTER (WHERE sync_status = 'pending') as pending_pages,
  COUNT(*) FILTER (WHERE sync_status = 'revoked') as revoked_pages,
  COUNT(*) FILTER (WHERE is_excluded) as excluded_pages,
  COUNT(*) as total_pages
FROM hr_knowledge_pages;

-- C6. Pages Without Active Approval (Gap Check)
-- Shows synced pages that don't have a current active approval
SELECT
  'C6. Pages Without Active Approval' as section,
  p.id,
  p.title,
  p.sync_status,
  p.last_synced_at
FROM hr_knowledge_pages p
WHERE p.sync_status = 'synced'
  AND NOT p.is_excluded
  AND NOT EXISTS (
    SELECT 1 FROM hr_page_approvals a
    WHERE a.knowledge_page_id = p.id
      AND a.revoked_at IS NULL
      AND a.valid_from <= CURRENT_DATE
      AND (a.valid_until IS NULL OR a.valid_until >= CURRENT_DATE)
  )
ORDER BY p.title;

-- C7. Recent Sync Activity
-- Last 10 pages synced
SELECT
  'C7. Recent Sync Activity' as section,
  p.title,
  p.last_synced_at,
  p.notion_last_edited,
  p.sync_status
FROM hr_knowledge_pages p
WHERE p.last_synced_at IS NOT NULL
ORDER BY p.last_synced_at DESC
LIMIT 10;

-- ═══════════════════════════════════════════════════════════
-- END OF VERIFICATION SQL
-- ═══════════════════════════════════════════════════════════
