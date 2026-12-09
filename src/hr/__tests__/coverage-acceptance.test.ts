/**
 * HR MVP Full Knowledge Coverage — Page-by-Page Retrieval Acceptance (offline)
 *
 * For every one of the 38 pages in COVERAGE_MANIFEST:
 *   1. Manifest integrity (partition, totals, sensitivity → individual approval)
 *   2. Retrieval routing: each representative employee question, run through
 *      the production retrieval pipeline (keyword extraction → per-term RPC →
 *      relevance scoring), must return the expected page as the TOP citation.
 *
 * The RPC is mocked with a title/content ILIKE emulation over a synthetic
 * corpus containing one chunk per manifest page (title only — no policy
 * content). This verifies routing, not answer content. Content acceptance is
 * covered by scripts/coverage-acceptance-live.ts against approved production
 * content (read-only, requires authorization).
 */
import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { readFileSync } from 'fs';
import { dirname, join } from 'path';
import { fileURLToPath } from 'url';
import { retrieveForUser } from '../notion/retrieval.js';
import type { HRReaderPool } from '../database/hr-client.js';
import { COVERAGE_MANIFEST, EXPECTED_TOTALS, GROUP_ORDER } from '../knowledge/coverage-manifest.js';

// ── Synthetic corpus: one chunk per page, plus PTO as a distractor ──

const CORPUS_TITLES = [...COVERAGE_MANIFEST.map((p) => p.title), 'Paid Time Off (PTO)'];

const CORPUS = CORPUS_TITLES.map((title, i) => ({
  chunk_id: `00000000-0000-4000-b000-${String(i + 1).padStart(12, '0')}`,
  content_text: `${title}. Synthetic placeholder chunk for retrieval routing tests.`,
  heading_path: [title],
  title,
  page_url: `https://notion.so/synthetic-${i + 1}`,
  notion_page_id: `synthetic-${i + 1}`,
  first_block_id: null,
  last_verified_at: '2026-12-01T00:00:00Z',
}));

function createMockPool(): HRReaderPool {
  const queryFn = vi.fn().mockImplementation(async (_sql: string, params: unknown[]) => {
    const raw = (params[1] as string)
      .replace(/\\%/g, '%')
      .replace(/\\_/g, '_')
      .replace(/\\\\/g, '\\')
      .toLowerCase();
    const limit = params[3] as number;
    const rows = CORPUS.filter(
      (c) => c.title.toLowerCase().includes(raw) || c.content_text.toLowerCase().includes(raw)
    ).slice(0, limit);
    return { rows };
  });
  return { pool: {} as any, query: queryFn, end: vi.fn() };
}

const savedAI = process.env.HR_AI_ENABLED;
beforeEach(() => {
  process.env.HR_AI_ENABLED = 'true';
  vi.spyOn(console, 'log').mockImplementation(() => {});
});
afterEach(() => {
  vi.restoreAllMocks();
  if (savedAI !== undefined) process.env.HR_AI_ENABLED = savedAI;
  else delete process.env.HR_AI_ENABLED;
});

const SIGNING_SECRET = 'test-signing-secret-for-acceptance-only-0123456789';

// ── 1. Manifest integrity ──────────────────────────────────

describe('Coverage manifest integrity (C8X-107BK)', () => {
  it(`contains exactly ${EXPECTED_TOTALS.pages} pages`, () => {
    expect(COVERAGE_MANIFEST).toHaveLength(EXPECTED_TOTALS.pages);
  });

  it('has unique titles (each page in exactly one group)', () => {
    const titles = COVERAGE_MANIFEST.map((p) => p.title);
    expect(new Set(titles).size).toBe(titles.length);
  });

  it(`totals ${EXPECTED_TOTALS.missingChars} missing characters (matches inventory)`, () => {
    const total = COVERAGE_MANIFEST.reduce((s, p) => s + p.missingChars, 0);
    expect(total).toBe(EXPECTED_TOTALS.missingChars);
  });

  it.each(GROUP_ORDER)('group %s has the expected page count', (group) => {
    const count = COVERAGE_MANIFEST.filter((p) => p.group === group).length;
    expect(count).toBe(EXPECTED_TOTALS.byGroup[group]);
  });

  it('has 26 batch-review and 12 individual-review pages (FIND-05, owner 2026-12-09)', () => {
    const batch = COVERAGE_MANIFEST.filter((p) => p.approvalMode === 'batch');
    const individual = COVERAGE_MANIFEST.filter((p) => p.approvalMode === 'individual');
    expect(batch).toHaveLength(26);
    expect(individual).toHaveLength(12);
    for (const title of ['Military Duty', 'Unpaid Leave']) {
      expect(COVERAGE_MANIFEST.find((p) => p.title === title)?.approvalMode).toBe('individual');
    }
  });

  it('requires individual approval for every sensitive page', () => {
    const violations = COVERAGE_MANIFEST.filter(
      (p) => p.sensitivity === 'sensitive' && p.approvalMode !== 'individual'
    );
    expect(violations.map((p) => p.title)).toEqual([]);
  });

  it('requires individual approval for INDIVIDUAL and SENSITIVE_REVIEW groups', () => {
    const violations = COVERAGE_MANIFEST.filter(
      (p) =>
        (p.group === 'INDIVIDUAL' || p.group === 'SENSITIVE_REVIEW') &&
        p.approvalMode !== 'individual'
    );
    expect(violations.map((p) => p.title)).toEqual([]);
  });

  it('has at least one acceptance question per page', () => {
    const missing = COVERAGE_MANIFEST.filter((p) => p.acceptanceQuestions.length === 0);
    expect(missing.map((p) => p.title)).toEqual([]);
  });

  it('matches the page list in scripts/coverage-publication-status.sql', () => {
    const sql = readFileSync(
      join(
        dirname(fileURLToPath(import.meta.url)),
        '../../../scripts/coverage-publication-status.sql'
      ),
      'utf8'
    );
    const pairs = [...sql.matchAll(/\('([A-Z_]+)','([^']+)'\)/g)].map((m) => `${m[1]}|${m[2]}`);
    const expected = COVERAGE_MANIFEST.map((p) => `${p.group}|${p.title}`);
    expect(pairs.sort()).toEqual(expected.sort());
  });

  it('records knowledge page IDs for all Batch A pages', () => {
    const missing = COVERAGE_MANIFEST.filter((p) => p.group === 'BATCH_A' && !p.knowledgePageId);
    expect(missing.map((p) => p.title)).toEqual([]);
  });
});

// ── 2. Page-by-page retrieval routing ──────────────────────

const CASES = COVERAGE_MANIFEST.flatMap((page) =>
  page.acceptanceQuestions.map((question) => ({
    group: page.group,
    title: page.title,
    question,
    knownGap: page.knownGap,
  }))
);

async function assertTopCitation(question: string, title: string): Promise<void> {
  const result = await retrieveForUser(createMockPool(), SIGNING_SECRET, question, 'U_ACCEPTANCE');
  expect(result.error).toBeNull();
  expect(result.chunks.length).toBeGreaterThan(0);
  expect(result.chunks[0].citation.title).toBe(title);
}

describe.each(GROUP_ORDER)('Retrieval acceptance — %s', (group) => {
  const passing = CASES.filter((c) => c.group === group && !c.knownGap);
  const gaps = CASES.filter((c) => c.group === group && c.knownGap);

  it.each(passing)('"$question" → top citation is "$title"', async ({ title, question }) => {
    await assertTopCitation(question, title);
  });

  // Known defects: these must keep failing until fixed. When a fix lands,
  // this test fails — remove `knownGap` from the manifest entry.
  for (const c of gaps) {
    it.fails(`[KNOWN GAP] "${c.question}" → "${c.title}" — ${c.knownGap}`, async () => {
      await assertTopCitation(c.question, c.title);
    });
  }
});

describe('Known retrieval gaps register', () => {
  it('lists exactly the gaps recorded in docs/HR-MVP-Coverage-Manifest.md', () => {
    const gaps = COVERAGE_MANIFEST.filter((p) => p.knownGap).map((p) => p.title);
    expect(gaps).toEqual([]); // GAP-01 fixed 2026-12-07
  });
});
