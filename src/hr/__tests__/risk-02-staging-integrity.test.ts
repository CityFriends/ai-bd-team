/**
 * RISK-02 mitigation: page version staging integrity.
 *
 * Demonstrates that stagePageVersion never advances a page's content_hash
 * to a partially written version, repairs partial unapproved versions left
 * by earlier failures, and refuses to touch partial approved versions.
 */
import { describe, it, expect, beforeEach } from 'vitest';
import type { SupabaseClient } from '@supabase/supabase-js';
import { planPageVersion, stagePageVersion, StagingIntegrityError } from '../notion/sync-engine.js';

// ── In-memory fake (only the query shapes stagePageVersion uses) ──

type Row = Record<string, unknown>;

interface FakeOptions {
  failUpsert?: boolean;
  /** Simulate a non-atomic partial write: persist only the first N rows, then error */
  partialUpsert?: number;
  failPageUpdate?: boolean;
  failCount?: boolean;
}

class FakeDb {
  tables: Record<string, Row[]> = {
    hr_knowledge_pages: [],
    hr_knowledge_chunks: [],
    hr_page_approvals: [],
  };
  opts: FakeOptions = {};
  rpcCalls: string[] = [];

  from(table: string) {
     
    const db = this;
    const filters: Array<[string, unknown]> = [];
    let op: 'select' | 'delete' | 'update' = 'select';
    let countMode = false;
    let patch: Row = {};
    const match = (r: Row) => filters.every(([k, v]) => r[k] === v);

    const builder = {
      select(_cols: string, o?: { count?: string; head?: boolean }) {
        countMode = Boolean(o?.count);
        return builder;
      },
      eq(k: string, v: unknown) {
        filters.push([k, v]);
        return builder;
      },
      is(k: string, v: unknown) {
        filters.push([k, v]);
        return builder;
      },
      delete() {
        op = 'delete';
        return builder;
      },
      update(p: Row) {
        op = 'update';
        patch = p;
        return builder;
      },
      async single() {
        const r = db.tables[table].find(match);
        return { data: r ?? null, error: null };
      },
      upsert(rows: Row[]) {
        if (db.opts.failUpsert) return Promise.resolve({ error: { message: 'insert failed' } });
        const toWrite =
          db.opts.partialUpsert !== undefined ? rows.slice(0, db.opts.partialUpsert) : rows;
        for (const r of toWrite) {
          const i = db.tables[table].findIndex(
            (x) =>
              x.page_id === r.page_id &&
              x.chunk_index === r.chunk_index &&
              x.page_content_hash === r.page_content_hash
          );
          if (i >= 0) db.tables[table][i] = r;
          else db.tables[table].push(r);
        }
        return Promise.resolve({
          error: db.opts.partialUpsert !== undefined ? { message: 'connection reset' } : null,
        });
      },
      then(resolve: (v: unknown) => void) {
        if (op === 'delete') {
          db.tables[table] = db.tables[table].filter((r) => !match(r));
          return resolve({ error: null });
        }
        if (op === 'update') {
          if (table === 'hr_knowledge_pages' && db.opts.failPageUpdate) {
            return resolve({ error: { message: 'update failed' } });
          }
          db.tables[table].filter(match).forEach((r) => Object.assign(r, patch));
          return resolve({ error: null });
        }
        if (countMode) {
          if (db.opts.failCount) return resolve({ count: null, error: { message: 'timeout' } });
          return resolve({ count: db.tables[table].filter(match).length, error: null });
        }
        return resolve({ data: db.tables[table].filter(match), error: null });
      },
    };
    return builder;
  }

  async rpc(name: string, args: Row) {
    this.rpcCalls.push(name);
    if (name === 'hr_delete_unapproved_chunks') {
      const approved = new Set(
        this.tables.hr_page_approvals
          .filter((a) => a.knowledge_page_id === args.p_page_id && a.revoked_at === null)
          .map((a) => a.approved_content_hash)
      );
      this.tables.hr_knowledge_chunks = this.tables.hr_knowledge_chunks.filter(
        (c) =>
          c.page_id !== args.p_page_id ||
          c.page_content_hash === args.p_new_hash ||
          approved.has(c.page_content_hash)
      );
    }
    return { data: null, error: null };
  }

  pageHash(id: string) {
    return this.tables.hr_knowledge_pages.find((p) => p.id === id)?.content_hash;
  }
  chunks(id: string, hash: string) {
    return this.tables.hr_knowledge_chunks.filter(
      (c) => c.page_id === id && c.page_content_hash === hash
    ).length;
  }
}

// ── Fixtures ──

const PAGE = 'page-1';

function blocks(n: number, size = 800) {
  return Array.from({ length: n }, (_, i) => ({
    id: `b${i}`,
    type: 'paragraph',
    text: `Block ${i} `.padEnd(size, 'x'),
  }));
}
function textOf(b: ReturnType<typeof blocks>) {
  return b.map((x) => x.text).join('\n');
}

const V1 = blocks(3);
const V2 = blocks(8); // multiple chunks
const V2_PLAN = planPageVersion(textOf(V2), V2);
const V1_PLAN = planPageVersion(textOf(V1), V1);

let db: FakeDb;
const asClient = () => db as unknown as SupabaseClient;

beforeEach(() => {
  db = new FakeDb();
  db.tables.hr_knowledge_pages.push({ id: PAGE, content_hash: V1_PLAN.hash });
  V1_PLAN.chunks.forEach((c, i) =>
    db.tables.hr_knowledge_chunks.push({
      page_id: PAGE,
      chunk_index: i,
      page_content_hash: V1_PLAN.hash,
      content_text: c.text,
    })
  );
  db.tables.hr_page_approvals.push({
    knowledge_page_id: PAGE,
    approved_content_hash: V1_PLAN.hash,
    revoked_at: null,
  });
});

describe('RISK-02: planPageVersion', () => {
  it('is deterministic and multi-chunk for the fixture', () => {
    expect(planPageVersion(textOf(V2), V2)).toEqual(V2_PLAN);
    expect(V2_PLAN.chunks.length).toBeGreaterThan(2);
  });
});

describe('RISK-02: stagePageVersion', () => {
  it('stages a complete new version and advances the page hash', async () => {
    const r = await stagePageVersion(asClient(), PAGE, textOf(V2), V2);
    expect(r).toMatchObject({ status: 'staged', chunkCount: V2_PLAN.chunks.length });
    expect(db.pageHash(PAGE)).toBe(V2_PLAN.hash);
    expect(db.chunks(PAGE, V2_PLAN.hash)).toBe(V2_PLAN.chunks.length);
  });

  it('preserves the approved V1 chunks when staging V2', async () => {
    await stagePageVersion(asClient(), PAGE, textOf(V2), V2);
    expect(db.chunks(PAGE, V1_PLAN.hash)).toBe(V1_PLAN.chunks.length);
  });

  it('does NOT advance the page hash when the chunk insert fails', async () => {
    db.opts.failUpsert = true;
    await expect(stagePageVersion(asClient(), PAGE, textOf(V2), V2)).rejects.toThrow(
      StagingIntegrityError
    );
    expect(db.pageHash(PAGE)).toBe(V1_PLAN.hash);
  });

  it('does NOT advance the page hash after a partial (non-atomic) write', async () => {
    db.opts.partialUpsert = 2;
    await expect(stagePageVersion(asClient(), PAGE, textOf(V2), V2)).rejects.toThrow(
      StagingIntegrityError
    );
    expect(db.pageHash(PAGE)).toBe(V1_PLAN.hash);
    expect(db.chunks(PAGE, V2_PLAN.hash)).toBe(2); // partial rows left behind…
  });

  it('repairs a partial unapproved version on the next run', async () => {
    db.opts.partialUpsert = 2;
    await expect(stagePageVersion(asClient(), PAGE, textOf(V2), V2)).rejects.toThrow();
    db.opts = {};
    const r = await stagePageVersion(asClient(), PAGE, textOf(V2), V2);
    expect(r.status).toBe('repaired');
    expect(db.chunks(PAGE, V2_PLAN.hash)).toBe(V2_PLAN.chunks.length);
    expect(db.pageHash(PAGE)).toBe(V2_PLAN.hash);
  });

  it('repairs a page whose hash was already advanced over partial chunks (legacy defect state)', async () => {
    // Legacy syncPageContent could leave: page.content_hash = V2, but only 1 V2 chunk
    db.tables.hr_knowledge_pages[0].content_hash = V2_PLAN.hash;
    db.tables.hr_knowledge_chunks.push({
      page_id: PAGE,
      chunk_index: 0,
      page_content_hash: V2_PLAN.hash,
    });
    const r = await stagePageVersion(asClient(), PAGE, textOf(V2), V2);
    expect(r.status).toBe('repaired');
    expect(db.chunks(PAGE, V2_PLAN.hash)).toBe(V2_PLAN.chunks.length);
  });

  it('refuses to modify a partial APPROVED version', async () => {
    db.tables.hr_page_approvals.push({
      knowledge_page_id: PAGE,
      approved_content_hash: V2_PLAN.hash,
      revoked_at: null,
    });
    db.tables.hr_knowledge_chunks.push({
      page_id: PAGE,
      chunk_index: 0,
      page_content_hash: V2_PLAN.hash,
    });
    await expect(stagePageVersion(asClient(), PAGE, textOf(V2), V2)).rejects.toThrow(
      /Approved version/
    );
    expect(db.chunks(PAGE, V2_PLAN.hash)).toBe(1); // untouched
  });

  it('throws (fail closed) when the page update fails', async () => {
    db.opts.failPageUpdate = true;
    await expect(stagePageVersion(asClient(), PAGE, textOf(V2), V2)).rejects.toThrow(
      /Page update failed/
    );
  });

  it('throws (fail closed) when chunk counting fails', async () => {
    db.opts.failCount = true;
    await expect(stagePageVersion(asClient(), PAGE, textOf(V2), V2)).rejects.toThrow(
      /Chunk count failed/
    );
    expect(db.pageHash(PAGE)).toBe(V1_PLAN.hash);
  });

  it('is idempotent: re-staging the current complete version is a no-op', async () => {
    await stagePageVersion(asClient(), PAGE, textOf(V2), V2);
    db.rpcCalls = [];
    const r = await stagePageVersion(asClient(), PAGE, textOf(V2), V2);
    expect(r.status).toBe('unchanged');
    expect(db.rpcCalls).toEqual([]);
  });
});
