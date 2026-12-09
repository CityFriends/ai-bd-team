/**
 * Coverage pipeline (C8X-107BK): resolve, extract (dry-run vs execute),
 * sensitive-term flags, and approval unit planning.
 */
import { describe, it, expect, vi } from 'vitest';
import type { SupabaseClient } from '@supabase/supabase-js';
import {
  COVERAGE_MAX_DEPTH,
  extractGroup,
  groupPages,
  planApprovalUnits,
  resolveGroup,
  scanSensitiveTerms,
  type ResolvedPage,
  type ReviewPacket,
  type ReviewPacketPage,
} from '../knowledge/coverage-pipeline.js';

type Row = Record<string, unknown>;

function fakeDb(opts: { pages?: Row[]; leaseFree?: boolean } = {}) {
  const writes: string[] = [];
  let stored = 0;
  const rpc = vi.fn(async (name: string) => {
    if (name === 'hr_acquire_sync_lease')
      return { data: opts.leaseFree === false ? null : 7, error: null };
    if (name === 'hr_renew_sync_lease' || name === 'hr_release_sync_lease')
      return { data: true, error: null };
    writes.push(`rpc:${name}`);
    return { data: null, error: null };
  });
  const from = (table: string) => {
    const b: Record<string, unknown> = {};
    const chain = () => b;
    Object.assign(b, {
      select: chain,
      eq: chain,
      is: chain,
      in: async () => ({ data: opts.pages ?? [], error: null }),
      upsert: async () => {
        writes.push(`upsert:${table}`);
        stored = 1;
        return { error: null };
      },
      update: () => {
        writes.push(`update:${table}`);
        return b;
      },
      delete: () => {
        writes.push(`delete:${table}`);
        return b;
      },
      single: async () => ({ data: { content_hash: 'old' }, error: null }),
      then: (resolve: (v: unknown) => void) => resolve({ count: stored, data: [], error: null }),
    });
    return b;
  };
  return { db: { rpc, from } as unknown as SupabaseClient, writes, rpc };
}

const A = groupPages('BATCH_A');

function resolved(i: number): ResolvedPage {
  return {
    manifest: A[i],
    knowledgePageId: A[i].knowledgePageId ?? `kp-${i}`,
    notionPageId: `np-${i}`,
    connectionId: 'conn',
    currentHash: 'old',
  };
}

const complete = () => ({
  truncatedBlockIds: [] as string[],
  failedTableIds: [] as string[],
  nonTextBlocks: {} as Record<string, number>,
  maxDepthVisited: 7,
});

const fetcher = vi.fn(async (_c: string, _t: string, id: string, _maxDepth?: number) => ({
  text: `content for ${id}`,
  blocks: [{ id: `${id}-b0`, type: 'paragraph', text: `content for ${id}` }],
  completeness: complete(),
}));

describe('resolveGroup', () => {
  it('reports missing, duplicate, and ID-mismatched pages', async () => {
    const { db } = fakeDb({
      pages: [
        {
          id: A[0].knowledgePageId,
          title: A[0].title,
          notion_page_id: 'n0',
          connection_id: 'c',
          content_hash: 'h',
        },
        {
          id: 'x1',
          title: A[1].title,
          notion_page_id: 'n1',
          connection_id: 'c',
          content_hash: 'h',
        },
        {
          id: 'x2',
          title: A[1].title,
          notion_page_id: 'n2',
          connection_id: 'c',
          content_hash: 'h',
        },
        {
          id: 'wrong-id',
          title: A[2].title,
          notion_page_id: 'n3',
          connection_id: 'c',
          content_hash: 'h',
        },
      ],
    });
    const { pages, issues } = await resolveGroup(db, 'BATCH_A');
    expect(pages.map((p) => p.manifest.title)).toEqual([A[0].title]);
    expect(issues).toEqual(
      expect.arrayContaining([
        { title: A[1].title, issue: 'DUPLICATE_TITLE' },
        { title: A[2].title, issue: 'ID_MISMATCH' },
        { title: A[3].title, issue: 'MISSING_PAGE' },
      ])
    );
  });
});

describe('extractGroup', () => {
  it('dry-run performs no database writes and takes no lease', async () => {
    const { db, writes, rpc } = fakeDb();
    const report = await extractGroup(db, [resolved(0), resolved(1)], 'tok', {
      dryRun: true,
      fetcher,
    });
    expect(report).toHaveLength(2);
    expect(report.every((r) => r.changed && r.chunkCount === 1)).toBe(true);
    expect(writes).toEqual([]);
    expect(rpc).not.toHaveBeenCalledWith('hr_acquire_sync_lease', expect.anything());
  });

  it('execute refuses to run when the sync lease is held elsewhere (RISK-02)', async () => {
    const { db, writes } = fakeDb({ leaseFree: false });
    await expect(
      extractGroup(db, [resolved(0)], 'tok', { dryRun: false, fetcher })
    ).rejects.toThrow(/lease is held/);
    expect(writes).toEqual([]);
  });

  it('execute stages sequentially under the lease and releases it', async () => {
    const { db, rpc } = fakeDb();
    const report = await extractGroup(db, [resolved(0)], 'tok', { dryRun: false, fetcher });
    expect(report[0].error).toBeUndefined();
    const names = rpc.mock.calls.map((c) => c[0]);
    expect(names[0]).toBe('hr_acquire_sync_lease');
    expect(names.at(-1)).toBe('hr_release_sync_lease');
  });

  it('execute stops at the first failure', async () => {
    const { db } = fakeDb();
    const failing = vi.fn(async () => {
      throw new Error('Notion 502');
    });
    const report = await extractGroup(db, [resolved(0), resolved(1)], 'tok', {
      dryRun: false,
      fetcher: failing,
    });
    expect(report).toHaveLength(1);
    expect(report[0].error).toBe('Notion 502');
  });
});

describe('extraction completeness (no silent omission)', () => {
  const withCompleteness = (c: Partial<ReturnType<typeof complete>> | undefined) =>
    vi.fn(async (_c: string, _t: string, id: string, _d?: number) => ({
      text: `content for ${id}`,
      blocks: [{ id: `${id}-b0`, type: 'paragraph', text: `content for ${id}` }],
      completeness: c === undefined ? undefined : { ...complete(), ...c },
    }));

  it('requests deep nesting (beyond the 6-level sync default)', async () => {
    const { db } = fakeDb();
    const f = withCompleteness({});
    await extractGroup(db, [resolved(0)], 'tok', { dryRun: true, fetcher: f });
    expect(f.mock.calls[0][3]).toBe(COVERAGE_MAX_DEPTH);
    expect(COVERAGE_MAX_DEPTH).toBeGreaterThan(5);
  });

  it('fails a page whose subtree was truncated', async () => {
    const { db } = fakeDb();
    const report = await extractGroup(db, [resolved(0)], 'tok', {
      dryRun: true,
      fetcher: withCompleteness({ truncatedBlockIds: ['deep-toggle'] }),
    });
    expect(report[0].error).toMatch(/INCOMPLETE_EXTRACTION: 1 subtree/);
  });

  it('fails a page with a table that could not be extracted', async () => {
    const { db } = fakeDb();
    const report = await extractGroup(db, [resolved(0)], 'tok', {
      dryRun: true,
      fetcher: withCompleteness({ failedTableIds: ['t1'] }),
    });
    expect(report[0].error).toMatch(/table/);
  });

  it('fails a page containing a child database', async () => {
    const { db } = fakeDb();
    const report = await extractGroup(db, [resolved(0)], 'tok', {
      dryRun: true,
      fetcher: withCompleteness({ nonTextBlocks: { child_database: 1 } }),
    });
    expect(report[0].error).toMatch(/child_database/);
  });

  it('fails when the fetcher cannot report completeness', async () => {
    const { db } = fakeDb();
    const report = await extractGroup(db, [resolved(0)], 'tok', {
      dryRun: true,
      fetcher: withCompleteness(undefined),
    });
    expect(report[0].error).toMatch(/did not report completeness/);
  });

  it('never stages an incomplete page', async () => {
    const { db, writes } = fakeDb();
    const report = await extractGroup(db, [resolved(0)], 'tok', {
      dryRun: false,
      fetcher: withCompleteness({ truncatedBlockIds: ['x'] }),
    });
    expect(report[0].error).toMatch(/INCOMPLETE_EXTRACTION/);
    expect(report[0].staged).toBeUndefined();
    expect(writes).toEqual([]);
  });

  it('reports images/files for reviewer attention without failing', async () => {
    const { db } = fakeDb();
    const report = await extractGroup(db, [resolved(0)], 'tok', {
      dryRun: true,
      fetcher: withCompleteness({ nonTextBlocks: { image: 2, file: 1 } }),
    });
    expect(report[0].error).toBeUndefined();
    expect(report[0].nonTextBlocks).toEqual({ image: 2, file: 1 });
    expect(report[0].maxDepthVisited).toBe(7);
  });
});

describe('scanSensitiveTerms', () => {
  it('flags sensitive terms without modifying content', () => {
    expect(scanSensitiveTerms('Salary bands and disciplinary steps')).toEqual([
      'salary',
      'disciplin',
    ]);
    expect(scanSensitiveTerms('Federal holidays list')).toEqual([]);
  });
});

describe('planApprovalUnits', () => {
  const base = (over: Partial<ReviewPacketPage>): ReviewPacketPage => ({
    knowledgePageId: 'k',
    notionPageId: 'n',
    title: 't',
    contentHash: 'h',
    chunkCount: 1,
    group: 'BATCH_A',
    approvalMode: 'batch',
    sensitivity: 'routine',
    charCount: 10,
    sensitiveTerms: [],
    futureApprovals: 0,
    ...over,
  });

  it('routes flagged, sensitive, and future-approval pages to individual approval', () => {
    const packet = {
      pages: [
        base({ title: 'routine' }),
        base({ title: 'flagged', approvalMode: 'individual' }),
        base({ title: 'sensitive', sensitivity: 'sensitive' }),
        base({ title: 'future', futureApprovals: 1 }),
      ],
    } as ReviewPacket;
    const units = planApprovalUnits(packet);
    expect(units.batch.map((p) => p.title)).toEqual(['routine']);
    expect(units.individual.map((p) => p.title)).toEqual(['flagged', 'sensitive', 'future']);
  });
});
