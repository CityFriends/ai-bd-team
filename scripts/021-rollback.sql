-- ═══════════════════════════════════════════════════════════════════════════════
-- Migration 021 Rollback
-- C8X-107BT-A-QA3: AI Retrieval Version Integrity Fix
-- ═══════════════════════════════════════════════════════════════════════════════
--
-- ROLLBACK: Restores hr_retrieve_knowledge_v3 to the migration 018 hotfix version
--           which uses page.content_hash instead of chunk.page_content_hash.
--
--           Also restores hr_approve_knowledge_page to migration 008 version
--           (without advisory locking).
--
-- WARNING: Rolling back will reintroduce the bug where retrieval fails after
--          sync updates page.content_hash, even though approved chunks exist.
--
--          Rolling back also removes concurrency protection between sync
--          and approval operations.
--
-- Use this ONLY if migration 021 causes unexpected issues.
--
-- ═══════════════════════════════════════════════════════════════════════════════

-- ═══════════════════════════════════════════════════════════════════════════════
-- STEP 1: DROP ATOMIC DELETION FUNCTION
-- ═══════════════════════════════════════════════════════════════════════════════

DROP FUNCTION IF EXISTS hr_delete_unapproved_chunks(UUID, TEXT);

-- ═══════════════════════════════════════════════════════════════════════════════
-- STEP 2: RESTORE MIGRATION 018 VERSION OF hr_retrieve_knowledge_v3
-- ═══════════════════════════════════════════════════════════════════════════════
-- This restores the page-level hash check (the bug) that was present in migration 018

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

  -- ROLLBACK: Page-level hash check (migration 018 version)
  INSERT INTO _hr_retrieval_results_v3
  WITH matching_chunks AS (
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
      EXISTS(
        SELECT 1 FROM public.hr_page_approvals a
        WHERE a.knowledge_page_id = p.id
          AND a.approved_content_hash = p.content_hash  -- PAGE hash (rollback)
          AND a.revoked_at IS NULL
          AND a.valid_from <= v_policy_date
          AND (a.valid_until IS NULL OR a.valid_until >= v_policy_date)
      ) AS has_effective_approval,
      CASE WHEN LOWER(p.title) LIKE '%' || LOWER(p_query) || '%' THEN true ELSE false END AS title_matches_query,
      ROW_NUMBER() OVER (
        PARTITION BY p.id
        ORDER BY
          CASE WHEN c.heading_path IS NOT NULL AND array_length(c.heading_path, 1) > 0 THEN 0 ELSE 1 END,
          c.chunk_index
      ) AS chunk_rank
    FROM public.hr_knowledge_chunks c
    JOIN public.hr_knowledge_pages p ON c.page_id = p.id
    JOIN public.hr_approved_roots ar ON p.approved_root_id = ar.id
    JOIN public.hr_notion_connections conn ON p.connection_id = conn.id
    LEFT JOIN public.hr_knowledge_sources s ON p.source_id = s.id
    WHERE
      c.content_text ILIKE '%' || p_query || '%'
      AND p.sync_status = 'synced'
      AND NOT p.is_excluded
      AND p.last_verified_at > NOW() - make_interval(mins => p_freshness_minutes)
      AND conn.is_active
      AND ar.is_active
      AND ar.connection_id = conn.id
      AND p.access_classification = ar.access_classification
      AND ((conn.scope = 'employee'   AND p.access_classification = 'employee_safe')
        OR (conn.scope = 'onboarding' AND p.access_classification = 'personalized')
        OR (conn.scope = 'admin'      AND p.access_classification = 'hr_restricted'))
      AND (s.id IS NULL OR s.approval_status = 'approved')
      AND (s.id IS NULL OR s.is_authoritative = false OR s.source_type = 'handbook_pdf')
      -- PAGE-LEVEL approval check (rollback)
      AND (
        p.access_classification != 'employee_safe'
        OR EXISTS(SELECT 1 FROM public.hr_page_approvals a
          WHERE a.knowledge_page_id = p.id
            AND a.approved_content_hash = p.content_hash  -- PAGE hash
            AND a.revoked_at IS NULL
            AND a.valid_from <= v_policy_date
            AND (a.valid_until IS NULL OR a.valid_until >= v_policy_date))
      )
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
    SELECT *
    FROM matching_chunks
    WHERE chunk_rank = 1
    ORDER BY
      title_matches_query DESC,
      has_effective_approval DESC,
      last_verified_at DESC
    LIMIT p_limit
  )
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

-- ═══════════════════════════════════════════════════════════════════════════════
-- STEP 3: RESTORE MIGRATION 008 VERSION OF hr_approve_knowledge_page
-- ═══════════════════════════════════════════════════════════════════════════════
-- This restores the approval function WITHOUT advisory locking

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

    -- Fetch current page state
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

    -- Revoke prior approval for this page (if any)
    UPDATE public.hr_page_approvals
    SET revoked_at = NOW(), revoked_by = p_admin
    WHERE knowledge_page_id = v_page_id AND revoked_at IS NULL;

    -- Create new approval for the current content version
    INSERT INTO public.hr_page_approvals (knowledge_page_id, approved_content_hash, approved_by)
    VALUES (v_page_id, v_hash, p_admin)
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

-- ═══════════════════════════════════════════════════════════════════════════════
-- STEP 4: RESTORE PERMISSIONS
-- ═══════════════════════════════════════════════════════════════════════════════

REVOKE EXECUTE ON FUNCTION hr_retrieve_knowledge_v3(TEXT, TEXT, INT, INT) FROM anon, authenticated, PUBLIC;
GRANT EXECUTE ON FUNCTION hr_retrieve_knowledge_v3(TEXT, TEXT, INT, INT) TO service_role, hr_reader;

REVOKE EXECUTE ON FUNCTION hr_approve_knowledge_page(TEXT, UUID[], TEXT[]) FROM anon, authenticated, PUBLIC;
GRANT EXECUTE ON FUNCTION hr_approve_knowledge_page(TEXT, UUID[], TEXT[]) TO service_role;
REVOKE EXECUTE ON FUNCTION hr_approve_knowledge_page(TEXT, UUID[], TEXT[]) FROM hr_reader;

-- ═══════════════════════════════════════════════════════════════════════════════
-- VERIFICATION
-- ═══════════════════════════════════════════════════════════════════════════════

DO $$
BEGIN
  RAISE NOTICE '';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'MIGRATION 021 ROLLBACK COMPLETE';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
  RAISE NOTICE 'hr_retrieve_knowledge_v3 restored to migration 018 version';
  RAISE NOTICE 'hr_approve_knowledge_page restored to migration 008 version';
  RAISE NOTICE 'hr_delete_unapproved_chunks dropped';
  RAISE NOTICE '';
  RAISE NOTICE 'WARNING: The page-level hash check bug is now reintroduced.';
  RAISE NOTICE 'Retrieval will fail after sync updates page.content_hash.';
  RAISE NOTICE '';
  RAISE NOTICE 'WARNING: Advisory locking is removed.';
  RAISE NOTICE 'Concurrent sync/approval operations may race.';
  RAISE NOTICE '═══════════════════════════════════════════════════════════════';
END $$;

-- ═══════════════════════════════════════════════════════════════════════════════
-- END OF ROLLBACK
-- ═══════════════════════════════════════════════════════════════════════════════
