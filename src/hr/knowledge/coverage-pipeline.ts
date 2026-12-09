/**
 * Coverage Pipeline (C8X-107BK) — extraction, indexing, review, approval
 *
 * Orchestrates the 38-page full knowledge coverage per group:
 *
 *   resolve  → map manifest titles to hr_knowledge_pages rows (read-only)
 *   extract  → deep Notion extraction + staging via stagePageVersion
 *              (dry-run by default; execute holds the sync lease, sequential)
 *   review   → build a review packet: staged hash, chunk count, sensitive-term
 *              flags, future approvals, and a digest-protected BatchManifest
 *   approve  → approveCoveragePages (RISK-01 guard) with the reviewed packet
 *
 * Indexing: chunks are written to hr_knowledge_chunks, which the keyword
 * search (tsvector/trigram, migrations 017–018) indexes on write. No separate
 * indexing step exists or is needed.
 *
 * Never grants employee access. Never enables HR_NOTION_SYNC_ENABLED or
 * HR_APPROVAL_ACTIONS_ENABLED.
 */
import type { SupabaseClient } from '@supabase/supabase-js';
import { createBatchManifest } from '../notion/batch-manifest.js';
import type { BatchManifest } from '../notion/publication-types.js';
import { acquireSyncLease, releaseSyncLease, renewSyncLease } from '../notion/sync-lease.js';
import { planPageVersion, stagePageVersion, type StageResult } from '../notion/sync-engine.js';
import { fetchPageBlocks, type ExtractionCompleteness } from '../notion/api-client.js';
import { COVERAGE_MANIFEST, type CoveragePage, type ProcessingGroup } from './coverage-manifest.js';
import type { ReviewedPage } from './coverage-approval.js';

export interface ResolvedPage {
  manifest: CoveragePage;
  knowledgePageId: string;
  notionPageId: string;
  connectionId: string;
  currentHash: string | null;
}

export interface ResolveIssue {
  title: string;
  issue: 'MISSING_PAGE' | 'DUPLICATE_TITLE' | 'ID_MISMATCH';
}

export function groupPages(group: ProcessingGroup): CoveragePage[] {
  return COVERAGE_MANIFEST.filter((p) => p.group === group);
}

/** Resolve manifest pages to database rows by exact title (read-only). */
export async function resolveGroup(
  db: SupabaseClient,
  group: ProcessingGroup
): Promise<{ pages: ResolvedPage[]; issues: ResolveIssue[] }> {
  const manifest = groupPages(group);
  const { data, error } = await db
    .from('hr_knowledge_pages')
    .select('id, title, notion_page_id, connection_id, content_hash')
    .in(
      'title',
      manifest.map((p) => p.title)
    );
  if (error) throw new Error(`page lookup failed: ${error.message}`);

  const rows = (data ?? []) as Array<Record<string, string | null>>;
  const pages: ResolvedPage[] = [];
  const issues: ResolveIssue[] = [];

  for (const m of manifest) {
    const matches = rows.filter((r) => r.title === m.title);
    if (matches.length === 0) {
      issues.push({ title: m.title, issue: 'MISSING_PAGE' });
      continue;
    }
    if (matches.length > 1) {
      issues.push({ title: m.title, issue: 'DUPLICATE_TITLE' });
      continue;
    }
    const r = matches[0];
    if (m.knowledgePageId && r.id !== m.knowledgePageId) {
      issues.push({ title: m.title, issue: 'ID_MISMATCH' });
      continue;
    }
    pages.push({
      manifest: m,
      knowledgePageId: r.id as string,
      notionPageId: r.notion_page_id as string,
      connectionId: r.connection_id as string,
      currentHash: r.content_hash,
    });
  }
  return { pages, issues };
}

export interface ExtractionReportRow {
  title: string;
  previousHash: string | null;
  newHash: string;
  chunkCount: number;
  charCount: number;
  changed: boolean;
  staged?: StageResult;
  error?: string;
  /** Deepest nesting level visited in Notion (page root children = 0). */
  maxDepthVisited?: number;
  /** Content-bearing blocks without extractable text, by type. Reviewer must check these in Notion. */
  nonTextBlocks?: Record<string, number>;
}

/**
 * Coverage extraction follows nesting far deeper than routine sync (default 5).
 * Anything not captured — a subtree beyond this depth, a failed table, a
 * child database, or a fetcher that cannot report completeness — fails the
 * page closed. Nothing is omitted silently.
 */
export const COVERAGE_MAX_DEPTH = 100;
const FAIL_CLOSED_BLOCK_TYPES = ['child_database', 'unsupported'];

export function assertExtractionComplete(completeness: ExtractionCompleteness | undefined): void {
  if (!completeness) throw new Error('INCOMPLETE_EXTRACTION: fetcher did not report completeness');
  if (completeness.truncatedBlockIds.length) {
    throw new Error(
      `INCOMPLETE_EXTRACTION: ${completeness.truncatedBlockIds.length} subtree(s) beyond depth ${COVERAGE_MAX_DEPTH}`
    );
  }
  if (completeness.failedTableIds.length) {
    throw new Error(
      `INCOMPLETE_EXTRACTION: ${completeness.failedTableIds.length} table(s) could not be extracted`
    );
  }
  const blocked = FAIL_CLOSED_BLOCK_TYPES.filter((t) => completeness.nonTextBlocks[t]);
  if (blocked.length) {
    throw new Error(
      `INCOMPLETE_EXTRACTION: content not extractable as text: ${blocked.join(', ')}`
    );
  }
}

export type BlockFetcher = typeof fetchPageBlocks;

/**
 * Extract a group. dryRun=true: Notion read + plan only, no database writes.
 * dryRun=false: holds the hr_wiki_sync lease (excludes the sync scheduler and
 * any other worker — RISK-02), stages pages strictly one at a time, and stops
 * at the first integrity failure.
 */
export async function extractGroup(
  db: SupabaseClient,
  pages: readonly ResolvedPage[],
  notionToken: string,
  opts: { dryRun: boolean; fetcher?: BlockFetcher }
): Promise<ExtractionReportRow[]> {
  const fetcher = opts.fetcher ?? fetchPageBlocks;
  const report: ExtractionReportRow[] = [];

  const lease = opts.dryRun ? null : await acquireSyncLease(db);
  if (!opts.dryRun && !lease) {
    throw new Error(
      'Sync lease is held by another worker; refusing to stage concurrently (RISK-02)'
    );
  }

  try {
    for (const p of pages) {
      const row: ExtractionReportRow = {
        title: p.manifest.title,
        previousHash: p.currentHash,
        newHash: '',
        chunkCount: 0,
        charCount: 0,
        changed: false,
      };
      try {
        const { text, blocks, completeness } = await fetcher(
          p.connectionId,
          notionToken,
          p.notionPageId,
          COVERAGE_MAX_DEPTH
        );
        row.maxDepthVisited = completeness?.maxDepthVisited;
        row.nonTextBlocks = completeness?.nonTextBlocks;
        assertExtractionComplete(completeness);
        const plan = planPageVersion(text, blocks);
        Object.assign(row, {
          newHash: plan.hash,
          chunkCount: plan.chunks.length,
          charCount: plan.charCount,
          changed: plan.hash !== p.currentHash,
        });
        if (!opts.dryRun) {
          if (lease && !(await renewSyncLease(db, lease))) {
            throw new Error('Sync lease lost; stopping');
          }
          row.staged = await stagePageVersion(db, p.knowledgePageId, text, blocks);
        }
      } catch (err) {
        row.error = err instanceof Error ? err.message : String(err);
        report.push(row);
        if (!opts.dryRun) break; // stop at first failure when writing
        continue;
      }
      report.push(row);
    }
  } finally {
    if (lease) await releaseSyncLease(db, lease);
  }
  return report;
}

/** Terms that require reviewer attention. Flags only; never blocks or edits. */
const SENSITIVE_TERMS = [
  'salary',
  'compensation',
  'ssn',
  'social security',
  'disciplin',
  'terminat',
  'diagnos',
  'medical condition',
  'immigration',
  'visa status',
  'home address',
  'bank account',
  'routing number',
  'password',
];

export function scanSensitiveTerms(text: string): string[] {
  const lower = text.toLowerCase();
  return SENSITIVE_TERMS.filter((t) => lower.includes(t));
}

export interface ReviewPacketPage extends ReviewedPage {
  notionPageId: string;
  group: ProcessingGroup;
  approvalMode: CoveragePage['approvalMode'];
  sensitivity: CoveragePage['sensitivity'];
  charCount: number;
  sensitiveTerms: string[];
  futureApprovals: number;
  notes?: string;
}

export interface ReviewPacket {
  workstream: 'C8X-107BK';
  group: ProcessingGroup;
  generatedAt: string;
  pages: ReviewPacketPage[];
  /** Digest-protected manifest; the reviewer attests to manifest.manifestDigest */
  manifest: BatchManifest;
}

/** Build the review packet from STAGED database state (read-only). */
export async function buildReviewPacket(
  db: SupabaseClient,
  group: ProcessingGroup,
  pages: readonly ResolvedPage[],
  policyDate: string
): Promise<ReviewPacket> {
  const out: ReviewPacketPage[] = [];
  for (const p of pages) {
    if (!p.currentHash) throw new Error(`${p.manifest.title}: no staged content hash`);
    const { data: chunks, error } = await db
      .from('hr_knowledge_chunks')
      .select('content_text')
      .eq('page_id', p.knowledgePageId)
      .eq('page_content_hash', p.currentHash);
    if (error) throw new Error(`${p.manifest.title}: chunk read failed: ${error.message}`);
    const text = ((chunks ?? []) as Array<{ content_text: string }>)
      .map((c) => c.content_text)
      .join('\n');

    const { count, error: fErr } = await db
      .from('hr_page_approvals')
      .select('id', { count: 'exact', head: true })
      .eq('knowledge_page_id', p.knowledgePageId)
      .is('revoked_at', null)
      .gt('valid_from', policyDate);
    if (fErr) throw new Error(`${p.manifest.title}: approval read failed: ${fErr.message}`);

    out.push({
      knowledgePageId: p.knowledgePageId,
      notionPageId: p.notionPageId,
      title: p.manifest.title,
      contentHash: p.currentHash,
      chunkCount: (chunks ?? []).length,
      group,
      approvalMode: p.manifest.approvalMode,
      sensitivity: p.manifest.sensitivity,
      charCount: text.length,
      sensitiveTerms: scanSensitiveTerms(text),
      futureApprovals: count ?? 0,
      notes: p.manifest.notes,
    });
  }

  return {
    workstream: 'C8X-107BK',
    group,
    generatedAt: new Date().toISOString(),
    pages: out,
    manifest: createBatchManifest(
      out.map((p) => ({
        knowledgePageId: p.knowledgePageId,
        notionPageId: p.notionPageId,
        title: p.title,
        contentHash: p.contentHash,
      }))
    ),
  };
}

/**
 * Split a packet into approval units: one batch of batch-eligible pages with
 * no future approvals, plus one individual unit per remaining page.
 */
export function planApprovalUnits(packet: ReviewPacket): {
  batch: ReviewPacketPage[];
  individual: ReviewPacketPage[];
} {
  const batch: ReviewPacketPage[] = [];
  const individual: ReviewPacketPage[] = [];
  for (const p of packet.pages) {
    const batchable =
      p.approvalMode === 'batch' && p.sensitivity !== 'sensitive' && p.futureApprovals === 0;
    (batchable ? batch : individual).push(p);
  }
  return { batch, individual };
}
