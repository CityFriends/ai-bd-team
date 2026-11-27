# HR Approved Version Preservation Architecture

**Milestone:** C8X-107BT-A-QA3
**Date:** 2026-11-27
**Status:** Implementation Complete (pending merge authorization)

## Executive Summary

This document describes the architectural changes to preserve approved knowledge versions when new Notion content is synchronized. The sync engine now preserves chunks for content hashes that have active approvals, allowing multiple versions to coexist.

## Root Cause

The original `syncPageContent()` function in `src/hr/notion/sync-engine.ts` deleted ALL chunks for a page before inserting new ones:

```typescript
// BEFORE (problematic)
await db.from('hr_knowledge_chunks').delete().eq('page_id', pageId);
```

This broke retrieval for approved content when new content was synced, because:
1. The retrieval RPC joins chunks on `c.page_content_hash = a.approved_content_hash`
2. If chunks for the approved hash are deleted, retrieval returns no results
3. The page appears "blocked" even though an active approval exists

## Architecture Changes

### 1. Version-Preserving Sync (`sync-engine.ts`)

The sync engine now:

1. **Preserves approved chunks** — Only deletes chunks for content hashes that have NO active approvals
2. **Stages new revisions** — Creates chunks for new content without destroying approved versions
3. **Handles re-sync idempotently** — Uses upsert with conflict resolution
4. **Protects future-dated approvals** — PTO 2027 chunks survive when PTO 2028 is synced

```typescript
// AFTER (version-preserving)
async function deleteUnapprovedChunks(db, pageId, newHash) {
  // Get all hashes with active approvals
  const approvedHashes = new Set([newHash]);
  for (const approval of activeApprovals) {
    approvedHashes.add(approval.approved_content_hash);
  }

  // Only delete unprotected chunks
  for (const chunk of allChunks) {
    if (!approvedHashes.has(chunk.page_content_hash)) {
      delete(chunk);
    }
  }
}
```

### 2. Database Constraints (Already Exist)

Migration 016 already established the correct unique constraint:

```sql
UNIQUE (page_id, chunk_index, page_content_hash)
```

This allows multiple versions of chunks to coexist for the same page.

### 3. Retrieval Functions (Unchanged)

The retrieval RPC already implements version-aware retrieval:

```sql
JOIN public.hr_knowledge_chunks c ON c.page_id = p.id
  AND c.page_content_hash = a.approved_content_hash
```

This ensures only approved content is returned, regardless of what other versions exist.

## Version Lifecycle

### Normal Flow

1. **V1 Synced** — Chunks created with hash A
2. **V1 Approved** — Approval created for hash A
3. **V2 Synced** — Chunks created for hash B, hash A chunks preserved
4. **Employee queries** — Retrieval returns V1 (approved) content
5. **V2 Approved** — Approval created for hash B (may supersede V1)
6. **Employee queries** — Retrieval returns V2 content
7. **V3 Synced** — Hash A chunks deleted (old approval), hash B preserved

### Date-Aware Versioning (PTO)

```
Page: "Paid Time Off (PTO)"
├── Approval 2026 (hash: 95134666fecf, valid: 2026-11-05 to 2026-12-31)
│   └── Chunks: 1 chunk for hash 95134666fecf ✓ PRESERVED
├── Approval 2027 (hash: bb1897b43e9f, valid: 2027-01-01 to null)
│   └── Chunks: 2 chunks for hash bb1897b43e9f ✓ PRESERVED
└── Current sync: Whatever Notion currently shows (may differ)
    └── Chunks: Created with new hash ✓ STAGED
```

### Explicit Revocation

When an approval is revoked (`revoked_at` is set):
- Chunks remain in database (for audit trail)
- Retrieval excludes them (`a.revoked_at IS NULL`)
- Next sync cleans them up (since no active approval protects them)

### Page Revocation

When a PAGE is revoked (removed from Notion, moved outside approved root):
- All chunks deleted (page no longer valid)
- `sync_status` set to 'revoked'
- Retrieval blocked by `p.sync_status = 'synced'` check

## Test Coverage

New tests in `src/hr/__tests__/version-preservation.test.ts`:

| Test | Description |
|------|-------------|
| preserves approved V1 chunks when syncing V2 | Core invariant |
| deletes orphaned chunks without approvals | Cleanup behavior |
| handles duplicate sync events idempotently | Re-sync safety |
| preserves both 2026 and 2027 PTO versions | Date-aware versioning |
| allows cleanup of revoked approval chunks | Revocation handling |
| handles V1 -> V2 -> V3 without data loss | Multiple edits |
| unapproved V2 cannot be retrieved | Security invariant |
| handles empty page | Edge case |
| preserves chunks when approval expired | Audit trail |

## Migration Requirements

**No database migration required.** The changes are application-level only:
- `sync-engine.ts` modified to preserve approved chunks
- Existing constraint (migration 016) already supports version coexistence

## Deployment Plan

1. **Merge to main** (requires authorization)
2. **Railway deploys automatically** via GitHub integration
3. **Verify** existing approved content still retrievable
4. **Enable sync** (`HR_NOTION_SYNC_ENABLED=true`) when ready

## Rollback Plan

If issues occur after deployment:

1. **Immediate:** Set `HR_NOTION_SYNC_ENABLED=false` (blocks all sync)
2. **Git:** Revert to commit `f0818c4` (QA2 release)
3. **Verify:** Run healthcare/PTO retrieval verification SQL
4. **Assess:** Determine if chunk data needs restoration

## Healthcare Retrieval Reconciliation

The earlier contradiction (hash mismatch but retrievable) is explained by:

1. The **audit query** showed `hash_matches=false` because `page.content_hash ≠ approval.approved_content_hash`
2. But `chunks_for_approval=9` because chunks EXIST for the approved hash
3. Retrieval uses `c.page_content_hash = a.approved_content_hash`, not `p.content_hash`

**Conclusion:** Healthcare is retrievable. The page content drifted in Notion, but the approved chunks are intact.

## Files Changed

| File | Change |
|------|--------|
| `src/hr/notion/sync-engine.ts` | Version-preserving sync logic |
| `src/hr/__tests__/version-preservation.test.ts` | 9 new tests |
| `docs/HR-Version-Preservation-Architecture.md` | This document |
