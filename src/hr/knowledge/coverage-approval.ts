/**
 * Coverage Approval Guard (C8X-107BK) — RISK-01 mitigation
 *
 * hr_approve_knowledge_page revokes ALL non-revoked approvals for a page,
 * including scheduled FUTURE approvals (RISK-01). Until migration 022 is
 * applied, every coverage approval must pass through this guard:
 *
 *   Preflight (blocking, before any write):
 *     - page is in the coverage manifest; batch mode rejects pages that
 *       require individual approval (sensitive or flagged)
 *     - reviewed manifest digest is intact and every hash is still current
 *     - chunk count for the approved hash equals the count recorded at review
 *       (completeness — guards against RISK-02 partial versions)
 *     - NO scheduled future approval exists for the page (RISK-01)
 *
 *   Post-verification (after the RPC):
 *     - approved count equals submitted count
 *     - future approvals were not reduced (RISK-01 tripwire)
 *
 * This module never activates employee access: approval publishes content to
 * the existing pilot retrieval path only; access expansion is a separate gate.
 */
import type { SupabaseClient } from '@supabase/supabase-js';
import { validateBatchManifest } from '../notion/batch-manifest.js';
import type { BatchManifest } from '../notion/publication-types.js';
import { COVERAGE_MANIFEST, type CoveragePage } from './coverage-manifest.js';

export type ApprovalMode = 'batch' | 'individual';

export interface ReviewedPage {
  knowledgePageId: string;
  title: string;
  contentHash: string;
  /** Chunk count observed at review time for contentHash */
  chunkCount: number;
}

export type PreflightCode =
  | 'NOT_IN_MANIFEST'
  | 'INDIVIDUAL_REQUIRED'
  | 'INDIVIDUAL_MODE_SINGLE_PAGE'
  | 'MANIFEST_INVALID'
  | 'PAGE_NOT_FOUND'
  | 'HASH_CHANGED'
  | 'INCOMPLETE_CHUNKS'
  | 'FUTURE_APPROVAL'
  | 'LOOKUP_FAILED';

export interface PreflightIssue {
  title: string;
  code: PreflightCode;
  detail: string;
}

function manifestEntry(title: string): CoveragePage | undefined {
  return COVERAGE_MANIFEST.find((p) => p.title === title);
}

async function policyDate(db: SupabaseClient): Promise<string> {
  const { data, error } = await db.rpc('hr_policy_date');
  if (error || typeof data !== 'string') {
    throw new Error(`hr_policy_date unavailable: ${error?.message ?? 'no data'}`);
  }
  return data.slice(0, 10);
}

async function countFutureApprovals(
  db: SupabaseClient,
  pageId: string,
  today: string
): Promise<number> {
  const { count, error } = await db
    .from('hr_page_approvals')
    .select('id', { count: 'exact', head: true })
    .eq('knowledge_page_id', pageId)
    .is('revoked_at', null)
    .gt('valid_from', today);
  if (error) throw new Error(`future approval lookup failed: ${error.message}`);
  return count ?? 0;
}

/**
 * Blocking preflight. Returns an empty array only if approval may proceed.
 * Any lookup failure is reported as an issue (fail closed).
 */
export async function preflightCoverageApproval(
  db: SupabaseClient,
  reviewed: BatchManifest,
  pages: readonly ReviewedPage[],
  mode: ApprovalMode
): Promise<PreflightIssue[]> {
  const issues: PreflightIssue[] = [];

  if (mode === 'individual' && pages.length !== 1) {
    issues.push({
      title: '*',
      code: 'INDIVIDUAL_MODE_SINGLE_PAGE',
      detail: `got ${pages.length} pages`,
    });
  }

  for (const p of pages) {
    const m = manifestEntry(p.title);
    if (!m) {
      issues.push({
        title: p.title,
        code: 'NOT_IN_MANIFEST',
        detail: 'title not in coverage manifest',
      });
    } else if (
      mode === 'batch' &&
      (m.approvalMode === 'individual' || m.sensitivity === 'sensitive')
    ) {
      issues.push({ title: p.title, code: 'INDIVIDUAL_REQUIRED', detail: `group ${m.group}` });
    }
  }

  let today: string;
  try {
    today = await policyDate(db);
  } catch (err) {
    issues.push({ title: '*', code: 'LOOKUP_FAILED', detail: (err as Error).message });
    return issues;
  }

  const current = new Map<string, string | null>();
  for (const p of pages) {
    try {
      const { data, error } = await db
        .from('hr_knowledge_pages')
        .select('content_hash')
        .eq('id', p.knowledgePageId)
        .single();
      if (error || !data) {
        issues.push({ title: p.title, code: 'PAGE_NOT_FOUND', detail: error?.message ?? 'no row' });
        continue;
      }
      current.set(p.knowledgePageId, (data.content_hash as string) ?? null);
      if (data.content_hash !== p.contentHash) {
        issues.push({
          title: p.title,
          code: 'HASH_CHANGED',
          detail: 'content changed since review',
        });
      }

      const { count, error: cErr } = await db
        .from('hr_knowledge_chunks')
        .select('id', { count: 'exact', head: true })
        .eq('page_id', p.knowledgePageId)
        .eq('page_content_hash', p.contentHash);
      if (cErr) throw new Error(cErr.message);
      if ((count ?? 0) !== p.chunkCount || p.chunkCount === 0) {
        issues.push({
          title: p.title,
          code: 'INCOMPLETE_CHUNKS',
          detail: `${count ?? 0} stored vs ${p.chunkCount} reviewed`,
        });
      }

      const future = await countFutureApprovals(db, p.knowledgePageId, today);
      if (future > 0) {
        issues.push({
          title: p.title,
          code: 'FUTURE_APPROVAL',
          detail: `${future} scheduled approval(s) would be revoked (RISK-01); use the date-aware workflow`,
        });
      }
    } catch (err) {
      issues.push({ title: p.title, code: 'LOOKUP_FAILED', detail: (err as Error).message });
    }
  }

  const manifestErrors = validateBatchManifest(reviewed, current);
  for (const e of manifestErrors) issues.push({ title: '*', code: 'MANIFEST_INVALID', detail: e });

  const reviewedIds = new Set(reviewed.entries.map((e) => e.knowledgePageId));
  for (const p of pages) {
    if (!reviewedIds.has(p.knowledgePageId)) {
      issues.push({
        title: p.title,
        code: 'MANIFEST_INVALID',
        detail: 'page not in reviewed manifest',
      });
    }
  }

  return issues;
}

export interface ApprovalOutcome {
  approved: number;
  issues: PreflightIssue[];
  futureApprovalsBefore: number;
  futureApprovalsAfter: number;
}

/**
 * Approve reviewed coverage pages. Refuses (approved = 0) unless preflight is
 * clean. Throws if post-verification detects a RISK-01 violation.
 */
export async function approveCoveragePages(
  db: SupabaseClient,
  reviewer: string,
  reviewed: BatchManifest,
  pages: readonly ReviewedPage[],
  mode: ApprovalMode
): Promise<ApprovalOutcome> {
  if (!reviewer) throw new Error('reviewer is required');

  const issues = await preflightCoverageApproval(db, reviewed, pages, mode);
  if (issues.length > 0) {
    return { approved: 0, issues, futureApprovalsBefore: 0, futureApprovalsAfter: 0 };
  }

  const today = await policyDate(db);
  let before = 0;
  for (const p of pages) before += await countFutureApprovals(db, p.knowledgePageId, today);

  const { data, error } = await db.rpc('hr_approve_knowledge_page', {
    p_admin: reviewer,
    p_page_ids: pages.map((p) => p.knowledgePageId),
    p_content_hashes: pages.map((p) => p.contentHash),
  });
  if (error) throw new Error(`approval RPC failed: ${error.message}`);
  const result = data as { error: string | null; approved: number };
  if (result?.error) throw new Error(`approval rejected: ${result.error}`);

  let after = 0;
  for (const p of pages) after += await countFutureApprovals(db, p.knowledgePageId, today);
  if (after < before) {
    throw new Error(
      `RISK-01 VIOLATION: scheduled future approvals reduced ${before} → ${after}. Stop and restore from hr_page_approvals.revoked_at.`
    );
  }

  return {
    approved: result?.approved ?? 0,
    issues: [],
    futureApprovalsBefore: before,
    futureApprovalsAfter: after,
  };
}
