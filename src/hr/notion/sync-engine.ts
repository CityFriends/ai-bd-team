/**
 * Notion Sync Engine — Discovery, Verification, and Content Extraction
 *
 * Handles full discovery, incremental verification, and webhook-triggered
 * re-syncs. Uses approved-root verification and structural exclusion.
 *
 * Kill switch: All synchronization entry points check HR_NOTION_SYNC_ENABLED
 * before any Notion API call or database mutation. When disabled, functions
 * return immediately with a distinguishable disabled result.
 */

import { createHash } from 'crypto';
import type { SupabaseClient } from '@supabase/supabase-js';
import {
  searchAllPages,
  getPage,
  getDatabase,
  fetchPageBlocks,
  NotionAuthError,
  getParentId,
  type NotionPage,
} from './api-client.js';
import { classifyWithVerifiedPath, resolveAncestry, type ApprovedRoot } from './classifier.js';
import { isNotionSyncEnabled } from '../config/hr-controls.js';

export interface SyncResult {
  pagesDiscovered: number;
  pagesUpdated: number;
  pagesRevoked: number;
  pagesExcluded: number;
  error: string | null;
}

const SYNC_DISABLED_ERROR = 'sync_disabled';

/**
 * Full discovery — complete cursor-safe pagination, then reconcile.
 * Blocked when HR_NOTION_SYNC_ENABLED != 'true'.
 */
export async function fullDiscovery(
  db: SupabaseClient,
  connectionId: string,
  token: string,
  approvedRoots: ApprovedRoot[]
): Promise<SyncResult> {
  if (!isNotionSyncEnabled()) {
    return {
      pagesDiscovered: 0,
      pagesUpdated: 0,
      pagesRevoked: 0,
      pagesExcluded: 0,
      error: SYNC_DISABLED_ERROR,
    };
  }

  const result: SyncResult = {
    pagesDiscovered: 0,
    pagesUpdated: 0,
    pagesRevoked: 0,
    pagesExcluded: 0,
    error: null,
  };

  try {
    const pages = await searchAllPages(connectionId, token);
    const seenNotionIds = new Set<string>();

    // Build a title cache for ancestry resolution (avoids redundant API calls)
    const titleCache = new Map<
      string,
      { id: string; title: string; parentPageId: string | null }
    >();
    for (const p of pages) {
      titleCache.set(p.id, {
        id: p.id,
        title: extractTitle(p),
        parentPageId: getParentId(p),
      });
    }

    // Ancestry resolver: uses cache first, then API (tries page, then database)
    const getPageTitle = async (objectId: string) => {
      const cached = titleCache.get(objectId);
      if (cached) return cached;
      // Try as a page first, then as a database (wiki databases are not pages)
      const fetched = await getPage(connectionId, token, objectId);
      if (fetched) {
        const entry = {
          id: fetched.id,
          title: extractTitle(fetched),
          parentPageId: getParentId(fetched),
        };
        titleCache.set(objectId, entry);
        return entry;
      }
      const db = await getDatabase(connectionId, token, objectId);
      if (db) {
        titleCache.set(objectId, db);
        return db;
      }
      return null;
    };

    for (const page of pages) {
      seenNotionIds.add(page.id);
      const title = extractTitle(page);

      // Resolve full ancestry path via parent chain
      const ancestry = await resolveAncestry(page, title, getPageTitle);
      const ancestorIds = [];
      let current = getParentId(page);
      const seen = new Set<string>(); // Cycle detection
      for (let d = 0; d < 10 && current; d++) {
        if (seen.has(current)) break;
        seen.add(current);
        ancestorIds.push(current);
        const ancestor = await getPageTitle(current);
        current = ancestor?.parentPageId || null;
      }

      const classification = classifyWithVerifiedPath(
        page.id,
        title,
        ancestry.pathString,
        ancestorIds,
        approvedRoots
      );

      if (!classification.approvedRoot) continue;

      if (classification.isExcluded) {
        await upsertPage(
          db,
          connectionId,
          classification.approvedRoot.id,
          page,
          title,
          classification.accessClassification || 'employee_safe',
          true,
          classification.exclusionReason
        );
        result.pagesExcluded++;
        continue;
      }

      await upsertPage(
        db,
        connectionId,
        classification.approvedRoot.id,
        page,
        title,
        classification.accessClassification!,
        false,
        null
      );
      result.pagesDiscovered++;
    }

    // Revoke pages no longer visible
    const { data: indexed } = await db
      .from('hr_knowledge_pages')
      .select('id, notion_page_id')
      .eq('connection_id', connectionId)
      .not('sync_status', 'in', '("revoked","excluded")');

    for (const p of indexed || []) {
      if (!seenNotionIds.has(p.notion_page_id)) {
        await revokePage(db, p.id, 'not_in_search_results');
        result.pagesRevoked++;
      }
    }

    // Update connection
    await db
      .from('hr_notion_connections')
      .update({
        last_sync_at: new Date().toISOString(),
        last_sync_status: 'success',
        last_auth_verified_at: new Date().toISOString(),
      })
      .eq('id', connectionId);
  } catch (err) {
    if (err instanceof NotionAuthError) {
      await deactivateConnection(db, connectionId);
      result.error = 'Authentication failed';
    } else {
      result.error = err instanceof Error ? err.message : String(err);
      await db
        .from('hr_notion_connections')
        .update({
          last_sync_status: 'error',
          last_sync_error: result.error,
        })
        .eq('id', connectionId);
    }
  }

  return result;
}

/**
 * Incremental verification — re-check all indexed pages.
 * Blocked when HR_NOTION_SYNC_ENABLED != 'true'.
 */
export async function incrementalVerification(
  db: SupabaseClient,
  connectionId: string,
  token: string,
  approvedRoots: ApprovedRoot[]
): Promise<SyncResult> {
  if (!isNotionSyncEnabled()) {
    return {
      pagesDiscovered: 0,
      pagesUpdated: 0,
      pagesRevoked: 0,
      pagesExcluded: 0,
      error: SYNC_DISABLED_ERROR,
    };
  }

  const result: SyncResult = {
    pagesDiscovered: 0,
    pagesUpdated: 0,
    pagesRevoked: 0,
    pagesExcluded: 0,
    error: null,
  };

  try {
    const { data: pages } = await db
      .from('hr_knowledge_pages')
      .select('id, notion_page_id, approved_root_id, notion_last_edited, content_hash')
      .eq('connection_id', connectionId)
      .not('sync_status', 'in', '("revoked","excluded")')
      .order('last_verified_at', { ascending: true, nullsFirst: true });

    for (const page of pages || []) {
      const notionPage = await getPage(connectionId, token, page.notion_page_id);

      if (!notionPage) {
        await revokePage(db, page.id, 'access_lost');
        result.pagesRevoked++;
        continue;
      }

      // Re-verify root ancestry via parent chain (pages and databases)
      const title = extractTitle(notionPage);
      const ancestorIds: string[] = [];
      let verifyParent = getParentId(notionPage);
      const verifySeen = new Set<string>();
      for (let d = 0; d < 10 && verifyParent; d++) {
        if (verifySeen.has(verifyParent)) break;
        verifySeen.add(verifyParent);
        ancestorIds.push(verifyParent);
        // Try as page first, then database
        const ancestor = await getPage(connectionId, token, verifyParent);
        if (ancestor) {
          verifyParent = getParentId(ancestor);
        } else {
          const db = await getDatabase(connectionId, token, verifyParent);
          verifyParent = db?.parentPageId || null;
        }
      }
      const classification = classifyWithVerifiedPath(
        notionPage.id,
        title,
        title,
        ancestorIds,
        approvedRoots
      );
      if (
        !classification.approvedRoot ||
        classification.approvedRoot.id !== page.approved_root_id
      ) {
        await revokePage(db, page.id, 'moved_outside_approved_root');
        result.pagesRevoked++;
        continue;
      }

      // Update verification timestamp
      await db
        .from('hr_knowledge_pages')
        .update({
          last_verified_at: new Date().toISOString(),
        })
        .eq('id', page.id);

      // Re-sync content if changed
      if (notionPage.last_edited_time > (page.notion_last_edited || '')) {
        await syncPageContent(db, page.id, connectionId, token, page.notion_page_id);
        result.pagesUpdated++;
      }
    }

    await db
      .from('hr_notion_connections')
      .update({
        last_sync_at: new Date().toISOString(),
        last_sync_status: 'success',
        last_auth_verified_at: new Date().toISOString(),
      })
      .eq('id', connectionId);
  } catch (err) {
    if (err instanceof NotionAuthError) {
      await deactivateConnection(db, connectionId);
      result.error = 'Authentication failed';
    } else {
      result.error = err instanceof Error ? err.message : String(err);
    }
  }

  return result;
}

/**
 * Sync a single page's content — extract text, chunk, and store.
 * Blocked when HR_NOTION_SYNC_ENABLED != 'true'.
 *
 * VERSION PRESERVATION (C8X-107BT-A-QA3):
 * - Preserves chunks for content hashes that have active approvals
 * - New revisions are staged separately using their content hash
 * - Uses upsert to handle duplicate sync events safely
 * - Retrieval continues to work for approved versions while new
 *   content awaits approval
 */
export async function syncPageContent(
  db: SupabaseClient,
  pageId: string,
  connectionId: string,
  token: string,
  notionPageId: string
): Promise<void> {
  if (!isNotionSyncEnabled()) return;

  const { text, blocks } = await fetchPageBlocks(connectionId, token, notionPageId);
  await stagePageVersion(db, pageId, text, blocks);
}

// ── Page Version Staging (RISK-02 mitigation) ─────────────

/** Chunking parameters — shared by staging and dry-run planning. */
const CHUNK_MAX_CHARS = 1500;
const CHUNK_OVERLAP = 200;

type ExtractedBlocks = Array<{ id: string; type: string; text: string; heading?: string }>;

export interface PageVersionPlan {
  hash: string;
  chunks: Chunk[];
  charCount: number;
}

/**
 * Deterministically plan a page version: content hash and chunk list.
 * Pure — used by staging and by dry-run review (no database access).
 */
export function planPageVersion(text: string, blocks: ExtractedBlocks): PageVersionPlan {
  return {
    hash: createHash('sha256').update(text, 'utf8').digest('hex'),
    chunks: splitIntoChunks(text, blocks, CHUNK_MAX_CHARS, CHUNK_OVERLAP),
    charCount: text.length,
  };
}

export type StageStatus = 'unchanged' | 'staged' | 'repaired';

export interface StageResult {
  hash: string;
  chunkCount: number;
  status: StageStatus;
}

/** Raised when staging cannot guarantee a complete, consistent version. */
export class StagingIntegrityError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'StagingIntegrityError';
  }
}

/**
 * Stage a page version with completeness guarantees (RISK-02 mitigation).
 *
 * Previous behavior: per-chunk upserts with unchecked errors, after which the
 * page content_hash was advanced unconditionally. A single failed insert left
 * a permanently partial version (later re-syncs saw "chunks exist" and
 * skipped), which could then be approved.
 *
 * Guarantees:
 * 1. All chunks for a version are written in ONE bulk upsert (one INSERT
 *    statement — all-or-nothing).
 * 2. Every database error is checked; any failure throws before the page
 *    content_hash is advanced.
 * 3. Chunk count for the hash is verified equal to the plan before the page
 *    content_hash is advanced.
 * 4. A previously partial, UNAPPROVED version is deleted and rewritten
 *    ("repaired"). A partial APPROVED version raises StagingIntegrityError.
 *
 * Concurrency: callers must hold the sync lease (hr_wiki_sync) so that only
 * one worker stages pages at a time. Cross-page atomicity in the database
 * requires migration 022 (prepared, not applied).
 */
export async function stagePageVersion(
  db: SupabaseClient,
  pageId: string,
  text: string,
  blocks: ExtractedBlocks
): Promise<StageResult> {
  const plan = planPageVersion(text, blocks);
  const expected = plan.chunks.length;

  const { data: page, error: pageErr } = await db
    .from('hr_knowledge_pages')
    .select('content_hash')
    .eq('id', pageId)
    .single();
  if (pageErr) throw new StagingIntegrityError(`Page lookup failed: ${pageErr.message}`);

  const existingCount = await countChunks(db, pageId, plan.hash);

  if (page?.content_hash === plan.hash && existingCount === expected) {
    return { hash: plan.hash, chunkCount: expected, status: 'unchanged' };
  }

  let status: StageStatus = 'staged';

  if (existingCount !== expected) {
    if (existingCount > 0) {
      // Partial or inconsistent version on record for this hash.
      if (await hasActiveApproval(db, pageId, plan.hash)) {
        throw new StagingIntegrityError(
          `Approved version ${plan.hash.slice(0, 16)} has ${existingCount}/${expected} chunks; manual review required`
        );
      }
      const { error: delErr } = await db
        .from('hr_knowledge_chunks')
        .delete()
        .eq('page_id', pageId)
        .eq('page_content_hash', plan.hash);
      if (delErr)
        throw new StagingIntegrityError(`Partial version cleanup failed: ${delErr.message}`);
      status = 'repaired';
    }

    // Remove other unapproved versions (atomic RPC from migration 021)
    await deleteUnapprovedChunks(db, pageId, plan.hash);

    const rows = plan.chunks.map((c, i) => ({
      page_id: pageId,
      chunk_index: i,
      page_content_hash: plan.hash,
      content_text: c.text,
      content_hash: createHash('sha256').update(c.text, 'utf8').digest('hex'),
      notion_block_ids: c.blockIds,
      heading_path: c.headingPath,
      first_block_id: c.firstBlockId,
    }));

    if (rows.length > 0) {
      const { error: insErr } = await db
        .from('hr_knowledge_chunks')
        .upsert(rows, { onConflict: 'page_id,chunk_index,page_content_hash' });
      if (insErr) throw new StagingIntegrityError(`Chunk insert failed: ${insErr.message}`);
    }

    const written = await countChunks(db, pageId, plan.hash);
    if (written !== expected) {
      throw new StagingIntegrityError(
        `Chunk count mismatch after insert: ${written}/${expected} for ${plan.hash.slice(0, 16)}`
      );
    }
  }

  const { error: updErr } = await db
    .from('hr_knowledge_pages')
    .update({
      content_hash: plan.hash,
      last_synced_at: new Date().toISOString(),
      sync_status: 'synced',
    })
    .eq('id', pageId);
  if (updErr) throw new StagingIntegrityError(`Page update failed: ${updErr.message}`);

  return { hash: plan.hash, chunkCount: expected, status };
}

async function countChunks(db: SupabaseClient, pageId: string, hash: string): Promise<number> {
  const { count, error } = await db
    .from('hr_knowledge_chunks')
    .select('id', { count: 'exact', head: true })
    .eq('page_id', pageId)
    .eq('page_content_hash', hash);
  if (error) throw new StagingIntegrityError(`Chunk count failed: ${error.message}`);
  return count ?? 0;
}

async function hasActiveApproval(
  db: SupabaseClient,
  pageId: string,
  hash: string
): Promise<boolean> {
  const { count, error } = await db
    .from('hr_page_approvals')
    .select('id', { count: 'exact', head: true })
    .eq('knowledge_page_id', pageId)
    .eq('approved_content_hash', hash)
    .is('revoked_at', null);
  if (error) throw new StagingIntegrityError(`Approval lookup failed: ${error.message}`);
  return (count ?? 0) > 0;
}

/**
 * Delete chunks that don't have active approvals.
 *
 * CONCURRENCY SAFETY (C8X-107BT-A-QA3):
 * Uses hr_delete_unapproved_chunks PostgreSQL function which performs
 * the approval query and deletion in a single atomic statement.
 * This prevents race conditions where an approval could be committed
 * between querying approvals and deleting chunks.
 *
 * Preserves chunks for any content hash that has:
 * - A non-revoked approval (revoked_at IS NULL)
 * - The new hash being synced (even if not yet approved)
 *
 * This is called during sync to clean up orphaned chunks while
 * preserving approved versions for retrieval.
 */
async function deleteUnapprovedChunks(
  db: SupabaseClient,
  pageId: string,
  newHash: string
): Promise<void> {
  // Use atomic PostgreSQL function to prevent race between query and delete
  // See migration 021 for function definition
  const { error } = await db.rpc('hr_delete_unapproved_chunks', {
    p_page_id: pageId,
    p_new_hash: newHash,
  });

  if (error) {
    // Log but don't fail - chunk cleanup is non-critical
    console.error(
      `[Notion Sync] Failed to delete unapproved chunks for page ${pageId}:`,
      error.message
    );
  }
}

/**
 * Deactivate a connection — immediately blocks retrieval.
 */
export async function deactivateConnection(
  db: SupabaseClient,
  connectionId: string
): Promise<void> {
  await db
    .from('hr_notion_connections')
    .update({
      is_active: false,
      last_sync_status: 'error',
      last_sync_error: 'Authentication failed (401)',
    })
    .eq('id', connectionId);
  console.log(`[Notion Sync] Connection ${connectionId} deactivated — retrieval blocked`);
}

/**
 * Revoke a page — delete chunks, mark status.
 */
export async function revokePage(
  db: SupabaseClient,
  pageId: string,
  reason: string
): Promise<void> {
  await db.from('hr_knowledge_chunks').delete().eq('page_id', pageId);
  await db
    .from('hr_knowledge_pages')
    .update({
      sync_status: 'revoked',
      sync_error: reason,
      updated_at: new Date().toISOString(),
    })
    .eq('id', pageId);
}

// ============================================================
// Helpers
// ============================================================

async function upsertPage(
  db: SupabaseClient,
  connectionId: string,
  approvedRootId: string,
  page: NotionPage,
  title: string,
  accessClassification: string,
  isExcluded: boolean,
  exclusionReason: string | null
): Promise<void> {
  await db.from('hr_knowledge_pages').upsert(
    {
      connection_id: connectionId,
      approved_root_id: approvedRootId,
      notion_page_id: page.id,
      title,
      parent_notion_id: page.parent?.page_id || null,
      page_url: page.url,
      access_classification: accessClassification,
      notion_last_edited: page.last_edited_time,
      is_excluded: isExcluded,
      exclusion_reason: exclusionReason,
      sync_status: isExcluded ? 'excluded' : 'pending',
      updated_at: new Date().toISOString(),
    },
    { onConflict: 'connection_id,notion_page_id' }
  );
}

function extractTitle(page: NotionPage): string {
  const titleProp = Object.values(page.properties || {}).find(
    (p: unknown) => (p as { type?: string })?.type === 'title'
  ) as { title?: Array<{ plain_text: string }> } | undefined;
  return titleProp?.title?.map((t) => t.plain_text).join('') || 'Untitled';
}

export interface Chunk {
  text: string;
  blockIds: string[];
  headingPath: string[];
  firstBlockId: string | null;
}

function splitIntoChunks(
  _fullText: string,
  blocks: Array<{ id: string; type: string; text: string; heading?: string }>,
  maxChars: number,
  overlap: number
): Chunk[] {
  const chunks: Chunk[] = [];
  let current: Chunk = { text: '', blockIds: [], headingPath: [], firstBlockId: null };
  const headingStack: string[] = [];

  for (const block of blocks) {
    if (block.heading) {
      headingStack.length = 0; // Reset for simplicity; could track depth
      headingStack.push(block.heading);
    }

    const newText = current.text ? `${current.text}\n${block.text}` : block.text;

    if (newText.length > maxChars && current.text.length > 0) {
      chunks.push({ ...current });
      // Start new chunk with overlap
      const overlapText = current.text.slice(-overlap);
      current = {
        text: overlapText + '\n' + block.text,
        blockIds: [block.id],
        headingPath: [...headingStack],
        firstBlockId: block.id,
      };
    } else {
      current.text = newText;
      current.blockIds.push(block.id);
      if (!current.firstBlockId) current.firstBlockId = block.id;
      current.headingPath = [...headingStack];
    }
  }

  if (current.text.length > 0) chunks.push(current);
  return chunks;
}
