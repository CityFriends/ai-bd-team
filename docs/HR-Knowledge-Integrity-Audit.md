# HR Knowledge Integrity Audit

**Date:** 2026-11-27
**Milestone:** C8X-107BT-A-QA2
**Author:** Claude (automated audit)

## Executive Summary

All 41 approved HR knowledge pages are currently retrievable. The sync engine is disabled (`HR_NOTION_SYNC_ENABLED=false`), which preserves chunks for all approved content versions.

**Critical finding:** Re-enabling sync will break retrieval by deleting chunks for approved content. Architectural remediation is required before sync activation.

## Audit Results

### Page Status Summary

| Status | Count | Description |
|--------|-------|-------------|
| RETRIEVABLE | 40 | Chunks exist for approved hash, approval is current |
| FUTURE_ONLY | 1 | PTO 2027 — approval effective 2027-01-01 |
| NO_CHUNKS | 0 | No pages blocked |

### Content Drift Analysis

15 pages show DRIFT (page content changed after approval):

| Page | Approved Hash | Page Hash | Chunks |
|------|---------------|-----------|--------|
| Bereavement Leave | ab3c83d2fca5 | 0bfbf43ff3c7 | 2 |
| Cybersecurity Policy | aabbc9f6fdfb | 3f2009931ae0 | 2 |
| Device Password Policy | 575a936840c3 | 917d8d07cd06 | 3 |
| Emergency Communication Plan | 732f444a47d5 | 3da20b3c3ff4 | 3 |
| Equal Opportunity Statement | 9bdb78abc077 | e423b3071ff1 | 2 |
| Federal Holidays | 44afb76f1f3a | 074b2119422a | 1 |
| General HR Requests | fdddfce896d1 | b0b9aefeb18d | 1 |
| Getting Paid | 8180f74b06ff | 51aa46ec5f86 | 2 |
| Healthcare Benefits | cc1205b2b3ae | cbf62e3022ad | 9 |
| Sick Leave | b79104eda0f3 | 4af5ff123e60 | 2 |
| Social Media Policy | 4997cd29d8e4 | 3e035ae90534 | 3 |
| Time & Attendance Policy | b30871d0b96d | 49869b075ea7 | 2 |
| Timekeeping in Unanet | 66b815e65a96 | 38ff247def43 | 2 |
| Travel Emergencies Guidelines | 73ba24fb1769 | a46011fd1475 | 2 |
| Voting Leave | 460edebd6f22 | 4326d5f7c059 | 2 |

**Note:** DRIFT does not block retrieval. The approved chunks are intact.

### PTO Date-Aware Versioning

| Version | Valid From | Valid Until | Hash | Chunks | Status |
|---------|------------|-------------|------|--------|--------|
| 2026 | 2026-11-05 | 2026-12-31 | 95134666fecf | 1 | CURRENT |
| 2027 | 2027-01-01 | — | bb1897b43e9f | 2 | FUTURE |

Both versions have chunks because sync is disabled.

## Architectural Risk

### Current Sync Behavior

From `src/hr/notion/sync-engine.ts:273-274`:

```typescript
// Atomic: delete old chunks + insert new
await db.from('hr_knowledge_chunks').delete().eq('page_id', pageId);
```

This deletes ALL chunks for a page before inserting new ones.

### Impact When Sync Re-enabled

1. Sync pulls latest Notion content
2. ALL existing chunks deleted (including approved versions)
3. New chunks created with new content hash
4. Retrieval breaks: `approved_content_hash` has no matching chunks

### Required Remediation

Modify sync to preserve chunks for active approvals:

```sql
-- Only delete chunks WITHOUT active approvals
DELETE FROM hr_knowledge_chunks c
WHERE c.page_id = $pageId
  AND NOT EXISTS (
    SELECT 1 FROM hr_page_approvals a
    WHERE a.knowledge_page_id = c.page_id
      AND a.approved_content_hash = c.page_content_hash
      AND a.revoked_at IS NULL
  );
```

Or implement copy-on-approve to immutable storage.

## Sync Activation Checklist

Before setting `HR_NOTION_SYNC_ENABLED=true`:

- [ ] Modify sync engine to preserve approved chunks
- [ ] Add integration tests for chunk preservation
- [ ] Verify PTO 2026/2027 chunks survive a sync cycle
- [ ] Enable `HR_APPROVAL_NOTIFICATIONS_ENABLED` first
- [ ] Test approval workflow end-to-end
- [ ] Document rollback procedure

## Verification SQL

```sql
-- Check all pages with their retrieval status
SELECT
  p.title,
  CASE WHEN p.content_hash = a.approved_content_hash THEN 'MATCH' ELSE 'DRIFT' END AS hash_status,
  (SELECT COUNT(*) FROM hr_knowledge_chunks c
   WHERE c.page_id = p.id AND c.page_content_hash = a.approved_content_hash) AS chunks,
  CASE
    WHEN NOT EXISTS (SELECT 1 FROM hr_knowledge_chunks c
         WHERE c.page_id = p.id AND c.page_content_hash = a.approved_content_hash)
    THEN 'NO_CHUNKS'
    WHEN a.valid_from > CURRENT_DATE THEN 'FUTURE_ONLY'
    ELSE 'RETRIEVABLE'
  END AS status
FROM hr_page_approvals a
JOIN hr_knowledge_pages p ON p.id = a.knowledge_page_id
WHERE a.revoked_at IS NULL
ORDER BY status, p.title;
```

## Recommendations

1. **Do not enable sync** until chunk preservation is implemented
2. **Healthcare is working** — no immediate remediation needed
3. **Monitor DRIFT pages** — content changed in Notion but not re-approved
4. **Consider notification workflow** — alert owner when content drifts
