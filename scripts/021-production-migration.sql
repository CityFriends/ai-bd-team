-- ═══════════════════════════════════════════════════════════════════════════
-- PRODUCTION MIGRATION 021 — Transaction-Wrapped Execution
-- ═══════════════════════════════════════════════════════════════════════════
-- 
-- C8X-107BT-A-QA3: AI Retrieval Version Integrity Fix
-- 
-- EXECUTION INSTRUCTIONS:
-- 1. Verify operational safeguards (sync/approval disabled, no active transactions)
-- 2. Copy entire file contents to Supabase SQL Editor
-- 3. Execute
-- 4. Verify "MIGRATION 021 COMPLETE" message
-- 5. Run post-migration verification (scripts/021-post-migration-verification.sql)
--
-- RECOVERY:
-- If migration fails, the explicit ROLLBACK ensures no partial changes.
-- If post-verification fails, execute scripts/021-rollback.sql
--
-- ═══════════════════════════════════════════════════════════════════════════

-- Explicit transaction start
BEGIN;

-- Set transaction isolation level for consistency
SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;

-- ═══════════════════════════════════════════════════════════════════════════
-- PREFLIGHT VERIFICATION
-- ═══════════════════════════════════════════════════════════════════════════

DO $$
DECLARE
  v_fn_exists boolean;
  v_hr_policy_date_exists boolean;
BEGIN
  RAISE NOTICE '';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'MIGRATION 021 PREFLIGHT';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';

  -- Verify target function exists
  SELECT EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'hr_retrieve_knowledge_v3'
  ) INTO v_fn_exists;

  IF NOT v_fn_exists THEN
    RAISE EXCEPTION 'PREFLIGHT FAILED: hr_retrieve_knowledge_v3 does not exist';
  END IF;
  RAISE NOTICE '✓ hr_retrieve_knowledge_v3 exists';

  -- Verify hr_policy_date exists (required for date-aware filtering)
  SELECT EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'hr_policy_date'
  ) INTO v_hr_policy_date_exists;

  IF NOT v_hr_policy_date_exists THEN
    RAISE EXCEPTION 'PREFLIGHT FAILED: hr_policy_date does not exist';
  END IF;
  RAISE NOTICE '✓ hr_policy_date exists';

  -- Verify chunk table has page_content_hash column
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'hr_knowledge_chunks'
      AND column_name = 'page_content_hash'
  ) THEN
    RAISE EXCEPTION 'PREFLIGHT FAILED: hr_knowledge_chunks.page_content_hash column missing';
  END IF;
  RAISE NOTICE '✓ hr_knowledge_chunks.page_content_hash exists';

  RAISE NOTICE '';
  RAISE NOTICE 'PREFLIGHT PASSED - proceeding with migration';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
END $$;


-- ═══════════════════════════════════════════════════════════════════════════
-- RECREATE FUNCTION WITH CHUNK-LEVEL APPROVAL VALIDATION
-- ═══════════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION hr_retrieve_knowledge_v3(
  p_identity_token TEXT,
  p_query TEXT,
  p_freshness_minutes INT DEFAULT 43200,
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

  -- ═══════════════════════════════════════════════════════════════════════
  -- IDENTITY TOKEN VERIFICATION (unchanged from migration 018)
  -- ═══════════════════════════════════════════════════════════════════════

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

  -- ═══════════════════════════════════════════════════════════════════════
  -- TEMP TABLE FOR AUDIT-BEFORE-RETURN PATTERN
  -- ═══════════════════════════════════════════════════════════════════════

  CREATE TEMP TABLE IF NOT EXISTS _hr_retrieval_results_v3 (
    content_text TEXT, heading_path TEXT[], first_block_id TEXT,
    title TEXT, page_url TEXT, notion_page_id TEXT,
    last_verified_at TIMESTAMPTZ, access_classification TEXT,
    chunk_id UUID,
    page_id UUID
  ) ON COMMIT DROP;
  TRUNCATE _hr_retrieval_results_v3;

  -- ═══════════════════════════════════════════════════════════════════════
  -- CHUNK-LEVEL APPROVAL VALIDATION (KEY FIX - Migration 021)
  -- ═══════════════════════════════════════════════════════════════════════
  --
  -- CRITICAL CHANGE: Approval is now validated against EACH CHUNK's
  -- page_content_hash, not the page's current content_hash.
  --
  -- This ensures:
  -- 1. Approved chunks remain retrievable after sync updates page.content_hash
  -- 2. Only individually approved chunks are returned
  -- 3. A matching approval cannot authorize other unapproved chunks
  --
  -- Pattern matches hr_search_knowledge (migration 017:338-339):
  --   JOIN hr_page_approvals a ON a.knowledge_page_id = c.page_id
  --     AND a.approved_content_hash = c.page_content_hash
  --
  -- ═══════════════════════════════════════════════════════════════════════

  INSERT INTO _hr_retrieval_results_v3
  WITH matching_chunks AS (
    SELECT
      c.id AS chunk_id,
      c.content_text,
      c.heading_path,
      c.first_block_id,
      c.page_content_hash,
      p.id AS page_id,
      p.title,
      p.page_url,
      p.notion_page_id,
      p.last_verified_at,
      p.access_classification,
      -- RELEVANCE: Check if title contains query (like keyword search's 2x title weight)
      CASE WHEN LOWER(p.title) LIKE '%' || LOWER(p_query) || '%' THEN true ELSE false END AS title_matches_query,
      -- Row number for page-level deduplication (best chunk per page)
      -- Note: We partition by page_id to get one result per page, not per version
      ROW_NUMBER() OVER (
        PARTITION BY p.id
        ORDER BY
          -- Prefer chunks with query in heading/title context
          CASE WHEN c.heading_path IS NOT NULL AND array_length(c.heading_path, 1) > 0 THEN 0 ELSE 1 END,
          c.chunk_index
      ) AS chunk_rank
    FROM public.hr_knowledge_chunks c
    -- ═══════════════════════════════════════════════════════════════════════
    -- CHUNK-LEVEL APPROVAL JOIN (KEY FIX)
    -- Only return chunks that have an effective approval for their content hash
    -- ═══════════════════════════════════════════════════════════════════════
    JOIN public.hr_page_approvals a ON a.knowledge_page_id = c.page_id
      AND a.approved_content_hash = c.page_content_hash  -- CHUNK hash, not PAGE hash
      AND a.revoked_at IS NULL
      AND a.valid_from <= v_policy_date
      AND (a.valid_until IS NULL OR a.valid_until >= v_policy_date)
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
      -- Access control (personalized pages require grant or admin)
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
    -- Select best chunk per page, ordered by RELEVANCE then freshness
    SELECT *
    FROM matching_chunks
    WHERE chunk_rank = 1  -- Only best chunk per page
    ORDER BY
      -- RELEVANCE: Title matches query gets highest priority
      title_matches_query DESC,
      -- Freshness as final tiebreaker
      last_verified_at DESC
    LIMIT p_limit
  )
  SELECT
    d.content_text, d.heading_path, d.first_block_id,
    d.title, d.page_url, d.notion_page_id,
    d.last_verified_at, d.access_classification,
    d.chunk_id, d.page_id
  FROM deduplicated d;

  -- ═══════════════════════════════════════════════════════════════════════
  -- PERSONALIZED PAGE AUDIT (unchanged from migration 018)
  -- ═══════════════════════════════════════════════════════════════════════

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
      -- Audit failure: exclude personalized content (fail-closed)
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

  -- Return all results
  RETURN QUERY
  SELECT r.content_text, r.heading_path, r.first_block_id,
         r.title, r.page_url, r.notion_page_id,
         r.last_verified_at, r.access_classification,
         r.chunk_id
  FROM _hr_retrieval_results_v3 r;
END; $fn$;

-- ═══════════════════════════════════════════════════════════════════════════
-- PERMISSIONS (unchanged - reaffirm existing grants)
-- ═══════════════════════════════════════════════════════════════════════════

REVOKE EXECUTE ON FUNCTION hr_retrieve_knowledge_v3(TEXT, TEXT, INT, INT) FROM anon, authenticated, PUBLIC;
GRANT EXECUTE ON FUNCTION hr_retrieve_knowledge_v3(TEXT, TEXT, INT, INT) TO service_role, hr_reader;

-- ═══════════════════════════════════════════════════════════════════════════
-- POST-MIGRATION VERIFICATION
-- ═══════════════════════════════════════════════════════════════════════════

DO $$
DECLARE
  v_fn_exists boolean;
  v_has_secdef boolean;
  v_hr_reader_exec boolean;
  v_anon_exec boolean;
  v_auth_exec boolean;
BEGIN
  RAISE NOTICE '';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'MIGRATION 021 VERIFICATION';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';

  -- Verify function exists
  SELECT EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'hr_retrieve_knowledge_v3'
  ) INTO v_fn_exists;

  IF v_fn_exists THEN
    RAISE NOTICE '✓ hr_retrieve_knowledge_v3 exists';
  ELSE
    RAISE EXCEPTION '✗ hr_retrieve_knowledge_v3 does not exist';
  END IF;

  -- Verify SECURITY DEFINER
  SELECT p.prosecdef INTO v_has_secdef
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public' AND p.proname = 'hr_retrieve_knowledge_v3';

  IF v_has_secdef THEN
    RAISE NOTICE '✓ SECURITY DEFINER is set';
  ELSE
    RAISE EXCEPTION '✗ SECURITY DEFINER is not set';
  END IF;

  -- Verify permissions
  SELECT has_function_privilege('hr_reader', 'hr_retrieve_knowledge_v3(TEXT, TEXT, INT, INT)', 'EXECUTE')
    INTO v_hr_reader_exec;
  SELECT has_function_privilege('anon', 'hr_retrieve_knowledge_v3(TEXT, TEXT, INT, INT)', 'EXECUTE')
    INTO v_anon_exec;
  SELECT has_function_privilege('authenticated', 'hr_retrieve_knowledge_v3(TEXT, TEXT, INT, INT)', 'EXECUTE')
    INTO v_auth_exec;

  IF v_hr_reader_exec THEN
    RAISE NOTICE '✓ hr_reader can EXECUTE';
  ELSE
    RAISE EXCEPTION '✗ hr_reader cannot EXECUTE';
  END IF;

  IF NOT v_anon_exec THEN
    RAISE NOTICE '✓ anon cannot EXECUTE';
  ELSE
    RAISE EXCEPTION '✗ anon can EXECUTE (security violation)';
  END IF;

  IF NOT v_auth_exec THEN
    RAISE NOTICE '✓ authenticated cannot EXECUTE';
  ELSE
    RAISE EXCEPTION '✗ authenticated can EXECUTE (security violation)';
  END IF;

  RAISE NOTICE '';
  RAISE NOTICE 'KEY CHANGE:';
  RAISE NOTICE '  - Approval now validated against CHUNK.page_content_hash';
  RAISE NOTICE '  - Previously validated against PAGE.content_hash (incorrect)';
  RAISE NOTICE '  - Approved chunks remain retrievable after sync updates page';
  RAISE NOTICE '';
  RAISE NOTICE '✓ Migration 021 verification PASSED';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
END $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- ATOMIC CHUNK DELETION FUNCTION (Concurrency Safety)
-- ═══════════════════════════════════════════════════════════════════════════
--
-- CONCURRENCY MODEL:
-- Uses pg_advisory_xact_lock(int, int) to serialize sync and approval
-- operations on the same page. The lock is released automatically when
-- the transaction commits or rolls back.
--
-- Lock namespace: hashtext('hr_page_sync') (returns int4)
-- Lock key: hashtext(page_id::text) (returns int4)
--
-- This prevents race conditions where:
-- 1. Approval commits between querying approvals and deleting chunks
-- 2. Two syncs run concurrently on the same page
--
-- SCOPE VERIFICATION:
-- The function verifies that the page exists before proceeding.
-- This prevents deletion attempts on non-existent pages.
--
-- Protected hashes:
-- - The new hash being synced (p_new_hash)
-- - All content hashes with active (non-revoked) approvals
--
-- ═══════════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION hr_delete_unapproved_chunks(
  p_page_id UUID,
  p_new_hash TEXT
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $fn$
DECLARE
  v_deleted_count INTEGER;
  v_page_exists BOOLEAN;
BEGIN
  -- SCOPE CHECK: Verify page exists
  SELECT EXISTS (
    SELECT 1 FROM hr_knowledge_pages WHERE id = p_page_id
  ) INTO v_page_exists;

  IF NOT v_page_exists THEN
    -- Page doesn't exist, nothing to delete
    RETURN 0;
  END IF;

  -- CONCURRENCY: Acquire advisory lock for this page
  -- pg_advisory_xact_lock(int, int) requires two INTEGER arguments
  -- hashtext() returns INTEGER (int4), so this is type-safe
  -- Lock is transaction-scoped and auto-releases on commit/rollback
  PERFORM pg_advisory_xact_lock(
    hashtext('hr_page_sync'),      -- namespace (int4)
    hashtext(p_page_id::text)      -- key (int4)
  );

  -- Now holding exclusive lock on this page
  -- Any concurrent approval or sync on the same page will block

  -- Delete unprotected chunks
  DELETE FROM hr_knowledge_chunks
  WHERE page_id = p_page_id
    AND page_content_hash NOT IN (
      -- Protect the new hash being synced
      SELECT p_new_hash
      UNION ALL
      -- Protect all hashes with active approvals
      SELECT approved_content_hash
      FROM hr_page_approvals
      WHERE knowledge_page_id = p_page_id
        AND revoked_at IS NULL
        AND approved_content_hash IS NOT NULL
    );

  GET DIAGNOSTICS v_deleted_count = ROW_COUNT;
  RETURN v_deleted_count;
END;
$fn$;

-- Grant execute to service_role (sync engine runs as service_role)
REVOKE EXECUTE ON FUNCTION hr_delete_unapproved_chunks(UUID, TEXT) FROM anon, authenticated, PUBLIC;
GRANT EXECUTE ON FUNCTION hr_delete_unapproved_chunks(UUID, TEXT) TO service_role;

-- Verify function created
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'hr_delete_unapproved_chunks'
  ) THEN
    RAISE NOTICE '✓ hr_delete_unapproved_chunks created';
  ELSE
    RAISE EXCEPTION '✗ hr_delete_unapproved_chunks not created';
  END IF;
END $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- UPDATE APPROVAL FUNCTION WITH ADVISORY LOCKING
-- ═══════════════════════════════════════════════════════════════════════════
--
-- CRITICAL: The approval function must acquire the advisory lock WITHIN
-- the same transaction that validates content and inserts the approval.
-- A standalone lock RPC is useless because the lock releases when that
-- RPC's transaction ends.
--
-- This update adds:
-- 1. Advisory lock acquisition before content validation
-- 2. Serialization with concurrent sync operations
--
-- ═══════════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION hr_approve_knowledge_page(
  p_admin TEXT,
  p_page_ids UUID[],
  p_content_hashes TEXT[]
)
RETURNS JSONB
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public
AS $fn$
DECLARE
  v_count INT := 0;
  v_i INT;
  v_page_id UUID;
  v_hash TEXT;
  v_current_hash TEXT;
  v_classification TEXT;
  v_is_excluded BOOLEAN;
  v_sync_status TEXT;
  v_sensitivity TEXT;
BEGIN
  -- 1. Verify admin authorization
  IF NOT public.hr_is_authorized_admin(p_admin) THEN
    RETURN jsonb_build_object('error', 'Not authorized', 'approved', 0);
  END IF;

  -- 2. Validate input arrays
  IF p_page_ids IS NULL OR p_content_hashes IS NULL
     OR array_length(p_page_ids, 1) IS NULL
     OR array_length(p_page_ids, 1) != array_length(p_content_hashes, 1) THEN
    RETURN jsonb_build_object('error', 'page_ids and content_hashes must be non-empty arrays of equal length', 'approved', 0);
  END IF;

  IF array_length(p_page_ids, 1) > 100 THEN
    RETURN jsonb_build_object('error', 'Maximum 100 pages per approval batch', 'approved', 0);
  END IF;

  -- 3. Approve each page individually
  FOR v_i IN 1..array_length(p_page_ids, 1) LOOP
    v_page_id := p_page_ids[v_i];
    v_hash := p_content_hashes[v_i];

    -- ═══════════════════════════════════════════════════════════════════
    -- CONCURRENCY: Acquire advisory lock for this page BEFORE validation
    -- This serializes with hr_delete_unapproved_chunks in the sync engine
    -- ═══════════════════════════════════════════════════════════════════
    PERFORM pg_advisory_xact_lock(
      hashtext('hr_page_sync'),      -- namespace (int4)
      hashtext(v_page_id::text)      -- key (int4)
    );

    -- Fetch current page state (now protected by lock)
    SELECT content_hash, access_classification, is_excluded, sync_status, sensitivity_watermark
    INTO v_current_hash, v_classification, v_is_excluded, v_sync_status, v_sensitivity
    FROM public.hr_knowledge_pages WHERE id = v_page_id;

    -- Skip: page not found
    IF v_current_hash IS NULL THEN CONTINUE; END IF;

    -- Reject: not employee_safe (personalized uses grants, not approval)
    IF v_classification != 'employee_safe' THEN CONTINUE; END IF;

    -- Reject: excluded, revoked, quarantined, or sensitivity-watermarked
    IF v_is_excluded OR v_sync_status IN ('revoked', 'excluded') OR v_sensitivity IS NOT NULL THEN CONTINUE; END IF;

    -- Reject: stale hash (content changed since admin reviewed)
    IF v_current_hash != v_hash THEN CONTINUE; END IF;

    -- Reject: not yet synced
    IF v_sync_status != 'synced' THEN CONTINUE; END IF;

    -- ═══════════════════════════════════════════════════════════════════
    -- IMMUTABILITY CHECK: Verify chunks exist for this content hash
    -- This ensures we're approving content that actually exists
    -- ═══════════════════════════════════════════════════════════════════
    IF NOT EXISTS (
      SELECT 1 FROM hr_knowledge_chunks
      WHERE page_id = v_page_id AND page_content_hash = v_hash
    ) THEN
      -- Content not synced or was deleted - cannot approve missing content
      CONTINUE;
    END IF;

    -- Revoke prior approval for this page (if any)
    UPDATE public.hr_page_approvals
    SET revoked_at = NOW(), revoked_by = p_admin
    WHERE knowledge_page_id = v_page_id AND revoked_at IS NULL;

    -- Create new approval for the current content version
    -- valid_from defaults to current policy date (required NOT NULL after migration 015)
    INSERT INTO public.hr_page_approvals (knowledge_page_id, approved_content_hash, approved_by, valid_from)
    VALUES (v_page_id, v_hash, p_admin, hr_policy_date())
    ON CONFLICT (knowledge_page_id, approved_content_hash) DO UPDATE
      SET revoked_at = NULL, revoked_by = NULL, approved_at = NOW(), approved_by = p_admin;

    -- Audit
    INSERT INTO public.hr_audit_events (
      event_type, actor_type, actor_id, target_type, target_id,
      action, outcome, metadata
    ) VALUES (
      'PAGE_APPROVAL', 'human', p_admin, 'knowledge_page', v_page_id::text,
      'approve_knowledge_page', 'success',
      jsonb_build_object('content_hash', v_hash)
    );

    v_count := v_count + 1;
  END LOOP;

  RETURN jsonb_build_object('error', NULL, 'approved', v_count);
END; $fn$;

-- Reaffirm permissions (unchanged)
REVOKE EXECUTE ON FUNCTION hr_approve_knowledge_page(TEXT, UUID[], TEXT[]) FROM anon, authenticated, PUBLIC;
GRANT EXECUTE ON FUNCTION hr_approve_knowledge_page(TEXT, UUID[], TEXT[]) TO service_role;
REVOKE EXECUTE ON FUNCTION hr_approve_knowledge_page(TEXT, UUID[], TEXT[]) FROM hr_reader;

-- Verify approval function updated
DO $$
DECLARE
  v_fn_src TEXT;
BEGIN
  SELECT prosrc INTO v_fn_src
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public' AND p.proname = 'hr_approve_knowledge_page';

  IF v_fn_src LIKE '%pg_advisory_xact_lock%' THEN
    RAISE NOTICE '✓ hr_approve_knowledge_page updated with advisory locking';
  ELSE
    RAISE EXCEPTION '✗ hr_approve_knowledge_page missing advisory locking';
  END IF;

  IF v_fn_src LIKE '%hr_knowledge_chunks%' THEN
    RAISE NOTICE '✓ hr_approve_knowledge_page validates chunk existence';
  ELSE
    RAISE EXCEPTION '✗ hr_approve_knowledge_page missing chunk validation';
  END IF;
END $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- END OF MIGRATION 021
-- ═══════════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════════════════════
-- FINAL TRANSACTION VERIFICATION AND COMMIT
-- ═══════════════════════════════════════════════════════════════════════════

DO $$
DECLARE
  v_retrieve_correct BOOLEAN;
  v_delete_exists BOOLEAN;
  v_approve_locked BOOLEAN;
BEGIN
  -- Verify hr_retrieve_knowledge_v3 uses chunk.page_content_hash
  SELECT prosrc LIKE '%a.approved_content_hash = c.page_content_hash%'
  INTO v_retrieve_correct
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public' AND p.proname = 'hr_retrieve_knowledge_v3';

  IF NOT v_retrieve_correct THEN
    RAISE EXCEPTION 'VERIFICATION FAILED: hr_retrieve_knowledge_v3 not updated correctly';
  END IF;

  -- Verify hr_delete_unapproved_chunks exists
  SELECT EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'hr_delete_unapproved_chunks'
  ) INTO v_delete_exists;

  IF NOT v_delete_exists THEN
    RAISE EXCEPTION 'VERIFICATION FAILED: hr_delete_unapproved_chunks not created';
  END IF;

  -- Verify hr_approve_knowledge_page has advisory locking
  SELECT prosrc LIKE '%pg_advisory_xact_lock%'
  INTO v_approve_locked
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public' AND p.proname = 'hr_approve_knowledge_page';

  IF NOT v_approve_locked THEN
    RAISE EXCEPTION 'VERIFICATION FAILED: hr_approve_knowledge_page missing advisory locking';
  END IF;

  RAISE NOTICE '';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'ALL VERIFICATION CHECKS PASSED';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
END $$;

-- Explicit transaction commit
COMMIT;

-- Post-commit confirmation (outside transaction)
DO $$
BEGIN
  RAISE NOTICE '';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE '✓ MIGRATION 021 COMPLETE';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'Next: Execute scripts/021-post-migration-verification.sql';
  RAISE NOTICE '';
END $$;
