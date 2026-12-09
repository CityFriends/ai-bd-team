/**
 * Notion API Client — Rate-Limited, Read-Only
 *
 * Shared request queue with per-connection rate limiting.
 * Handles 429 (Retry-After), 401 (auth failure → connection deactivation),
 * and transient errors gracefully.
 *
 * Never imports BD Notion modules. Uses HR_* env vars only.
 */

const NOTION_API = 'https://api.notion.com/v1';
const NOTION_VERSION = '2026-03-11';
const MIN_INTERVAL_MS = 340; // ~3 req/sec, well under 180/min limit

export class NotionAuthError extends Error {
  constructor(public connectionId: string) {
    super(`Notion authentication failed for connection ${connectionId}`);
    this.name = 'NotionAuthError';
  }
}

export class NotionRateLimitError extends Error {
  constructor(public retryAfterSec: number) {
    super(`Rate limited, retry after ${retryAfterSec}s`);
    this.name = 'NotionRateLimitError';
  }
}

export interface NotionPage {
  id: string;
  url: string;
  parent: { type: string; page_id?: string; database_id?: string; workspace?: boolean };
  last_edited_time: string;
  created_time: string;
  properties: Record<string, unknown>;
  in_trash: boolean;
}

/**
 * Extract the parent ID from a Notion page, regardless of parent type.
 * Pages can have parent.page_id (regular pages) or parent.database_id
 * (wiki pages, database entries). Returns null for workspace-level pages.
 */
export function getParentId(page: NotionPage): string | null {
  return page.parent?.page_id || page.parent?.database_id || null;
}

export interface NotionBlock {
  id: string;
  type: string;
  has_children: boolean;
  [key: string]: unknown;
}

export interface NotionSearchResult {
  results: NotionPage[];
  has_more: boolean;
  next_cursor: string | null;
}

export interface NotionBlockChildren {
  results: NotionBlock[];
  has_more: boolean;
  next_cursor: string | null;
}

let lastRequestTime = 0;

async function throttle(): Promise<void> {
  const now = Date.now();
  const elapsed = now - lastRequestTime;
  if (elapsed < MIN_INTERVAL_MS) {
    await new Promise((r) => setTimeout(r, MIN_INTERVAL_MS - elapsed));
  }
  lastRequestTime = Date.now();
}

/**
 * Make a rate-limited Notion API request.
 * On 401: throws NotionAuthError (caller must deactivate connection).
 * On 429: waits Retry-After, retries once.
 * On 5xx: throws (caller handles in checkpoint).
 */
export async function notionRequest(
  connectionId: string,
  token: string,
  method: string,
  path: string,
  body?: unknown
): Promise<{ status: number; data: unknown }> {
  await throttle();

  const headers: Record<string, string> = {
    Authorization: `Bearer ${token}`,
    'Notion-Version': NOTION_VERSION,
    'Content-Type': 'application/json',
  };

  const response = await fetch(`${NOTION_API}${path}`, {
    method,
    headers,
    body: body ? JSON.stringify(body) : undefined,
  });

  if (response.status === 401) {
    throw new NotionAuthError(connectionId);
  }

  if (response.status === 429) {
    const retryAfter = parseInt(response.headers.get('Retry-After') || '60', 10);
    await new Promise((r) => setTimeout(r, retryAfter * 1000));
    // Retry once
    const retry = await fetch(`${NOTION_API}${path}`, {
      method,
      headers,
      body: body ? JSON.stringify(body) : undefined,
    });
    if (retry.status === 429) {
      throw new NotionRateLimitError(retryAfter);
    }
    return { status: retry.status, data: await retry.json() };
  }

  if (response.status >= 500) {
    throw new Error(`Notion API ${response.status}: ${response.statusText}`);
  }

  const data = response.ok ? await response.json() : null;
  return { status: response.status, data };
}

/**
 * Search all pages visible to the integration.
 * Complete cursor-safe pagination — never terminates early.
 */
export async function searchAllPages(connectionId: string, token: string): Promise<NotionPage[]> {
  const pages: NotionPage[] = [];
  let cursor: string | null = null;

  do {
    const { data } = await notionRequest(connectionId, token, 'POST', '/search', {
      filter: { property: 'object', value: 'page' },
      start_cursor: cursor || undefined,
      page_size: 100,
    });
    const result = data as NotionSearchResult;
    for (const page of result.results) {
      if (!page.in_trash) pages.push(page);
    }
    cursor = result.next_cursor;
  } while (cursor);

  return pages;
}

/**
 * Retrieve a single page's metadata. Returns null on 404/403.
 */
export async function getPage(
  connectionId: string,
  token: string,
  pageId: string
): Promise<NotionPage | null> {
  const { status, data } = await notionRequest(connectionId, token, 'GET', `/pages/${pageId}`);
  if (status === 404 || status === 403) return null;
  return data as NotionPage;
}

/**
 * Retrieve a database's metadata. Returns null on 404/403.
 * Used for resolving wiki database parents in ancestry chains.
 */
export async function getDatabase(
  connectionId: string,
  token: string,
  databaseId: string
): Promise<{ id: string; title: string; parentPageId: string | null } | null> {
  const { status, data } = await notionRequest(
    connectionId,
    token,
    'GET',
    `/databases/${databaseId}`
  );
  if (status === 404 || status === 403) return null;
  const db = data as {
    id: string;
    title?: Array<{ plain_text: string }>;
    parent?: { type: string; page_id?: string; database_id?: string; workspace?: boolean };
  };
  const title = db.title?.map((t) => t.plain_text).join('') || 'Untitled';
  const parentPageId = db.parent?.page_id || db.parent?.database_id || null;
  return { id: db.id, title, parentPageId };
}

/**
 * Completeness report for a page extraction. Nothing is omitted silently:
 * every skipped subtree, failed table, or block whose content is not text
 * is listed here so callers can fail closed or show it to a reviewer.
 */
export interface ExtractionCompleteness {
  /** Blocks whose children were NOT fetched because maxDepth was reached. */
  truncatedBlockIds: string[];
  /** Table blocks whose rows could not be extracted. */
  failedTableIds: string[];
  /** Content-bearing blocks without extractable text (images, files, embeds, databases...), by type. */
  nonTextBlocks: Record<string, number>;
  /** Deepest nesting level actually visited (page root children = 0). */
  maxDepthVisited: number;
}

/** Structural blocks that carry no content of their own (children are fetched). */
const STRUCTURAL_BLOCK_TYPES = new Set([
  'divider',
  'column_list',
  'column',
  'table_of_contents',
  'breadcrumb',
  'synced_block',
]);

/**
 * Recursively fetch all blocks from a page. Extracts plain text and block IDs.
 * `completeness` reports anything not captured as text (see ExtractionCompleteness).
 */
export async function fetchPageBlocks(
  connectionId: string,
  token: string,
  pageId: string,
  maxDepth = 5
): Promise<{
  text: string;
  blocks: Array<{ id: string; type: string; text: string; heading?: string }>;
  completeness?: ExtractionCompleteness;
}> {
  const allBlocks: Array<{ id: string; type: string; text: string; heading?: string }> = [];
  const completeness: ExtractionCompleteness = {
    truncatedBlockIds: [],
    failedTableIds: [],
    nonTextBlocks: {},
    maxDepthVisited: 0,
  };

  async function fetchChildren(blockId: string, depth: number): Promise<void> {
    completeness.maxDepthVisited = Math.max(completeness.maxDepthVisited, depth);
    let cursor: string | null = null;
    do {
      const { status, data } = await notionRequest(
        connectionId,
        token,
        'GET',
        `/blocks/${blockId}/children${cursor ? `?start_cursor=${cursor}` : ''}`
      );
      if (status !== 200) {
        throw new Error(`Notion block children request failed (HTTP ${status}) for ${blockId}`);
      }
      const result = data as NotionBlockChildren;
      for (const block of result.results) {
        // Handle table blocks specially — extract as Markdown table
        if (block.type === 'table') {
          const tableResult = await extractTableBlock(connectionId, token, block);
          if (tableResult) {
            allBlocks.push({ id: block.id, type: 'table', text: tableResult.text });
          } else {
            // Table extraction failed — record as empty and report it
            allBlocks.push({ id: block.id, type: 'table', text: '' });
            completeness.failedTableIds.push(block.id);
          }
          // Don't recurse into table children (already fetched by extractTableBlock)
          continue;
        }

        const text = extractBlockText(block);
        const heading = isHeading(block) ? text : undefined;
        if (text) allBlocks.push({ id: block.id, type: block.type, text, heading });
        else if (!block.has_children && !STRUCTURAL_BLOCK_TYPES.has(block.type)) {
          completeness.nonTextBlocks[block.type] =
            (completeness.nonTextBlocks[block.type] ?? 0) + 1;
        }
        if (block.has_children) {
          if (depth + 1 > maxDepth) completeness.truncatedBlockIds.push(block.id);
          else await fetchChildren(block.id, depth + 1);
        }
      }
      cursor = result.next_cursor;
    } while (cursor);
  }

  await fetchChildren(pageId, 0);
  const fullText = allBlocks.map((b) => b.text).join('\n');
  return { text: fullText, blocks: allBlocks, completeness };
}

function extractBlockText(block: NotionBlock): string {
  const content = block[block.type] as { rich_text?: Array<{ plain_text: string }> } | undefined;
  if (!content?.rich_text) return '';
  return content.rich_text.map((t) => t.plain_text).join('');
}

function isHeading(block: NotionBlock): boolean {
  return block.type.startsWith('heading_');
}

// ── Table Extraction ───────────────────────────────────────

/**
 * Extract a Notion table block into a Markdown-formatted table string.
 *
 * Fetches all table_row children via pagination, preserves row/column
 * order and header semantics, and produces a deterministic representation
 * suitable for retrieval and citation.
 *
 * @param connectionId Notion connection ID
 * @param token Notion API token
 * @param tableBlock The table block (type='table')
 * @returns Markdown table string, or null if extraction fails
 */
export async function extractTableBlock(
  connectionId: string,
  token: string,
  tableBlock: NotionBlock
): Promise<{ text: string; rowCount: number } | null> {
  const tableData = tableBlock.table as
    | {
        has_column_header?: boolean;
        has_row_header?: boolean;
        table_width?: number;
      }
    | undefined;

  if (!tableData) return null;

  const hasColumnHeader = tableData.has_column_header ?? false;
  const columnCount = tableData.table_width ?? 0;

  // Fetch all table_row children with pagination
  const rows: Array<{ cells: string[][] }> = [];
  let cursor: string | null = null;

  do {
    const { data } = await notionRequest(
      connectionId,
      token,
      'GET',
      `/blocks/${tableBlock.id}/children${cursor ? `?start_cursor=${cursor}` : ''}`
    );
    const result = data as NotionBlockChildren;

    for (const row of result.results) {
      if (row.type !== 'table_row') continue;
      const rowData = row.table_row as { cells?: Array<Array<{ plain_text: string }>> } | undefined;
      if (!rowData?.cells) continue;

      rows.push({
        cells: rowData.cells.map((cell) => cell.map((t) => t.plain_text)),
      });
    }
    cursor = result.next_cursor;
  } while (cursor);

  if (rows.length === 0) return null;

  // Build Markdown table
  const lines: string[] = [];

  for (let i = 0; i < rows.length; i++) {
    const cells = rows[i].cells.map((cell) => {
      const text = cell.join('');
      // Escape pipes and newlines for Markdown table safety
      return text.replace(/\|/g, '\\|').replace(/\n/g, ' ');
    });

    // Pad to column count
    while (cells.length < columnCount) cells.push('');

    lines.push(`| ${cells.join(' | ')} |`);

    // Add separator after header row
    if (i === 0 && hasColumnHeader) {
      lines.push(`| ${cells.map(() => '---').join(' | ')} |`);
    }
  }

  // If no column header, add separator after first row anyway for readability
  if (!hasColumnHeader && rows.length > 1) {
    lines.splice(1, 0, `| ${Array(columnCount).fill('---').join(' | ')} |`);
  }

  return { text: lines.join('\n'), rowCount: rows.length };
}
