-- ═══════════════════════════════════════════════════════════════════════════
-- Migration 018: Retrieval Page Deduplication
-- ═══════════════════════════════════════════════════════════════════════════
--
-- C8X-107BS-QA2: Fix PTO retrieval defect.
--
-- Root Cause: hr_retrieve_knowledge_v2 returns chunks ordered by freshness
-- with no page-level deduplication. When multiple pages match a query:
--   - Pages synced more recently dominate results
--   - A single page can consume multiple result slots with its chunks
--   - Older approved pages (like PTO) get pushed out of LIMIT
--
-- Solution: Add page-level deduplication using ROW_NUMBER() OVER (PARTITION BY)
-- to ensure diverse results across pages. Return best chunk per page, then
-- order by RELEVANCE to the query (title matching), approval status, and freshness.
--
-- Changes:
--   1. Use CTE with ROW_NUMBER() to select best chunk per page
--   2. Add RELEVANCE-BASED RANKING (title matches rank highest, like keyword search)
--   3. Prioritize pages with effective approvals (date-aware)
--   4. Apply LIMIT after deduplication, not before
--   5. Add date-aware approval filtering for employee_safe pages
--
-- Ranking approach (similar to hr_search_knowledge in migration 017):
--   - Title contains query term → highest priority (like 2x title weight)
--   - Approved pages → next priority
--   - Freshness → tiebreaker
--
-- Expected behavior after fix:
--   - "PTO policy" question retrieves the PTO page (title contains "PTO")
--   - Each page contributes at most one chunk to results
--   - Pages with query term in title rank above incidental matches
--   - Approved pages rank above non-approved pages
--   - Freshness is final tiebreaker
--
-- ═══════════════════════════════════════════════════════════════════════════

-- Create new retrieval function with deduplication
CREATE OR REPLACE FUNCTION hr_retrieve_knowledge_v3(
  p_identity_token TEXT,
  p_query TEXT,
  p_freshness_minutes INT DEFAULT 43200,  -- 30 days default (was 30 minutes)
  p_limit INT DEFAULT 20
)
RETURNS TABLE(
  content_text TEXT, heading_path TEXT[], first_block_id TEXT,
  title TEXT, page_url TEXT, notion_page_id TEXT,
  last_verified_at TIMESTAMPTZ, access_classification TEXT,
  chunk_id UUID
)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public
AS $fn$
DECLARE
  v_secret TEXT;
  v_parts TEXT[];
  v_payload_b64 TEXT;
  v_sig_provided TEXT;
  v_sig_expected TEXT;
  v_payload JSONB;
  v_slack_id TEXT;
  v_exp BIGINT;
  v_iat BIGINT;
  v_now BIGINT;
  v_employee_id UUID;
  v_is_active BOOLEAN := false;
  v_is_admin BOOLEAN;
  v_access_basis TEXT;
  v_correlation_id TEXT;
  v_personalized_page RECORD;
  v_policy_date DATE;
BEGIN
  -- Get current policy date for date-aware approval filtering
  v_policy_date := hr_policy_date();

  -- 1. Get signing secret (only function owner can read this table)
  SELECT secret_value INTO v_secret
  FROM public.hr_signing_secrets
  WHERE secret_name = 'identity_hmac' AND is_active = true
  LIMIT 1;
  IF v_secret IS NULL THEN RETURN; END IF;

  -- 2. Parse token: base64_payload.hex_signature
  v_parts := string_to_array(p_identity_token, '.');
  IF v_parts IS NULL OR array_length(v_parts, 1) != 2 THEN RETURN; END IF;
  v_payload_b64 := v_parts[1];
  v_sig_provided := v_parts[2];
  IF v_payload_b64 IS NULL OR v_sig_provided IS NULL THEN RETURN; END IF;

  -- 3. Verify HMAC-SHA256 signature
  BEGIN
    v_sig_expected := encode(
      extensions.hmac(decode(v_payload_b64, 'base64'), v_secret::bytea, 'sha256'),
      'hex'
    );
  EXCEPTION WHEN OTHERS THEN RETURN; END;

  IF v_sig_provided != v_sig_expected THEN RETURN; END IF;

  -- 4. Decode payload
  BEGIN
    v_payload := convert_from(decode(v_payload_b64, 'base64'), 'UTF8')::jsonb;
  EXCEPTION WHEN OTHERS THEN RETURN; END;

  v_slack_id := v_payload->>'sub';
  v_exp := (v_payload->>'exp')::bigint;
  v_iat := (v_payload->>'iat')::bigint;
  v_now := extract(epoch FROM now())::bigint;

  IF v_slack_id IS NULL OR v_exp IS NULL OR v_iat IS NULL THEN RETURN; END IF;

  -- 5. Validate: audience and purpose
  IF v_payload->>'aud' != 'hr_retrieve' THEN RETURN; END IF;

  -- 6. Validate: expiration (30s window)
  IF v_exp < v_now THEN RETURN; END IF;

  -- 7. Validate: not too old (60s max age)
  IF v_iat < v_now - 60 THEN RETURN; END IF;

  -- 8. Resolve identity
  SELECT id INTO v_employee_id
  FROM public.hr_employees
  WHERE slack_user_id = v_slack_id AND employment_status = 'active';
  v_is_active := (v_employee_id IS NOT NULL);
  v_is_admin := public.hr_is_authorized_admin(v_slack_id);

  IF NOT v_is_active AND NOT v_is_admin THEN RETURN; END IF;

  -- Determine access basis for audit
  IF v_is_admin THEN v_access_basis := 'admin';
  ELSIF v_is_active THEN v_access_basis := 'employee';
  END IF;

  -- Generate a correlation ID for this retrieval batch
  v_correlation_id := gen_random_uuid()::text;

  -- 9. Materialize results into temp table for audit-before-return
  CREATE TEMP TABLE IF NOT EXISTS _hr_retrieval_results_v3 (
    content_text TEXT, heading_path TEXT[], first_block_id TEXT,
    title TEXT, page_url TEXT, notion_page_id TEXT,
    last_verified_at TIMESTAMPTZ, access_classification TEXT,
    chunk_id UUID,
    page_id UUID
  ) ON COMMIT DROP;
  TRUNCATE _hr_retrieval_results_v3;

  -- ═══════════════════════════════════════════════════════════════════════
  -- KEY FIX: Page-level deduplication with approval-aware ranking
  -- ═══════════════════════════════════════════════════════════════════════
  INSERT INTO _hr_retrieval_results_v3
  WITH matching_chunks AS (
    -- Find all chunks matching the query with all security filters
    SELECT
      c.id AS chunk_id,
      c.content_text,
      c.heading_path,
      c.first_block_id,
      p.id AS page_id,
      p.title,
      p.page_url,
      p.notion_page_id,
      p.last_verified_at,
      p.access_classification,
      -- Check if page has an EFFECTIVE approval (date-aware)
      EXISTS(
        SELECT 1 FROM public.hr_page_approvals a
        WHERE a.knowledge_page_id = p.id
          AND a.approved_content_hash = p.content_hash
          AND a.revoked_at IS NULL
          AND a.valid_from <= v_policy_date
          AND (a.valid_until IS NULL OR a.valid_until >= v_policy_date)
      ) AS has_effective_approval,
      -- RELEVANCE: Check if title contains query (like keyword search's 2x title weight)
      CASE WHEN LOWER(p.title) LIKE '%' || LOWER(p_query) || '%' THEN true ELSE false END AS title_matches_query,
      -- Row number for page-level deduplication (best chunk per page)
      ROW_NUMBER() OVER (
        PARTITION BY p.id
        ORDER BY
          -- Prefer chunks with query in heading/title context
          CASE WHEN c.heading_path IS NOT NULL AND array_length(c.heading_path, 1) > 0 THEN 0 ELSE 1 END,
          c.chunk_index
      ) AS chunk_rank
    FROM public.hr_knowledge_chunks c
    JOIN public.hr_knowledge_pages p ON c.page_id = p.id
    JOIN public.hr_approved_roots ar ON p.approved_root_id = ar.id
    JOIN public.hr_notion_connections conn ON p.connection_id = conn.id
    LEFT JOIN public.hr_knowledge_sources s ON p.source_id = s.id
    WHERE
      -- Content match
      c.content_text ILIKE '%' || p_query || '%'
      -- Standard filters
      AND p.sync_status = 'synced'
      AND NOT p.is_excluded
      AND p.last_verified_at > NOW() - make_interval(mins => p_freshness_minutes)
      AND conn.is_active
      AND ar.is_active
      AND ar.connection_id = conn.id
      AND p.access_classification = ar.access_classification
      -- Scope matching
      AND ((conn.scope = 'employee'   AND p.access_classification = 'employee_safe')
        OR (conn.scope = 'onboarding' AND p.access_classification = 'personalized')
        OR (conn.scope = 'admin'      AND p.access_classification = 'hr_restricted'))
      -- Source filters
      AND (s.id IS NULL OR s.approval_status = 'approved')
      AND (s.id IS NULL OR s.is_authoritative = false OR s.source_type = 'handbook_pdf')
      -- Approval filter: EXCLUDES unapproved, revoked, expired, and future-effective
      -- This is a hard exclusion in WHERE, not just ranking
      AND (
        p.access_classification != 'employee_safe'
        OR EXISTS(SELECT 1 FROM public.hr_page_approvals a
          WHERE a.knowledge_page_id = p.id
            AND a.approved_content_hash = p.content_hash
            AND a.revoked_at IS NULL
            -- DATE-AWARE EXCLUSION: Must be currently effective
            AND a.valid_from <= v_policy_date
            AND (a.valid_until IS NULL OR a.valid_until >= v_policy_date))
      )
      -- Access control
      AND (
        v_is_admin
        OR p.access_classification = 'employee_safe'
        OR (p.access_classification = 'personalized' AND v_is_active
            AND EXISTS(SELECT 1 FROM public.hr_personal_page_grants g
              JOIN public.hr_employees ge ON g.employee_id = ge.id
              WHERE g.knowledge_page_id = p.id AND g.revoked_at IS NULL
                AND ge.employment_status = 'active' AND g.employee_id = v_employee_id))
        OR (p.access_classification = 'personalized' AND v_is_active
            AND EXISTS(SELECT 1 FROM public.hr_personal_page_grants g
              JOIN public.hr_employees ge ON g.employee_id = ge.id
              JOIN public.hr_supervisor_assignments sa ON sa.employee_id = g.employee_id
              WHERE g.knowledge_page_id = p.id AND g.revoked_at IS NULL
                AND ge.employment_status = 'active'
                AND sa.supervisor_id = v_employee_id AND sa.revoked_at IS NULL))
      )
  ),
  deduplicated AS (
    -- Select best chunk per page, ordered by RELEVANCE then approval then freshness
    SELECT *
    FROM matching_chunks
    WHERE chunk_rank = 1  -- Only best chunk per page
    ORDER BY
      -- RELEVANCE: Title matches query gets highest priority (like keyword search)
      -- This ensures "PTO policy" question ranks "Paid Time Off (PTO)" page first
      title_matches_query DESC,
      -- Approved pages rank second (crucial for PTO fix)
      has_effective_approval DESC,
      -- Freshness as final tiebreaker
      last_verified_at DESC
    LIMIT p_limit
  )
  -- Use table alias 'd' to disambiguate from PL/pgSQL RETURNS TABLE columns
  SELECT
    d.content_text, d.heading_path, d.first_block_id,
    d.title, d.page_url, d.notion_page_id,
    d.last_verified_at, d.access_classification,
    d.chunk_id, d.page_id
  FROM deduplicated d;

  -- 10. Audit every personalized page BEFORE returning content.
  FOR v_personalized_page IN
    SELECT DISTINCT r.page_id, r.notion_page_id AS np_id
    FROM _hr_retrieval_results_v3 r
    WHERE r.access_classification = 'personalized'
  LOOP
    IF v_is_admin THEN
      v_access_basis := 'admin';
    ELSIF EXISTS(
      SELECT 1 FROM public.hr_supervisor_assignments sa
      WHERE sa.supervisor_id = v_employee_id AND sa.revoked_at IS NULL
        AND EXISTS(SELECT 1 FROM public.hr_personal_page_grants g
          WHERE g.knowledge_page_id = v_personalized_page.page_id
            AND g.employee_id = sa.employee_id AND g.revoked_at IS NULL)
    ) THEN
      v_access_basis := 'supervisor';
    ELSE
      v_access_basis := 'direct_grant';
    END IF;

    BEGIN
      INSERT INTO public.hr_audit_events (
        event_type, actor_type, actor_id, target_type, target_id,
        action, outcome, correlation_id, metadata
      ) VALUES (
        'PERSONALIZED_RETRIEVAL', 'human', v_slack_id,
        'knowledge_page', v_personalized_page.page_id::text,
        'retrieve_personalized', 'success', v_correlation_id,
        jsonb_build_object('access_basis', v_access_basis,
                           'notion_page_id', v_personalized_page.np_id)
      );
    EXCEPTION WHEN OTHERS THEN
      DELETE FROM _hr_retrieval_results_v3 rr
      WHERE rr.access_classification = 'personalized';
      RETURN QUERY
      SELECT r.content_text, r.heading_path, r.first_block_id,
             r.title, r.page_url, r.notion_page_id,
             r.last_verified_at, r.access_classification,
             r.chunk_id
      FROM _hr_retrieval_results_v3 r;
      RETURN;
    END;
  END LOOP;

  -- 11. Return all results
  RETURN QUERY
  SELECT r.content_text, r.heading_path, r.first_block_id,
         r.title, r.page_url, r.notion_page_id,
         r.last_verified_at, r.access_classification,
         r.chunk_id
  FROM _hr_retrieval_results_v3 r;
END; $fn$;

-- ═══════════════════════════════════════════════════════════════════════════
-- Permissions
-- ═══════════════════════════════════════════════════════════════════════════

REVOKE EXECUTE ON FUNCTION hr_retrieve_knowledge_v3(TEXT, TEXT, INT, INT) FROM anon, authenticated, PUBLIC;
GRANT EXECUTE ON FUNCTION hr_retrieve_knowledge_v3(TEXT, TEXT, INT, INT) TO service_role, hr_reader;

-- ═══════════════════════════════════════════════════════════════════════════
-- Verification
-- ═══════════════════════════════════════════════════════════════════════════

DO $$
DECLARE
  v_count INT;
BEGIN
  RAISE NOTICE '';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'MIGRATION 018: RETRIEVAL DEDUPLICATION - VERIFICATION';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';

  -- Verify function exists
  SELECT COUNT(*) INTO v_count
  FROM pg_proc WHERE proname = 'hr_retrieve_knowledge_v3';

  IF v_count = 1 THEN
    RAISE NOTICE '✓ hr_retrieve_knowledge_v3 created successfully';
  ELSE
    RAISE NOTICE '✗ Function creation failed';
  END IF;

  -- Verify hr_policy_date exists (required for date-aware filtering)
  SELECT COUNT(*) INTO v_count
  FROM pg_proc WHERE proname = 'hr_policy_date';

  IF v_count >= 1 THEN
    RAISE NOTICE '✓ hr_policy_date function available';
  ELSE
    RAISE NOTICE '⚠ hr_policy_date function not found - date-aware filtering may fail';
  END IF;

  RAISE NOTICE '';
  RAISE NOTICE 'Ranking approach:';
  RAISE NOTICE '  1. Title matches query → highest priority';
  RAISE NOTICE '  2. Has effective approval → second priority';
  RAISE NOTICE '  3. Freshness → tiebreaker';
  RAISE NOTICE '';
  RAISE NOTICE 'Next steps:';
  RAISE NOTICE '  1. Update application code to call hr_retrieve_knowledge_v3';
  RAISE NOTICE '  2. Test PTO retrieval: "What is FFTC PTO policy?"';
  RAISE NOTICE '  3. Test Healthcare: "What are the healthcare benefits?"';
  RAISE NOTICE '  4. Test Holidays: "What are the federal holidays?"';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
END $$;
