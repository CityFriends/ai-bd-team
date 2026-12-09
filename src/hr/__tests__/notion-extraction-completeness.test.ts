/**
 * fetchPageBlocks completeness reporting (C8X-107BK): nested content beyond
 * the depth limit, failed tables, and non-text blocks are reported, never
 * silently dropped. Uses a fake Notion API over global fetch.
 */
import { describe, it, expect, vi, afterEach } from 'vitest';
import { fetchPageBlocks } from '../notion/api-client.js';

type B = { id: string; type: string; has_children: boolean; [k: string]: unknown };
const para = (id: string, text: string, has_children = false): B => ({
  id,
  type: 'paragraph',
  has_children,
  paragraph: { rich_text: [{ plain_text: text }] },
});

/** Chain of nested toggles: root -> L0 -> L1 -> ... -> L{depth-1} (leaf text at deepest). */
function nestedTree(depth: number): Record<string, B[]> {
  const tree: Record<string, B[]> = {};
  let parent = 'root';
  for (let i = 0; i < depth; i++) {
    const id = `L${i}`;
    tree[parent] = [para(id, `level ${i}`, i < depth - 1)];
    parent = id;
  }
  return tree;
}

function mockNotion(tree: Record<string, B[]>, status = 200) {
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string) => {
      const id = /\/blocks\/([^/]+)\/children/.exec(url)?.[1] ?? '';
      return new Response(
        JSON.stringify(
          status === 200 ? { results: tree[id] ?? [], next_cursor: null } : { message: 'x' }
        ),
        { status, headers: { 'content-type': 'application/json' } }
      );
    })
  );
}

afterEach(() => vi.unstubAllGlobals());

describe('fetchPageBlocks completeness', () => {
  it('reports truncation at the default depth (sync behavior unchanged)', async () => {
    mockNotion(nestedTree(9));
    const r = await fetchPageBlocks('conn', 'tok', 'root');
    expect(r.text).not.toContain('level 8');
    expect(r.completeness?.truncatedBlockIds).toEqual(['L5']);
    expect(r.completeness?.maxDepthVisited).toBe(5);
  });

  it('extracts content nested beyond six levels when depth allows', async () => {
    mockNotion(nestedTree(12));
    const r = await fetchPageBlocks('conn', 'tok', 'root', 100);
    expect(r.text).toContain('level 11');
    expect(r.completeness?.truncatedBlockIds).toEqual([]);
    expect(r.completeness?.maxDepthVisited).toBe(11);
  });

  it('reports non-text blocks and ignores structural ones', async () => {
    mockNotion({
      root: [
        para('p', 'hello'),
        { id: 'img', type: 'image', has_children: false, image: {} },
        { id: 'db', type: 'child_database', has_children: false, child_database: {} },
        { id: 'd', type: 'divider', has_children: false, divider: {} },
      ],
    });
    const r = await fetchPageBlocks('conn', 'tok', 'root', 100);
    expect(r.completeness?.nonTextBlocks).toEqual({ image: 1, child_database: 1 });
  });

  it('reports a table whose rows cannot be extracted', async () => {
    mockNotion({ root: [{ id: 't', type: 'table', has_children: true }] });
    const r = await fetchPageBlocks('conn', 'tok', 'root', 100);
    expect(r.completeness?.failedTableIds).toEqual(['t']);
  });

  it('throws on a non-200 children response instead of returning partial content', async () => {
    mockNotion({}, 404);
    await expect(fetchPageBlocks('conn', 'tok', 'root', 100)).rejects.toThrow(/HTTP 404/);
  });
});
