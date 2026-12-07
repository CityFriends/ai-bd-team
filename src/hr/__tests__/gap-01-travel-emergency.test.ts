/**
 * GAP-01 regression: travel emergency routing and singular/plural matching.
 *
 * Defect: "What should I do in a travel emergency?" returned "Travel Policy".
 * Causes: (1) ILIKE '%emergency%' does not match "Emergencies"; (2) every
 * travel question was expanded with the synonym 'travel policy', giving the
 * Travel Policy page phrase-level title authority.
 *
 * Uses the same title-only synthetic corpus approach as coverage-acceptance.
 */
import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { retrieveForUser } from '../notion/retrieval.js';
import { extractSearchTerms } from '../llm/keyword-extractor.js';
import type { HRReaderPool } from '../database/hr-client.js';
import { COVERAGE_MANIFEST } from '../knowledge/coverage-manifest.js';

const TITLES = [...COVERAGE_MANIFEST.map((p) => p.title), 'Paid Time Off (PTO)'];
const CORPUS = TITLES.map((title, i) => ({
  chunk_id: `00000000-0000-4000-c000-${String(i + 1).padStart(12, '0')}`,
  content_text: `${title}. Synthetic placeholder chunk.`,
  heading_path: [title],
  title,
  page_url: `https://notion.so/synthetic-${i + 1}`,
  notion_page_id: `synthetic-${i + 1}`,
  first_block_id: null,
  last_verified_at: '2026-12-01T00:00:00Z',
}));

function pool(): HRReaderPool {
  const query = vi.fn().mockImplementation(async (_sql: string, params: unknown[]) => {
    const q = (params[1] as string).replace(/\\([%_\\])/g, '$1').toLowerCase();
    return {
      rows: CORPUS.filter(
        (c) => c.title.toLowerCase().includes(q) || c.content_text.toLowerCase().includes(q)
      ).slice(0, params[3] as number),
    };
  });
  return { pool: {} as any, query, end: vi.fn() };
}

async function top(question: string): Promise<string> {
  const r = await retrieveForUser(
    pool(),
    'test-secret-gap-01-0123456789abcdef',
    question,
    'U_TEST'
  );
  return r.chunks[0]?.citation.title ?? '(none)';
}

const saved = process.env.HR_AI_ENABLED;
beforeEach(() => {
  process.env.HR_AI_ENABLED = 'true';
  vi.spyOn(console, 'log').mockImplementation(() => {});
});
afterEach(() => {
  vi.restoreAllMocks();
  if (saved !== undefined) process.env.HR_AI_ENABLED = saved;
  else delete process.env.HR_AI_ENABLED;
});

describe('GAP-01: singular/plural term bridging', () => {
  it('singular "emergency" in a travel question adds plural "emergencies"', () => {
    expect(extractSearchTerms('What should I do in a travel emergency?')).toContain('emergencies');
  });

  it('plural "emergencies" in a travel question adds singular "emergency"', () => {
    expect(extractSearchTerms('Who do I call about travel emergencies?')).toContain('emergency');
  });

  it('travel emergency questions do not expand to "travel policy"', () => {
    expect(extractSearchTerms('What should I do in a travel emergency?')).not.toContain(
      'travel policy'
    );
  });

  it('ordinary travel questions still expand to "travel policy"', () => {
    expect(extractSearchTerms('What is the travel policy for flights?')).toContain('travel policy');
    expect(extractSearchTerms('How do I book travel?')).toContain('travel policy');
  });
});

describe('GAP-01: wrong-page routing regression', () => {
  it.each([
    'What should I do in a travel emergency?',
    'Who do I call about travel emergencies?',
    'I have an emergency while I travel, what do I do?',
    'travel emergency',
  ])('"%s" → Travel Emergencies Guidelines', async (q) => {
    expect(await top(q)).toBe('Travel Emergencies Guidelines');
  });

  it.each([
    ['What is the travel policy?', 'Travel Policy'],
    ['How do I book business travel?', 'Travel Policy'],
    ['What is the emergency communication plan?', 'Emergency Communication Plan'],
  ])('"%s" still → %s', async (q, expected) => {
    expect(await top(q)).toBe(expected);
  });
});
