/**
 * RISK-01 mitigation: coverage approval guard.
 *
 * Demonstrates that approval through approveCoveragePages cannot revoke a
 * scheduled future approval, cannot batch-approve sensitive/flagged pages,
 * and cannot approve stale or incomplete versions.
 */
import { describe, it, expect, beforeEach } from 'vitest';
import type { SupabaseClient } from '@supabase/supabase-js';
import {
  approveCoveragePages,
  preflightCoverageApproval,
  type ReviewedPage,
} from '../knowledge/coverage-approval.js';
import { createBatchManifest } from '../notion/batch-manifest.js';

type Row = Record<string, unknown>;
const TODAY = '2026-12-07';

class FakeDb {
  pages: Row[] = [];
  chunks: Row[] = [];
  approvals: Row[] = [];
  rpcLog: string[] = [];
  /** Emulate the CURRENT (pre-022) RPC: revokes ALL non-revoked approvals */
  legacyRevokeAll = true;

  from(table: string) {
     
    const db = this;
    const preds: Array<(r: Row) => boolean> = [];
    let counting = false;
    const src = () =>
      table === 'hr_knowledge_pages'
        ? db.pages
        : table === 'hr_knowledge_chunks'
          ? db.chunks
          : db.approvals;
    const b = {
      select(_c: string, o?: { count?: string }) {
        counting = Boolean(o?.count);
        return b;
      },
      eq(k: string, v: unknown) {
        preds.push((r) => r[k] === v);
        return b;
      },
      is(k: string, v: unknown) {
        preds.push((r) => r[k] === v);
        return b;
      },
      gt(k: string, v: string) {
        preds.push((r) => String(r[k]) > v);
        return b;
      },
      async single() {
        const r = src().find((x) => preds.every((p) => p(x)));
        return r ? { data: r, error: null } : { data: null, error: { message: 'not found' } };
      },
      then(resolve: (v: unknown) => void) {
        const rows = src().filter((x) => preds.every((p) => p(x)));
        resolve(counting ? { count: rows.length, error: null } : { data: rows, error: null });
      },
    };
    return b;
  }

  async rpc(name: string, args: Row) {
    this.rpcLog.push(name);
    if (name === 'hr_policy_date') return { data: TODAY, error: null };
    if (name === 'hr_approve_knowledge_page') {
      const ids = args.p_page_ids as string[];
      const hashes = args.p_content_hashes as string[];
      ids.forEach((id, i) => {
        for (const a of this.approvals) {
          const isFuture = String(a.valid_from) > TODAY;
          if (
            a.knowledge_page_id === id &&
            a.revoked_at === null &&
            (this.legacyRevokeAll || !isFuture)
          ) {
            a.revoked_at = 'now';
          }
        }
        this.approvals.push({
          knowledge_page_id: id,
          approved_content_hash: hashes[i],
          revoked_at: null,
          valid_from: TODAY,
        });
      });
      return { data: { error: null, approved: ids.length }, error: null };
    }
    return { data: null, error: null };
  }
}

function page(id: string, title: string, hash: string, chunks = 2): ReviewedPage {
  return { knowledgePageId: id, title, contentHash: hash, chunkCount: chunks };
}

let db: FakeDb;
const client = () => db as unknown as SupabaseClient;

function seed(p: ReviewedPage, storedChunks = p.chunkCount) {
  db.pages.push({ id: p.knowledgePageId, content_hash: p.contentHash });
  for (let i = 0; i < storedChunks; i++) {
    db.chunks.push({
      page_id: p.knowledgePageId,
      page_content_hash: p.contentHash,
      chunk_index: i,
    });
  }
}

function manifestFor(ps: ReviewedPage[]) {
  return createBatchManifest(
    ps.map((p) => ({
      knowledgePageId: p.knowledgePageId,
      notionPageId: `n-${p.knowledgePageId}`,
      title: p.title,
      contentHash: p.contentHash,
    }))
  );
}

const HOLIDAYS = page('p-hol', 'Federal Holidays', 'h-hol');
const JURY = page('p-jury', 'Jury Duty', 'h-jury');
const ABUSE = page('p-abuse', 'Sick Leave Abuse', 'h-abuse');
const COMP = page('p-comp', 'Compensation Bands & Step Increases', 'h-comp');

beforeEach(() => {
  db = new FakeDb();
  [HOLIDAYS, JURY, ABUSE, COMP].forEach((p) => seed(p));
});

describe('RISK-01: preflight blocks unsafe approvals', () => {
  it('passes a clean routine batch', async () => {
    expect(
      await preflightCoverageApproval(
        client(),
        manifestFor([HOLIDAYS, JURY]),
        [HOLIDAYS, JURY],
        'batch'
      )
    ).toEqual([]);
  });

  it('blocks batch approval of a page with a scheduled future approval', async () => {
    db.approvals.push({
      knowledge_page_id: JURY.knowledgePageId,
      approved_content_hash: 'h-future',
      revoked_at: null,
      valid_from: '2027-01-01',
    });
    const issues = await preflightCoverageApproval(
      client(),
      manifestFor([HOLIDAYS, JURY]),
      [HOLIDAYS, JURY],
      'batch'
    );
    expect(issues).toEqual([
      expect.objectContaining({ title: 'Jury Duty', code: 'FUTURE_APPROVAL' }),
    ]);
  });

  it('blocks batch approval of flagged (individual) and sensitive pages', async () => {
    const issues = await preflightCoverageApproval(
      client(),
      manifestFor([ABUSE, COMP]),
      [ABUSE, COMP],
      'batch'
    );
    expect(issues.map((i) => [i.title, i.code])).toEqual([
      ['Sick Leave Abuse', 'INDIVIDUAL_REQUIRED'],
      ['Compensation Bands & Step Increases', 'INDIVIDUAL_REQUIRED'],
    ]);
  });

  it('allows a sensitive page in individual mode, one page at a time', async () => {
    expect(
      await preflightCoverageApproval(client(), manifestFor([COMP]), [COMP], 'individual')
    ).toEqual([]);
    const two = await preflightCoverageApproval(
      client(),
      manifestFor([COMP, ABUSE]),
      [COMP, ABUSE],
      'individual'
    );
    expect(two.map((i) => i.code)).toContain('INDIVIDUAL_MODE_SINGLE_PAGE');
  });

  it('blocks a page whose content changed since review', async () => {
    db.pages.find((p) => p.id === HOLIDAYS.knowledgePageId)!.content_hash = 'h-hol-v2';
    const issues = await preflightCoverageApproval(
      client(),
      manifestFor([HOLIDAYS]),
      [HOLIDAYS],
      'batch'
    );
    expect(issues.map((i) => i.code)).toEqual(
      expect.arrayContaining(['HASH_CHANGED', 'MANIFEST_INVALID'])
    );
  });

  it('blocks a partially staged version (RISK-02 interaction)', async () => {
    db.chunks = db.chunks.filter(
      (c) => !(c.page_id === HOLIDAYS.knowledgePageId && c.chunk_index === 1)
    );
    const issues = await preflightCoverageApproval(
      client(),
      manifestFor([HOLIDAYS]),
      [HOLIDAYS],
      'batch'
    );
    expect(issues).toEqual([expect.objectContaining({ code: 'INCOMPLETE_CHUNKS' })]);
  });

  it('blocks pages outside the coverage manifest', async () => {
    const pto = page('p-pto', 'Paid Time Off (PTO)', 'h-pto');
    seed(pto);
    const issues = await preflightCoverageApproval(client(), manifestFor([pto]), [pto], 'batch');
    expect(issues.map((i) => i.code)).toContain('NOT_IN_MANIFEST');
  });

  it('blocks a tampered reviewed manifest', async () => {
    const m = manifestFor([HOLIDAYS]);
    m.manifestDigest = 'tampered';
    const issues = await preflightCoverageApproval(client(), m, [HOLIDAYS], 'batch');
    expect(issues.map((i) => i.code)).toContain('MANIFEST_INVALID');
  });
});

describe('RISK-01: approveCoveragePages', () => {
  it('approves a clean batch without touching the approval RPC on failure paths', async () => {
    const r = await approveCoveragePages(
      client(),
      'hr-admin',
      manifestFor([HOLIDAYS, JURY]),
      [HOLIDAYS, JURY],
      'batch'
    );
    expect(r.approved).toBe(2);
    expect(db.rpcLog).toContain('hr_approve_knowledge_page');
  });

  it('does not call the approval RPC when preflight fails', async () => {
    db.approvals.push({
      knowledge_page_id: JURY.knowledgePageId,
      approved_content_hash: 'h-future',
      revoked_at: null,
      valid_from: '2027-01-01',
    });
    const r = await approveCoveragePages(
      client(),
      'hr-admin',
      manifestFor([JURY]),
      [JURY],
      'batch'
    );
    expect(r.approved).toBe(0);
    expect(db.rpcLog).not.toContain('hr_approve_knowledge_page');
    expect(db.approvals.find((a) => a.approved_content_hash === 'h-future')!.revoked_at).toBeNull();
  });

  it('tripwire: throws RISK-01 VIOLATION if a future approval appears after preflight and is revoked', async () => {
    // hr_policy_date is called once in preflight, then again before the snapshot.
    // Inject a scheduled approval at the second call (race after preflight).
    const realRpc = db.rpc.bind(db);
    let policyCalls = 0;
    db.rpc = async (name: string, args: Row) => {
      if (name === 'hr_policy_date' && ++policyCalls === 2) {
        db.approvals.push({
          knowledge_page_id: HOLIDAYS.knowledgePageId,
          approved_content_hash: 'h-future',
          revoked_at: null,
          valid_from: '2027-01-01',
        });
      }
      return realRpc(name, args);
    };
    await expect(
      approveCoveragePages(client(), 'hr-admin', manifestFor([HOLIDAYS]), [HOLIDAYS], 'batch')
    ).rejects.toThrow(/RISK-01 VIOLATION: scheduled future approvals reduced 1 → 0/);
  });

  it('with migration 022 semantics (future approvals preserved), post-verification passes', async () => {
    db.legacyRevokeAll = false;
    const r = await approveCoveragePages(
      client(),
      'hr-admin',
      manifestFor([HOLIDAYS]),
      [HOLIDAYS],
      'batch'
    );
    expect(r).toMatchObject({ approved: 1, futureApprovalsBefore: 0, futureApprovalsAfter: 0 });
  });

  it('requires a reviewer identity', async () => {
    await expect(
      approveCoveragePages(client(), '', manifestFor([HOLIDAYS]), [HOLIDAYS], 'batch')
    ).rejects.toThrow('reviewer');
  });
});
