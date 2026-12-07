-- Migration 021 state — single read-only query (C8X-107BT-A-QA3)
--
-- HR production has no migration tracking table; migration state is derived
-- from the three function fingerprints migration 021 changes.
-- Run as hr_shadow_reader (HR_READER_DATABASE_URL-equivalent read-only role)
-- or via Supabase SQL Editor. No writes.
--
-- Expected BEFORE 021:  migration_021_state = 'PRE_021'
-- Expected AFTER  021:  migration_021_state = 'APPLIED'
-- Any other value:      STOP — do not proceed; capture output for review.

BEGIN READ ONLY;

WITH fn AS (
  SELECT
    bool_or(p.proname = 'hr_retrieve_knowledge_v3'
            AND p.prosrc LIKE '%a.approved_content_hash = c.page_content_hash%') AS retrieve_chunk_level,
    bool_or(p.proname = 'hr_retrieve_knowledge_v3'
            AND p.prosrc LIKE '%a.approved_content_hash = p.content_hash%')      AS retrieve_page_level,
    bool_or(p.proname = 'hr_delete_unapproved_chunks')                            AS delete_fn_exists,
    bool_or(p.proname = 'hr_approve_knowledge_page'
            AND p.prosrc LIKE '%pg_advisory_xact_lock%')                          AS approve_locked,
    max(md5(p.prosrc)) FILTER (WHERE p.proname = 'hr_retrieve_knowledge_v3')     AS retrieve_md5,
    max(md5(p.prosrc)) FILTER (WHERE p.proname = 'hr_approve_knowledge_page')    AS approve_md5
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public'
    AND p.proname IN ('hr_retrieve_knowledge_v3', 'hr_delete_unapproved_chunks', 'hr_approve_knowledge_page')
)
SELECT
  CASE
    WHEN retrieve_chunk_level AND delete_fn_exists AND approve_locked                    THEN 'APPLIED'
    WHEN retrieve_page_level AND NOT delete_fn_exists AND NOT coalesce(approve_locked, false) THEN 'PRE_021'
    ELSE 'PARTIAL_OR_UNKNOWN'
  END                                  AS migration_021_state,
  coalesce(retrieve_chunk_level, false) AS retrieve_uses_chunk_hash,
  coalesce(delete_fn_exists, false)     AS hr_delete_unapproved_chunks_exists,
  coalesce(approve_locked, false)       AS approve_has_advisory_lock,
  retrieve_md5,
  approve_md5,
  now()                                 AS checked_at
FROM fn;

COMMIT;
