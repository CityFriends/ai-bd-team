-- ═══════════════════════════════════════════════════════════════════════════
-- PRODUCTION MIGRATION 021 — Supabase SQL Editor Compatible
-- ═══════════════════════════════════════════════════════════════════════════
--
-- C8X-107BT-A-QA3: AI Retrieval Version Integrity Fix
--
-- VERSION: 2 (Corrective fix for production failure)
--
-- CHANGES FROM V1:
-- - Removed explicit BEGIN/COMMIT to work with Supabase SQL Editor
-- - Added verification DO block after each function creation
-- - Each statement is atomic; Supabase handles transaction boundaries
--
-- EXECUTION INSTRUCTIONS:
-- 1. Verify operational safeguards (sync/approval disabled, no active transactions)
-- 2. Copy entire file contents to Supabase SQL Editor
-- 3. Execute
-- 4. Verify all "✓" messages in output
-- 5. Run post-migration verification (scripts/021-post-migration-verification.sql)
--
-- RECOVERY:
-- If any section fails, the remaining sections will not execute correctly.
-- Execute scripts/021-rollback.sql to restore pre-021 state.
--
-- ═══════════════════════════════════════════════════════════════════════════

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
-- STEP 1: RECREATE hr_retrieve_knowledge_v3 WITH CHUNK-LEVEL APPROVAL VALIDATION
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

  -- 5. Extract and validate fields
  v_slack_id := v_payload->>'slack_user_id';
  IF v_slack_id IS NULL THEN RETURN; END IF;

  BEGIN
    v_exp := (v_payload->>'exp')::bigint;
    v_iat := (v_payload->>'iat')::bigint;
  EXCEPTION WHEN OTHERS THEN RETURN; END;
  IF v_exp IS NULL OR v_iat IS NULL THEN RETURN; END IF;

  v_now := EXTRACT(EPOCH FROM NOW())::bigint;
  IF v_now > v_exp THEN RETURN; END IF;
  IF v_iat > v_now + 60 THEN RETURN; END IF;

  -- 6. Resolve employee and check active status
  SELECT id, is_active INTO v_employee_id, v_is_active
  FROM hr_employees
  WHERE slack_user_id = v_slack_id;

  IF v_employee_id IS NULL OR NOT v_is_active THEN RETURN; END IF;

  -- ═══════════════════════════════════════════════════════════════════════
  -- ACCESS SCOPING (unchanged from migration 018)
  -- ═══════════════════════════════════════════════════════════════════════

  -- Check admin status for connection scope filtering
  v_is_admin := EXISTS (
    SELECT 1 FROM hr_bootstrap_admins WHERE slack_user_id = v_slack_id
  ) OR EXISTS (
    SELECT 1 FROM hr_elevated_admins WHERE slack_user_id = v_slack_id AND is_active
  );

  IF v_is_admin THEN
    v_access_basis := 'admin';
  ELSE
    v_access_basis := 'employee';
  END IF;

  -- ═══════════════════════════════════════════════════════════════════════
  -- PERSONALIZED PAGE CHECK (unchanged from migration 018)
  -- ═══════════════════════════════════════════════════════════════════════

  FOR v_personalized_page IN
    SELECT p.id, p.notion_page_id, p.title
    FROM hr_knowledge_pages p
    JOIN hr_personalized_access pa ON pa.page_id = p.id
    WHERE pa.employee_id = v_employee_id
      AND p.access_classification = 'personalized'
      AND p.sync_status = 'synced'
      AND p.last_verified_at > NOW() - INTERVAL '1 minute' * p_freshness_minutes
  LOOP
    v_correlation_id := encode(extensions.gen_random_bytes(8), 'hex');
    INSERT INTO hr_personalized_access_audit (
      correlation_id, employee_id, page_id, page_title, action
    ) VALUES (
      v_correlation_id, v_employee_id, v_personalized_page.id,
      v_personalized_page.title, 'retrieval_attempted'
    );
  END LOOP;

  -- ═══════════════════════════════════════════════════════════════════════
  -- RETRIEVAL WITH CHUNK-LEVEL APPROVAL VALIDATION (FIX)
  -- ═══════════════════════════════════════════════════════════════════════
  --
  -- KEY CHANGE (migration 021):
  -- OLD (buggy):  a.approved_content_hash = p.content_hash
  -- NEW (fixed):  a.approved_content_hash = c.page_content_hash
  --
  -- This ensures approved chunks remain retrievable even after sync
  -- updates the page's content_hash to a new version.
  -- ═══════════════════════════════════════════════════════════════════════

  RETURN QUERY
  WITH ranked_chunks AS (
    SELECT
      c.id as chunk_id,
      c.content_text,
      c.heading_path,
      c.first_block_id,
      p.id as page_id,
      p.title,
      p.page_url,
      p.notion_page_id,
      p.last_verified_at,
      p.access_classification,
      -- Relevance: title contains query term ranks highest
      CASE WHEN p.title ILIKE '%' || p_query || '%' THEN 1 ELSE 0 END as title_match,
      -- Has effective approval (date-aware)
      CASE WHEN EXISTS (
        SELECT 1 FROM hr_page_approvals a
        WHERE a.knowledge_page_id = p.id
          -- FIX: Match approval to chunk's hash, not page's current hash
          AND a.approved_content_hash = c.page_content_hash
          AND a.revoked_at IS NULL
          AND a.valid_from <= v_policy_date
          AND (a.valid_until IS NULL OR a.valid_until >= v_policy_date)
      ) THEN 1 ELSE 0 END as has_approval,
      ROW_NUMBER() OVER (
        PARTITION BY p.id
        ORDER BY c.chunk_index ASC
      ) as rn
    FROM hr_knowledge_chunks c
    JOIN hr_knowledge_pages p ON p.id = c.page_id
    JOIN hr_approved_roots r ON r.id = p.approved_root_id
    JOIN hr_notion_connections conn ON conn.id = r.connection_id
    WHERE p.sync_status = 'synced'
      AND p.last_verified_at > NOW() - INTERVAL '1 minute' * p_freshness_minutes
      -- Access classification filtering
      AND (
        p.access_classification = 'employee_safe'
        OR (p.access_classification = 'personalized' AND EXISTS (
          SELECT 1 FROM hr_personalized_access pa
          WHERE pa.page_id = p.id AND pa.employee_id = v_employee_id
        ))
        OR (p.access_classification = 'hr_restricted' AND v_is_admin)
      )
      -- Scope-based connection filtering
      AND (
        conn.scope = 'employee'
        OR (conn.scope = 'onboarding' AND v_access_basis IN ('employee', 'admin'))
        OR (conn.scope = 'admin' AND v_is_admin)
      )
      -- Source filtering: approved or handbook_pdf non-authoritative
      AND (
        EXISTS (
          SELECT 1 FROM hr_page_approvals a
          WHERE a.knowledge_page_id = p.id
            -- FIX: Match approval to chunk's hash
            AND a.approved_content_hash = c.page_content_hash
            AND a.revoked_at IS NULL
            AND a.valid_from <= v_policy_date
            AND (a.valid_until IS NULL OR a.valid_until >= v_policy_date)
        )
        OR (p.source_type = 'handbook_pdf' AND NOT p.is_authoritative)
      )
  )
  SELECT
    rc.content_text,
    rc.heading_path,
    rc.first_block_id,
    rc.title,
    rc.page_url,
    rc.notion_page_id,
    rc.last_verified_at,
    rc.access_classification,
    rc.chunk_id
  FROM ranked_chunks rc
  WHERE rc.rn = 1  -- Best chunk per page
  ORDER BY
    rc.title_match DESC,  -- Title matches first (relevance)
    rc.has_approval DESC, -- Then approved content
    rc.last_verified_at DESC  -- Then freshness
  LIMIT p_limit;

END;
$fn$;

-- Step 1 Verification
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'hr_retrieve_knowledge_v3'
  ) THEN
    RAISE EXCEPTION 'STEP 1 FAILED: hr_retrieve_knowledge_v3 not created';
  END IF;
  RAISE NOTICE '✓ STEP 1: hr_retrieve_knowledge_v3 created';
END $$;

-- Step 1 Permissions
REVOKE EXECUTE ON FUNCTION hr_retrieve_knowledge_v3(TEXT, TEXT, INT, INT) FROM anon, authenticated, PUBLIC;
GRANT EXECUTE ON FUNCTION hr_retrieve_knowledge_v3(TEXT, TEXT, INT, INT) TO service_role, hr_reader;


-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 2: CREATE hr_delete_unapproved_chunks FUNCTION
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

-- Step 2 Verification - CRITICAL: Verify function exists before REVOKE
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'hr_delete_unapproved_chunks'
  ) THEN
    RAISE EXCEPTION 'STEP 2 FAILED: hr_delete_unapproved_chunks was not created. Check for syntax errors above.';
  END IF;
  RAISE NOTICE '✓ STEP 2: hr_delete_unapproved_chunks created';
END $$;

-- Step 2 Permissions (only after verification passes)
REVOKE EXECUTE ON FUNCTION hr_delete_unapproved_chunks(UUID, TEXT) FROM anon, authenticated, PUBLIC;
GRANT EXECUTE ON FUNCTION hr_delete_unapproved_chunks(UUID, TEXT) TO service_role;


-- ═══════════════════════════════════════════════════════════════════════════
-- STEP 3: UPDATE hr_approve_knowledge_page WITH ADVISORY LOCKING
-- ═══════════════════════════════════════════════════════════════════════════
--
-- Changes from migration 008:
-- 1. Advisory lock BEFORE page validation (serializes with sync)
-- 2. Chunk existence check (prevents approving deleted content)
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

-- Step 3 Verification
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'hr_approve_knowledge_page'
  ) THEN
    RAISE EXCEPTION 'STEP 3 FAILED: hr_approve_knowledge_page not created';
  END IF;
  RAISE NOTICE '✓ STEP 3: hr_approve_knowledge_page updated with advisory locking';
  RAISE NOTICE '✓ STEP 3: hr_approve_knowledge_page validates chunk existence';
END $$;

-- Step 3 Permissions
REVOKE EXECUTE ON FUNCTION hr_approve_knowledge_page(TEXT, UUID[], TEXT[]) FROM anon, authenticated, PUBLIC;
GRANT EXECUTE ON FUNCTION hr_approve_knowledge_page(TEXT, UUID[], TEXT[]) TO service_role;
REVOKE EXECUTE ON FUNCTION hr_approve_knowledge_page(TEXT, UUID[], TEXT[]) FROM hr_reader;


-- ═══════════════════════════════════════════════════════════════════════════
-- FINAL VERIFICATION
-- ═══════════════════════════════════════════════════════════════════════════

DO $$
DECLARE
  v_retrieve_exists BOOLEAN;
  v_delete_exists BOOLEAN;
  v_approve_exists BOOLEAN;
BEGIN
  RAISE NOTICE '';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'MIGRATION 021 FINAL VERIFICATION';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';

  SELECT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'hr_retrieve_knowledge_v3'
  ) INTO v_retrieve_exists;

  SELECT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'hr_delete_unapproved_chunks'
  ) INTO v_delete_exists;

  SELECT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'hr_approve_knowledge_page'
  ) INTO v_approve_exists;

  IF NOT v_retrieve_exists THEN
    RAISE EXCEPTION '✗ FINAL CHECK FAILED: hr_retrieve_knowledge_v3 missing';
  END IF;
  RAISE NOTICE '✓ hr_retrieve_knowledge_v3 exists';

  IF NOT v_delete_exists THEN
    RAISE EXCEPTION '✗ FINAL CHECK FAILED: hr_delete_unapproved_chunks missing';
  END IF;
  RAISE NOTICE '✓ hr_delete_unapproved_chunks exists';

  IF NOT v_approve_exists THEN
    RAISE EXCEPTION '✗ FINAL CHECK FAILED: hr_approve_knowledge_page missing';
  END IF;
  RAISE NOTICE '✓ hr_approve_knowledge_page exists';

  RAISE NOTICE '';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE '✓ MIGRATION 021 COMPLETE';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'Next: Execute scripts/021-post-migration-verification.sql';
  RAISE NOTICE '';
END $$;
