-- ═══════════════════════════════════════════════════════════════════════════
-- Migration 022: Preserve scheduled future approvals on page approval (RISK-01)
-- ═══════════════════════════════════════════════════════════════════════════
--
-- STATUS: PREPARED — NOT APPLIED. Requires explicit project owner authorization,
-- CI database verification, pre/post verification SQL, and must not run during
-- sync or approval activity. Depends on migration 021 being APPLIED.
--
-- Change: hr_approve_knowledge_page revoked ALL non-revoked approvals for a page,
-- including approvals scheduled for a future valid_from (e.g. the 2027-01-01
-- PTO version). This migration restricts revocation to approvals already in
-- effect (valid_from <= hr_policy_date()). The function is otherwise IDENTICAL to
-- migration 021 (generated from it; diff is the single WHERE clause).
--
-- Rollback: scripts/022-rollback.sql restores the migration 021 definition.
--
-- Verification (read-only):
--   SELECT prosrc LIKE '%valid_from <= hr_policy_date()%' AS risk01_fixed
--   FROM pg_proc WHERE proname = 'hr_approve_knowledge_page';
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

    -- Revoke prior CURRENT/PAST approvals for this page (if any).
    -- RISK-01 (migration 022): scheduled FUTURE approvals (valid_from after the
    -- policy date) are preserved. They were created by the date-aware workflow
    -- and must only be revoked explicitly.
    UPDATE public.hr_page_approvals
    SET revoked_at = NOW(), revoked_by = p_admin
    WHERE knowledge_page_id = v_page_id AND revoked_at IS NULL
      AND valid_from <= hr_policy_date();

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
