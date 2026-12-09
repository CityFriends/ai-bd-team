-- Migration 021 production baseline: approvals and approved chunks (C8X-107BT-A-QA3)
-- Read-only (BEGIN READ ONLY ... ROLLBACK). Counts and digests only; no content.
-- Run in the Supabase SQL editor before the dry run, and again after 021 execution:
-- every value must match (021 changes function definitions, not data).
-- Reference baseline 2026-12-01: total 90 = active 41, future 1, expired 15, revoked 33.
BEGIN READ ONLY;

WITH a AS (
  SELECT knowledge_page_id, approved_content_hash,
    CASE
      WHEN revoked_at IS NOT NULL THEN 'revoked'
      WHEN valid_from > hr_policy_date() THEN 'future'
      WHEN valid_until IS NOT NULL AND valid_until < hr_policy_date() THEN 'expired'
      ELSE 'active'
    END AS state
  FROM hr_page_approvals
),
approved_chunks AS (
  SELECT c.page_id, c.page_content_hash, count(*) AS n
  FROM hr_knowledge_chunks c
  JOIN a ON a.knowledge_page_id = c.page_id AND a.approved_content_hash = c.page_content_hash
  WHERE a.state <> 'revoked'
  GROUP BY c.page_id, c.page_content_hash
)
SELECT 'policy_date' AS metric, hr_policy_date()::text AS value
UNION ALL SELECT 'approvals_total', count(*)::text FROM a
UNION ALL SELECT 'approvals_active', count(*) FILTER (WHERE state = 'active')::text FROM a
UNION ALL SELECT 'approvals_future', count(*) FILTER (WHERE state = 'future')::text FROM a
UNION ALL SELECT 'approvals_expired', count(*) FILTER (WHERE state = 'expired')::text FROM a
UNION ALL SELECT 'approvals_revoked', count(*) FILTER (WHERE state = 'revoked')::text FROM a
UNION ALL SELECT 'pages_with_active_approval', count(DISTINCT knowledge_page_id) FILTER (WHERE state = 'active')::text FROM a
UNION ALL SELECT 'approved_versions_with_chunks', count(*)::text FROM approved_chunks
UNION ALL SELECT 'approved_chunks_total', COALESCE(sum(n), 0)::text FROM approved_chunks
UNION ALL SELECT 'approved_chunks_digest',
  md5(COALESCE(string_agg(page_id::text || ':' || page_content_hash || ':' || n, ',' ORDER BY page_id, page_content_hash), ''))
  FROM approved_chunks
UNION ALL SELECT 'approvals_digest',
  md5(COALESCE(string_agg(knowledge_page_id::text || ':' || approved_content_hash || ':' || state, ',' ORDER BY knowledge_page_id, approved_content_hash), ''))
  FROM a
UNION ALL SELECT 'chunks_total', count(*)::text FROM hr_knowledge_chunks;

ROLLBACK;
