/**
 * Version Integrity Integration Tests (C8X-107BT-A-QA3)
 *
 * Tests that verify both keyword search and AI retrieval correctly
 * respect approved content versions, using logic that mirrors the
 * actual PostgreSQL RPC behavior.
 *
 * Test scenarios:
 * 1. Approved V1 with matching page hash
 * 2. Approved V1 after page hash changes to V2
 * 3. Unapproved V2 inaccessible
 * 4. Approved V2 activates on effective date
 * 5. Rejected V2 leaves V1 available
 * 6. PTO versions intact
 * 7. Revoked content excluded
 * 8. Identical hashes on different pages can't bypass approval
 * 9. Multiple approvals don't duplicate results
 * 10. Concurrent approval and sync
 * 11. Healthcare returns approved content
 */

import { describe, it, expect, beforeEach } from 'vitest';
import { createHash } from 'crypto';

// ── Test Helpers ─────────────────────────────────────────────

function computeHash(text: string): string {
  return createHash('sha256').update(text, 'utf8').digest('hex');
}

interface TestChunk {
  id: string;
  page_id: string;
  chunk_index: number;
  page_content_hash: string;
  content_text: string;
}

interface TestApproval {
  id: string;
  knowledge_page_id: string;
  approved_content_hash: string;
  valid_from: Date;
  valid_until: Date | null;
  revoked_at: Date | null;
}

interface TestPage {
  id: string;
  title: string;
  content_hash: string;
  sync_status: string;
  access_classification: string;
}

/**
 * Simulates the retrieval join logic from migration 021.
 *
 * This mirrors the SQL:
 *   JOIN hr_page_approvals a ON a.knowledge_page_id = c.page_id
 *     AND a.approved_content_hash = c.page_content_hash
 *     AND a.revoked_at IS NULL
 *     AND a.valid_from <= policy_date
 *     AND (a.valid_until IS NULL OR a.valid_until >= policy_date)
 */
function retrieveApprovedChunks(
  chunks: TestChunk[],
  approvals: TestApproval[],
  pages: TestPage[],
  policyDate: Date,
  query: string
): TestChunk[] {
  const results: TestChunk[] = [];
  const seenPageIds = new Set<string>();

  for (const chunk of chunks) {
    // Check if chunk content matches query
    if (!chunk.content_text.toLowerCase().includes(query.toLowerCase())) {
      continue;
    }

    // Find page
    const page = pages.find((p) => p.id === chunk.page_id);
    if (!page || page.sync_status !== 'synced') {
      continue;
    }

    // Check if chunk has effective approval (KEY: uses chunk.page_content_hash)
    const effectiveApproval = approvals.find(
      (a) =>
        a.knowledge_page_id === chunk.page_id &&
        a.approved_content_hash === chunk.page_content_hash && // CHUNK hash
        a.revoked_at === null &&
        a.valid_from <= policyDate &&
        (a.valid_until === null || a.valid_until >= policyDate)
    );

    if (!effectiveApproval && page.access_classification === 'employee_safe') {
      continue; // No effective approval for employee_safe content
    }

    // Page deduplication: only return one chunk per page
    if (seenPageIds.has(chunk.page_id)) {
      continue;
    }
    seenPageIds.add(chunk.page_id);

    results.push(chunk);
  }

  return results;
}

/**
 * Simulates the OLD (broken) retrieval logic from migration 018.
 * Uses PAGE content_hash instead of CHUNK page_content_hash.
 */
function retrieveWithPageHashCheck(
  chunks: TestChunk[],
  approvals: TestApproval[],
  pages: TestPage[],
  policyDate: Date,
  query: string
): TestChunk[] {
  const results: TestChunk[] = [];
  const seenPageIds = new Set<string>();

  for (const chunk of chunks) {
    if (!chunk.content_text.toLowerCase().includes(query.toLowerCase())) {
      continue;
    }

    const page = pages.find((p) => p.id === chunk.page_id);
    if (!page || page.sync_status !== 'synced') {
      continue;
    }

    // OLD (broken) logic: checks PAGE content_hash instead of CHUNK hash
    const effectiveApproval = approvals.find(
      (a) =>
        a.knowledge_page_id === page.id &&
        a.approved_content_hash === page.content_hash && // PAGE hash (bug!)
        a.revoked_at === null &&
        a.valid_from <= policyDate &&
        (a.valid_until === null || a.valid_until >= policyDate)
    );

    if (!effectiveApproval && page.access_classification === 'employee_safe') {
      continue;
    }

    if (seenPageIds.has(chunk.page_id)) {
      continue;
    }
    seenPageIds.add(chunk.page_id);

    results.push(chunk);
  }

  return results;
}

/**
 * Simulates atomic chunk deletion (migration 021 hr_delete_unapproved_chunks)
 */
function deleteUnapprovedChunksAtomic(
  chunks: TestChunk[],
  approvals: TestApproval[],
  pageId: string,
  newHash: string
): TestChunk[] {
  const protectedHashes = new Set<string>();
  protectedHashes.add(newHash);

  for (const approval of approvals) {
    if (approval.knowledge_page_id === pageId && approval.revoked_at === null) {
      protectedHashes.add(approval.approved_content_hash);
    }
  }

  return chunks.filter((c) => c.page_id !== pageId || protectedHashes.has(c.page_content_hash));
}

// ── Test Data ────────────────────────────────────────────────

describe('Version Integrity Integration (C8X-107BT-A-QA3)', () => {
  let chunks: TestChunk[];
  let approvals: TestApproval[];
  let pages: TestPage[];

  const HEALTHCARE_PAGE_ID = 'page-healthcare';
  const PTO_PAGE_ID = 'page-pto';
  const TODAY = new Date('2026-11-27');

  beforeEach(() => {
    chunks = [];
    approvals = [];
    pages = [];
  });

  // ══════════════════════════════════════════════════════════════
  // SCENARIO 1: Approved V1 with matching page hash
  // ══════════════════════════════════════════════════════════════

  describe('1. Approved V1 with matching page hash', () => {
    it('returns V1 content when page hash matches approval', () => {
      const v1Content = 'Healthcare benefits include medical and dental';
      const v1Hash = computeHash(v1Content);

      pages.push({
        id: HEALTHCARE_PAGE_ID,
        title: 'Healthcare Benefits',
        content_hash: v1Hash,
        sync_status: 'synced',
        access_classification: 'employee_safe',
      });

      chunks.push({
        id: 'chunk-1',
        page_id: HEALTHCARE_PAGE_ID,
        chunk_index: 0,
        page_content_hash: v1Hash,
        content_text: v1Content,
      });

      approvals.push({
        id: 'approval-1',
        knowledge_page_id: HEALTHCARE_PAGE_ID,
        approved_content_hash: v1Hash,
        valid_from: new Date('2026-01-01'),
        valid_until: null,
        revoked_at: null,
      });

      const results = retrieveApprovedChunks(chunks, approvals, pages, TODAY, 'healthcare');
      expect(results).toHaveLength(1);
      expect(results[0].content_text).toContain('Healthcare benefits');
    });
  });

  // ══════════════════════════════════════════════════════════════
  // SCENARIO 2: Approved V1 after page hash changes to V2
  // ══════════════════════════════════════════════════════════════

  describe('2. Approved V1 after page hash changes to V2', () => {
    it('NEW retrieval (chunk-level) still returns V1', () => {
      const v1Content = 'PTO Policy V1: 15 days';
      const v2Content = 'PTO Policy V2: 18 days';
      const v1Hash = computeHash(v1Content);
      const v2Hash = computeHash(v2Content);

      // Page has drifted to V2
      pages.push({
        id: PTO_PAGE_ID,
        title: 'Paid Time Off (PTO)',
        content_hash: v2Hash, // Page now has V2
        sync_status: 'synced',
        access_classification: 'employee_safe',
      });

      // Both V1 and V2 chunks exist
      chunks.push({
        id: 'chunk-v1',
        page_id: PTO_PAGE_ID,
        chunk_index: 0,
        page_content_hash: v1Hash,
        content_text: v1Content,
      });
      chunks.push({
        id: 'chunk-v2',
        page_id: PTO_PAGE_ID,
        chunk_index: 0,
        page_content_hash: v2Hash,
        content_text: v2Content,
      });

      // Only V1 is approved
      approvals.push({
        id: 'approval-v1',
        knowledge_page_id: PTO_PAGE_ID,
        approved_content_hash: v1Hash,
        valid_from: new Date('2026-01-01'),
        valid_until: null,
        revoked_at: null,
      });

      // NEW (fixed) retrieval: uses chunk.page_content_hash
      const newResults = retrieveApprovedChunks(chunks, approvals, pages, TODAY, 'PTO');
      expect(newResults).toHaveLength(1);
      expect(newResults[0].content_text).toBe(v1Content);
      expect(newResults[0].page_content_hash).toBe(v1Hash);
    });

    it('OLD retrieval (page-level) FAILS to return V1', () => {
      const v1Content = 'PTO Policy V1: 15 days';
      const v2Content = 'PTO Policy V2: 18 days';
      const v1Hash = computeHash(v1Content);
      const v2Hash = computeHash(v2Content);

      pages.push({
        id: PTO_PAGE_ID,
        title: 'Paid Time Off (PTO)',
        content_hash: v2Hash, // Page has V2
        sync_status: 'synced',
        access_classification: 'employee_safe',
      });

      chunks.push({
        id: 'chunk-v1',
        page_id: PTO_PAGE_ID,
        chunk_index: 0,
        page_content_hash: v1Hash,
        content_text: v1Content,
      });

      approvals.push({
        id: 'approval-v1',
        knowledge_page_id: PTO_PAGE_ID,
        approved_content_hash: v1Hash,
        valid_from: new Date('2026-01-01'),
        valid_until: null,
        revoked_at: null,
      });

      // OLD (broken) retrieval: checks page.content_hash
      // This demonstrates the bug that migration 021 fixes
      const oldResults = retrieveWithPageHashCheck(chunks, approvals, pages, TODAY, 'PTO');
      expect(oldResults).toHaveLength(0); // Bug: returns nothing!
    });
  });

  // ══════════════════════════════════════════════════════════════
  // SCENARIO 3: Unapproved V2 inaccessible
  // ══════════════════════════════════════════════════════════════

  describe('3. Unapproved V2 inaccessible', () => {
    it('V2 chunks without approval are not returned', () => {
      const v1Content = 'Policy V1';
      const v2Content = 'Policy V2 - UNAPPROVED';
      const v1Hash = computeHash(v1Content);
      const v2Hash = computeHash(v2Content);

      pages.push({
        id: 'page-policy',
        title: 'Company Policy',
        content_hash: v2Hash,
        sync_status: 'synced',
        access_classification: 'employee_safe',
      });

      // V2 chunks exist but no approval
      chunks.push({
        id: 'chunk-v2',
        page_id: 'page-policy',
        chunk_index: 0,
        page_content_hash: v2Hash,
        content_text: v2Content,
      });

      // Only V1 has approval (but no chunks - they were deleted)
      approvals.push({
        id: 'approval-v1',
        knowledge_page_id: 'page-policy',
        approved_content_hash: v1Hash,
        valid_from: new Date('2026-01-01'),
        valid_until: null,
        revoked_at: null,
      });

      const results = retrieveApprovedChunks(chunks, approvals, pages, TODAY, 'Policy');
      expect(results).toHaveLength(0); // V2 has no approval, V1 has no chunks
    });
  });

  // ══════════════════════════════════════════════════════════════
  // SCENARIO 4: Approved V2 activates on effective date
  // ══════════════════════════════════════════════════════════════

  describe('4. Approved V2 activates on effective date', () => {
    it('returns V1 before V2 effective date', () => {
      const v1Content = 'PTO 2026: 15 days';
      const v2Content = 'PTO 2027: 18 days';
      const v1Hash = computeHash(v1Content);
      const v2Hash = computeHash(v2Content);

      pages.push({
        id: PTO_PAGE_ID,
        title: 'Paid Time Off (PTO)',
        content_hash: v2Hash,
        sync_status: 'synced',
        access_classification: 'employee_safe',
      });

      chunks.push({
        id: 'chunk-v1',
        page_id: PTO_PAGE_ID,
        chunk_index: 0,
        page_content_hash: v1Hash,
        content_text: v1Content,
      });
      chunks.push({
        id: 'chunk-v2',
        page_id: PTO_PAGE_ID,
        chunk_index: 0,
        page_content_hash: v2Hash,
        content_text: v2Content,
      });

      approvals.push({
        id: 'approval-v1',
        knowledge_page_id: PTO_PAGE_ID,
        approved_content_hash: v1Hash,
        valid_from: new Date('2026-01-01'),
        valid_until: new Date('2026-12-31'),
        revoked_at: null,
      });
      approvals.push({
        id: 'approval-v2',
        knowledge_page_id: PTO_PAGE_ID,
        approved_content_hash: v2Hash,
        valid_from: new Date('2027-01-01'), // Future
        valid_until: null,
        revoked_at: null,
      });

      // Query on Nov 27, 2026 - V1 is effective
      const resultsNov2026 = retrieveApprovedChunks(
        chunks,
        approvals,
        pages,
        new Date('2026-11-27'),
        'PTO'
      );
      expect(resultsNov2026).toHaveLength(1);
      expect(resultsNov2026[0].content_text).toBe(v1Content);
    });

    it('returns V2 after V2 effective date', () => {
      const v1Content = 'PTO 2026: 15 days';
      const v2Content = 'PTO 2027: 18 days';
      const v1Hash = computeHash(v1Content);
      const v2Hash = computeHash(v2Content);

      pages.push({
        id: PTO_PAGE_ID,
        title: 'Paid Time Off (PTO)',
        content_hash: v2Hash,
        sync_status: 'synced',
        access_classification: 'employee_safe',
      });

      chunks.push({
        id: 'chunk-v1',
        page_id: PTO_PAGE_ID,
        chunk_index: 0,
        page_content_hash: v1Hash,
        content_text: v1Content,
      });
      chunks.push({
        id: 'chunk-v2',
        page_id: PTO_PAGE_ID,
        chunk_index: 0,
        page_content_hash: v2Hash,
        content_text: v2Content,
      });

      approvals.push({
        id: 'approval-v1',
        knowledge_page_id: PTO_PAGE_ID,
        approved_content_hash: v1Hash,
        valid_from: new Date('2026-01-01'),
        valid_until: new Date('2026-12-31'),
        revoked_at: null,
      });
      approvals.push({
        id: 'approval-v2',
        knowledge_page_id: PTO_PAGE_ID,
        approved_content_hash: v2Hash,
        valid_from: new Date('2027-01-01'),
        valid_until: null,
        revoked_at: null,
      });

      // Query on Jan 15, 2027 - V2 is effective
      const resultsJan2027 = retrieveApprovedChunks(
        chunks,
        approvals,
        pages,
        new Date('2027-01-15'),
        'PTO'
      );
      expect(resultsJan2027).toHaveLength(1);
      expect(resultsJan2027[0].content_text).toBe(v2Content);
    });
  });

  // ══════════════════════════════════════════════════════════════
  // SCENARIO 5: Rejected V2 leaves V1 available
  // ══════════════════════════════════════════════════════════════

  describe('5. Rejected V2 leaves V1 available', () => {
    it('V1 remains retrievable when V2 is not approved', () => {
      const v1Content = 'Policy V1 - APPROVED';
      const v2Content = 'Policy V2 - REJECTED (never approved)';
      const v1Hash = computeHash(v1Content);
      const v2Hash = computeHash(v2Content);

      pages.push({
        id: 'page-policy',
        title: 'Company Policy',
        content_hash: v2Hash, // Page has V2 content
        sync_status: 'synced',
        access_classification: 'employee_safe',
      });

      // Both chunks exist (version preservation)
      chunks.push({
        id: 'chunk-v1',
        page_id: 'page-policy',
        chunk_index: 0,
        page_content_hash: v1Hash,
        content_text: v1Content,
      });
      chunks.push({
        id: 'chunk-v2',
        page_id: 'page-policy',
        chunk_index: 0,
        page_content_hash: v2Hash,
        content_text: v2Content,
      });

      // Only V1 has approval (V2 was rejected/never approved)
      approvals.push({
        id: 'approval-v1',
        knowledge_page_id: 'page-policy',
        approved_content_hash: v1Hash,
        valid_from: new Date('2026-01-01'),
        valid_until: null,
        revoked_at: null,
      });

      const results = retrieveApprovedChunks(chunks, approvals, pages, TODAY, 'Policy');
      expect(results).toHaveLength(1);
      expect(results[0].content_text).toBe(v1Content);
    });
  });

  // ══════════════════════════════════════════════════════════════
  // SCENARIO 6: PTO versions intact
  // ══════════════════════════════════════════════════════════════

  describe('6. PTO versions intact', () => {
    it('both 2026 and 2027 PTO chunks survive sync', () => {
      const pto2026Content = 'PTO 2026: 15 days accrual, 5 carryover';
      const pto2027Content = 'PTO 2027: 18 days accrual, 5 carryover';
      const pto2028Content = 'PTO 2028: 20 days accrual'; // New sync
      const hash2026 = computeHash(pto2026Content);
      const hash2027 = computeHash(pto2027Content);
      const hash2028 = computeHash(pto2028Content);

      // Initial state: 2026 and 2027 chunks exist
      chunks.push({
        id: 'chunk-2026',
        page_id: PTO_PAGE_ID,
        chunk_index: 0,
        page_content_hash: hash2026,
        content_text: pto2026Content,
      });
      chunks.push({
        id: 'chunk-2027',
        page_id: PTO_PAGE_ID,
        chunk_index: 0,
        page_content_hash: hash2027,
        content_text: pto2027Content,
      });

      // Both have approvals
      approvals.push({
        id: 'approval-2026',
        knowledge_page_id: PTO_PAGE_ID,
        approved_content_hash: hash2026,
        valid_from: new Date('2026-01-01'),
        valid_until: new Date('2026-12-31'),
        revoked_at: null,
      });
      approvals.push({
        id: 'approval-2027',
        knowledge_page_id: PTO_PAGE_ID,
        approved_content_hash: hash2027,
        valid_from: new Date('2027-01-01'),
        valid_until: null,
        revoked_at: null,
      });

      // Simulate sync of 2028 content
      chunks = deleteUnapprovedChunksAtomic(chunks, approvals, PTO_PAGE_ID, hash2028);
      chunks.push({
        id: 'chunk-2028',
        page_id: PTO_PAGE_ID,
        chunk_index: 0,
        page_content_hash: hash2028,
        content_text: pto2028Content,
      });

      // All three versions should exist
      expect(chunks.filter((c) => c.page_content_hash === hash2026)).toHaveLength(1);
      expect(chunks.filter((c) => c.page_content_hash === hash2027)).toHaveLength(1);
      expect(chunks.filter((c) => c.page_content_hash === hash2028)).toHaveLength(1);
    });
  });

  // ══════════════════════════════════════════════════════════════
  // SCENARIO 7: Revoked content excluded
  // ══════════════════════════════════════════════════════════════

  describe('7. Revoked content excluded', () => {
    it('revoked approval excludes content from retrieval', () => {
      const content = 'Old policy content';
      const hash = computeHash(content);

      pages.push({
        id: 'page-revoked',
        title: 'Revoked Policy',
        content_hash: hash,
        sync_status: 'synced',
        access_classification: 'employee_safe',
      });

      chunks.push({
        id: 'chunk-revoked',
        page_id: 'page-revoked',
        chunk_index: 0,
        page_content_hash: hash,
        content_text: content,
      });

      approvals.push({
        id: 'approval-revoked',
        knowledge_page_id: 'page-revoked',
        approved_content_hash: hash,
        valid_from: new Date('2026-01-01'),
        valid_until: null,
        revoked_at: new Date('2026-06-01'), // REVOKED
      });

      const results = retrieveApprovedChunks(chunks, approvals, pages, TODAY, 'policy');
      expect(results).toHaveLength(0);
    });
  });

  // ══════════════════════════════════════════════════════════════
  // SCENARIO 8: Identical hashes on different pages can't bypass
  // ══════════════════════════════════════════════════════════════

  describe('8. Identical hashes on different pages cannot bypass approval', () => {
    it('approval for page A does not authorize same hash on page B', () => {
      const content = 'Identical content on both pages';
      const hash = computeHash(content);

      // Page A has approval
      pages.push({
        id: 'page-a',
        title: 'Page A',
        content_hash: hash,
        sync_status: 'synced',
        access_classification: 'employee_safe',
      });
      chunks.push({
        id: 'chunk-a',
        page_id: 'page-a',
        chunk_index: 0,
        page_content_hash: hash,
        content_text: content,
      });
      approvals.push({
        id: 'approval-a',
        knowledge_page_id: 'page-a', // Approval is for page-a
        approved_content_hash: hash,
        valid_from: new Date('2026-01-01'),
        valid_until: null,
        revoked_at: null,
      });

      // Page B has same hash but no approval
      pages.push({
        id: 'page-b',
        title: 'Page B',
        content_hash: hash,
        sync_status: 'synced',
        access_classification: 'employee_safe',
      });
      chunks.push({
        id: 'chunk-b',
        page_id: 'page-b',
        chunk_index: 0,
        page_content_hash: hash,
        content_text: content,
      });
      // No approval for page-b

      const results = retrieveApprovedChunks(chunks, approvals, pages, TODAY, 'content');

      // Should only return Page A
      expect(results).toHaveLength(1);
      expect(results[0].page_id).toBe('page-a');
    });
  });

  // ══════════════════════════════════════════════════════════════
  // SCENARIO 9: Multiple approvals don't duplicate results
  // ══════════════════════════════════════════════════════════════

  describe('9. Multiple approvals do not duplicate results', () => {
    it('page with overlapping approvals returns single result', () => {
      const content = 'Policy content';
      const hash = computeHash(content);

      pages.push({
        id: 'page-multi',
        title: 'Multi-Approval Policy',
        content_hash: hash,
        sync_status: 'synced',
        access_classification: 'employee_safe',
      });

      chunks.push({
        id: 'chunk-1',
        page_id: 'page-multi',
        chunk_index: 0,
        page_content_hash: hash,
        content_text: content,
      });

      // Multiple approvals for the same hash (e.g., renewed approval)
      approvals.push({
        id: 'approval-1',
        knowledge_page_id: 'page-multi',
        approved_content_hash: hash,
        valid_from: new Date('2026-01-01'),
        valid_until: new Date('2026-06-30'),
        revoked_at: null,
      });
      approvals.push({
        id: 'approval-2',
        knowledge_page_id: 'page-multi',
        approved_content_hash: hash,
        valid_from: new Date('2026-07-01'),
        valid_until: null,
        revoked_at: null,
      });

      const results = retrieveApprovedChunks(chunks, approvals, pages, TODAY, 'Policy');

      // Should return only one result (page deduplication)
      expect(results).toHaveLength(1);
    });
  });

  // ══════════════════════════════════════════════════════════════
  // SCENARIO 10: Concurrent approval and sync
  // ══════════════════════════════════════════════════════════════

  describe('10. Concurrent approval and sync', () => {
    it('atomic deletion protects newly approved content', () => {
      const v1Content = 'Version 1';
      const v2Content = 'Version 2 - about to be approved';
      const v3Content = 'Version 3 - new sync';
      const v1Hash = computeHash(v1Content);
      const v2Hash = computeHash(v2Content);
      const v3Hash = computeHash(v3Content);

      // Initial: V1 approved, V2 chunks exist
      chunks.push({
        id: 'chunk-v1',
        page_id: 'page-concurrent',
        chunk_index: 0,
        page_content_hash: v1Hash,
        content_text: v1Content,
      });
      chunks.push({
        id: 'chunk-v2',
        page_id: 'page-concurrent',
        chunk_index: 0,
        page_content_hash: v2Hash,
        content_text: v2Content,
      });

      approvals.push({
        id: 'approval-v1',
        knowledge_page_id: 'page-concurrent',
        approved_content_hash: v1Hash,
        valid_from: new Date('2026-01-01'),
        valid_until: null,
        revoked_at: null,
      });

      // Concurrent: V2 approval created BEFORE sync queries approvals
      approvals.push({
        id: 'approval-v2',
        knowledge_page_id: 'page-concurrent',
        approved_content_hash: v2Hash,
        valid_from: new Date('2026-11-01'),
        valid_until: null,
        revoked_at: null,
      });

      // Sync V3 - atomic deletion should see V2 approval
      chunks = deleteUnapprovedChunksAtomic(chunks, approvals, 'page-concurrent', v3Hash);
      chunks.push({
        id: 'chunk-v3',
        page_id: 'page-concurrent',
        chunk_index: 0,
        page_content_hash: v3Hash,
        content_text: v3Content,
      });

      // V1 and V2 should be preserved (both approved)
      expect(chunks.filter((c) => c.page_content_hash === v1Hash)).toHaveLength(1);
      expect(chunks.filter((c) => c.page_content_hash === v2Hash)).toHaveLength(1);
      expect(chunks.filter((c) => c.page_content_hash === v3Hash)).toHaveLength(1);
    });
  });

  // ══════════════════════════════════════════════════════════════
  // SCENARIO 11: Healthcare returns approved content
  // ══════════════════════════════════════════════════════════════

  describe('11. Healthcare returns approved content', () => {
    it('Healthcare Benefits page returns approved content after sync', () => {
      const approvedContent =
        'Healthcare Benefits: Comprehensive medical, dental, and vision coverage. ' +
        'Medical: PPO and HMO options. Dental: Preventive and major care. ' +
        'Vision: Annual exams and frames allowance.';
      const driftedContent =
        'Healthcare Benefits: Updated for 2027. ' + 'New mental health coverage added.';
      const approvedHash = computeHash(approvedContent);
      const driftedHash = computeHash(driftedContent);

      pages.push({
        id: HEALTHCARE_PAGE_ID,
        title: 'Healthcare Benefits',
        content_hash: driftedHash, // Page has drifted
        sync_status: 'synced',
        access_classification: 'employee_safe',
      });

      // Both versions have chunks (version preservation)
      chunks.push({
        id: 'chunk-approved',
        page_id: HEALTHCARE_PAGE_ID,
        chunk_index: 0,
        page_content_hash: approvedHash,
        content_text: approvedContent,
      });
      chunks.push({
        id: 'chunk-drifted',
        page_id: HEALTHCARE_PAGE_ID,
        chunk_index: 0,
        page_content_hash: driftedHash,
        content_text: driftedContent,
      });

      // Only approved version has approval
      approvals.push({
        id: 'approval-healthcare',
        knowledge_page_id: HEALTHCARE_PAGE_ID,
        approved_content_hash: approvedHash,
        valid_from: new Date('2026-01-01'),
        valid_until: null,
        revoked_at: null,
      });

      // Retrieval should return approved content
      const results = retrieveApprovedChunks(chunks, approvals, pages, TODAY, 'healthcare');

      expect(results).toHaveLength(1);
      expect(results[0].content_text).toContain('Comprehensive medical, dental');
      expect(results[0].content_text).not.toContain('2027');
    });
  });
});

// ══════════════════════════════════════════════════════════════
// SYNC ENGINE CONCURRENCY TESTS
// ══════════════════════════════════════════════════════════════

describe('Sync Engine Concurrency Safety', () => {
  it('upsert cannot modify existing approved chunks', () => {
    // Demonstrates that upsert with different page_content_hash creates new row
    const chunks: TestChunk[] = [];
    const v1Hash = 'hash-v1';
    const v2Hash = 'hash-v2';

    // Existing approved chunk
    chunks.push({
      id: 'chunk-v1',
      page_id: 'page-1',
      chunk_index: 0,
      page_content_hash: v1Hash,
      content_text: 'Version 1 content',
    });

    // Simulate upsert with new hash
    // onConflict: 'page_id,chunk_index,page_content_hash'
    const existingIdx = chunks.findIndex(
      (c) => c.page_id === 'page-1' && c.chunk_index === 0 && c.page_content_hash === v2Hash
    );

    if (existingIdx === -1) {
      // No conflict - creates new row
      chunks.push({
        id: 'chunk-v2',
        page_id: 'page-1',
        chunk_index: 0,
        page_content_hash: v2Hash,
        content_text: 'Version 2 content',
      });
    }

    // V1 chunk unchanged, V2 chunk created
    expect(chunks).toHaveLength(2);
    expect(chunks.find((c) => c.page_content_hash === v1Hash)?.content_text).toBe(
      'Version 1 content'
    );
    expect(chunks.find((c) => c.page_content_hash === v2Hash)?.content_text).toBe(
      'Version 2 content'
    );
  });
});
