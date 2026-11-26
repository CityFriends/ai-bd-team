# C8X-107BM Publication Readiness Report

**Generated:** 2026-11-17
**Status:** READY FOR AUTHORIZATION

---

## Executive Summary

All preconditions verified. Healthcare Benefits and Batch A (14 routine policy pages) are ready for controlled publication with exact-hash verification and rollback capability.

| Scope | Pages | Status |
|-------|-------|--------|
| Healthcare Benefits | 1 | ✓ Ready |
| Batch A (Routine) | 14 | ✓ Ready |
| **Total** | **15** | **Ready** |

---

## Healthcare Benefits Publication

### Verification Status

| Check | Result |
|-------|--------|
| Live Notion hash matches authorized | ✓ PASS |
| Content requirements validated | ✓ PASS |
| Current approval exists | ✓ PASS |
| No duplicate approval with new hash | ✓ PASS |
| No sensitive personal data detected | ✓ PASS |
| Plan year dates current (2026-2027) | ✓ PASS |

### Key Details

| Field | Value |
|-------|-------|
| Page ID | `1afe2fa6-7b34-4bed-b0ef-e2bb2c9fdf2d` |
| Notion ID | `2cb07a79-51ff-808f-bfdb-cf28302e447d` |
| **Authorized New Hash** | `cc1205b2b3aebc62371afbdacca1370de3d80919b041f8a80d4d3fae8a10d10b` |
| Current Approval ID | `3908d12d-70bb-47cb-88dd-50ff05e6d162` |
| Current Hash | `cbf62e3022ada3c52879f5b755cc90e071559636bce82e813cf762025ae879e9` |
| Content Change | +8,574 chars (+372%) |
| Estimated Chunks | ~8 (from 2) |

### Publication Command

```bash
# Dry-run (verify preconditions):
railway run -s fftc-hr -- npx tsx scripts/publish-healthcare-benefits.ts

# Execute publication:
railway run -s fftc-hr -- npx tsx scripts/publish-healthcare-benefits.ts --execute
```

### Rollback SQL

```sql
-- Step 1: Revoke new approval
UPDATE hr_page_approvals SET revoked_at = NOW()
WHERE id = '<NEW_APPROVAL_ID>';

-- Step 2: Restore current approval (remove valid_until)
UPDATE hr_page_approvals SET valid_until = NULL
WHERE id = '3908d12d-70bb-47cb-88dd-50ff05e6d162';

-- Step 3: Delete new chunks
DELETE FROM hr_knowledge_chunks
WHERE page_id = '1afe2fa6-7b34-4bed-b0ef-e2bb2c9fdf2d'
  AND page_content_hash = 'cc1205b2b3aebc62371afbdacca1370de3d80919b041f8a80d4d3fae8a10d10b';
```

---

## Batch A Publication (14 Routine Policy Pages)

### Pages Included

| # | Title | Page ID | Char Diff |
|---|-------|---------|-----------|
| 1 | General HR Requests | `8ece09cd-c332-4441-9dae-f1dd7bc3f21f` | +404 |
| 2 | Federal Holidays | `4663ba64-a887-43d0-b610-132141db243a` | +736 |
| 3 | Getting Paid | `a54d8dc5-7db0-4bf5-bd04-e1a81590bde8` | +735 |
| 4 | Sick Leave | `43f62913-6883-4420-a934-5e1d3cdca457` | +221 |
| 5 | Timekeeping in Unanet | `68d55713-0e60-4dc3-a7c0-1f92c352fdbb` | +655 |
| 6 | Voting Leave | `54ed8b7d-91a1-453f-9256-8345a004d2f6` | +539 |
| 7 | Bereavement Leave | `5a406d06-b76c-49c7-a723-bb20333e4235` | +385 |
| 8 | Cybersecurity Policy | `b23510f3-15bf-47d7-b9d6-027cb65d0abd` | -29 |
| 9 | Device Password Policy | `c3b18d71-de28-48e3-b2cd-7743eab549e3` | -189 |
| 10 | Emergency Communication Plan | `d6414766-603e-4d3a-b0aa-d4fe80da6bcf` | -251 |
| 11 | Equal Opportunity Statement | `ff90da06-1014-4b1c-9a34-f5d65207edf0` | +155 |
| 12 | Social Media Policy | `49633ae7-f65a-479f-8e1d-ed988faeed34` | -3 |
| 13 | Time & Attendance Policy | `793f3092-8f3c-437c-8764-8c9fb113f403` | +859 |
| 14 | Travel Emergencies Guidelines | `aa50616f-00ca-475f-bd92-5f321630b7f3` | -43 |

### Pages Excluded (Require Individual Review)

| Title | Reason |
|-------|--------|
| Sick Leave Abuse | Contains disciplinary procedures and consequences |
| Company Policy Template | Template page with placeholder content |

### Full Hash Manifest

```json
[
  {"pageId": "8ece09cd-c332-4441-9dae-f1dd7bc3f21f", "title": "General HR Requests", "oldHash": "b0b9aefeb18d3f0f3cac59677a4ce25a88fdd431b2e042e963556278f784b673", "newHash": "fdddfce896d15130ab404231e174ab69eeee505b828a1bb14b512f1019eadf87"},
  {"pageId": "4663ba64-a887-43d0-b610-132141db243a", "title": "Federal Holidays", "oldHash": "074b2119422a39250bcff45db385b57595edfb62b822871c188ecafc7690bea2", "newHash": "44afb76f1f3a0c8beaa15c3a48fe66d957306b149f6b7423f3c37bff1d15efa4"},
  {"pageId": "a54d8dc5-7db0-4bf5-bd04-e1a81590bde8", "title": "Getting Paid", "oldHash": "51aa46ec5f8636b0587ba075a9a549cd82f8426e8d3b7c3df262951b0a58f935", "newHash": "8180f74b06ff313f111a7dda319fcf9120f0b066cd3bde595afaa5b737a1ba07"},
  {"pageId": "43f62913-6883-4420-a934-5e1d3cdca457", "title": "Sick Leave", "oldHash": "4af5ff123e60efff7228ba21a0b20ae995125aa8150d982b3035c925d5614e8a", "newHash": "b79104eda0f348ab001c5f3a688618807eef51ff2003eace9922dc4e85d86d43"},
  {"pageId": "68d55713-0e60-4dc3-a7c0-1f92c352fdbb", "title": "Timekeeping in Unanet", "oldHash": "38ff247def43c59fa81d391e19f1ce5fa35d3a74e056c6836b31fb9dc9a93ae9", "newHash": "66b815e65a96366730e0e4363e80d496b712c1308bbc20c9901650a6f6ead162"},
  {"pageId": "54ed8b7d-91a1-453f-9256-8345a004d2f6", "title": "Voting Leave", "oldHash": "4326d5f7c0592256889f68a522981455d764208ff4e33fbc81b098293129de9d", "newHash": "460edebd6f2296927fc20d5b6362bbab337c5872df61b4bb948b84ad65d4dcbc"},
  {"pageId": "5a406d06-b76c-49c7-a723-bb20333e4235", "title": "Bereavement Leave", "oldHash": "0bfbf43ff3c7c0bf4853a8f589914d8a99e8d378f796b40ed2c9f79d4dfe6364", "newHash": "ab3c83d2fca5d927dd3af6281376b8157c83906749c71df4b54316d7830dcab2"},
  {"pageId": "b23510f3-15bf-47d7-b9d6-027cb65d0abd", "title": "Cybersecurity Policy", "oldHash": "3f2009931ae067488fe47c4569a3b4051a85bf7da9a4de86a9c41718d43ca7bd", "newHash": "aabbc9f6fdfb8f969e7aaaebae629b0f90ac28bc2e51c858c6d6215d076a5a2d"},
  {"pageId": "c3b18d71-de28-48e3-b2cd-7743eab549e3", "title": "Device Password Policy", "oldHash": "917d8d07cd06bfe7d369f3f46b700e29b1bca0f7a33e444da1a35c81ffe76d62", "newHash": "575a936840c393b331f366984b2413cff70dff6945c134582e4a61952f3596d1"},
  {"pageId": "d6414766-603e-4d3a-b0aa-d4fe80da6bcf", "title": "Emergency Communication Plan", "oldHash": "3da20b3c3ff4e06d4ed6151db405a98e6fd343fccadbf2d04848de275d9af44c", "newHash": "732f444a47d5dc44f39fc5c69abf969b01007d7b63f6cc5cd82bb653dce585a8"},
  {"pageId": "ff90da06-1014-4b1c-9a34-f5d65207edf0", "title": "Equal Opportunity Statement", "oldHash": "e423b3071ff1855e8ac7eaafbe13af3657469f7f39ed2ed942b286315732d1de", "newHash": "9bdb78abc0770c2ebbae70e01a1146f17e3cb810c615805ec8d48b960ccce565"},
  {"pageId": "49633ae7-f65a-479f-8e1d-ed988faeed34", "title": "Social Media Policy", "oldHash": "3e035ae905343584e86388db56d1ec7f1863be394c01f4fe2ad08f2bcea0b1ef", "newHash": "4997cd29d8e43700d156892df933cb8938c74c2725bcc2f589aaa0329d1ad86d"},
  {"pageId": "793f3092-8f3c-437c-8764-8c9fb113f403", "title": "Time & Attendance Policy", "oldHash": "49869b075ea7697307158f97bb5bb8172de2ddd6ec6830b18bf43c9a23adf12e", "newHash": "b30871d0b96d7a83ff0df1c3712a9387a5e492a4a88604ef86692d249b4e8e38"},
  {"pageId": "aa50616f-00ca-475f-bd92-5f321630b7f3", "title": "Travel Emergencies Guidelines", "oldHash": "a46011fd1475be28ed4318ff50e72b947df2408307d04e2438e40028da5de7e6", "newHash": "73ba24fb1769de2598c78d81d22835c2ebcbb1df6694276e65c6638746a068ff"}
]
```

### Publication Commands

```bash
# Dry-run all pages:
railway run -s fftc-hr -- npx tsx scripts/publish-batch-a.ts --all

# Execute single page (for testing):
railway run -s fftc-hr -- npx tsx scripts/publish-batch-a.ts --execute --page "Federal Holidays"

# Execute all pages:
railway run -s fftc-hr -- npx tsx scripts/publish-batch-a.ts --execute --all
```

---

## Recommended Execution Order

1. **Healthcare Benefits** (individual, highest impact)
   - Run dry-run first
   - Execute with `--execute`
   - Verify retrieval works

2. **Batch A single page test** (validate batch script)
   - Pick one page (e.g., "Federal Holidays")
   - Run with `--execute --page "Federal Holidays"`
   - Verify before proceeding

3. **Batch A remaining pages**
   - Run with `--execute --all`
   - Script will skip already-published pages

---

## Safety Guarantees

1. **Hash verification**: Each page verified against exact authorized hash before any write
2. **Content drift rejection**: If Notion content changed since manifest generation, publication blocked
3. **Retry safety**: Partial state detected and cleaned up automatically
4. **Atomic transitions**: Current approval preserved until new approval created
5. **Full rollback**: SQL provided to restore previous state if needed
6. **No destructive operations**: Old chunks and approvals preserved (not deleted)

---

## Authorization Request

**To authorize Healthcare Benefits publication:**
```bash
railway run -s fftc-hr -- npx tsx scripts/publish-healthcare-benefits.ts --execute
```

**To authorize Batch A publication (after Healthcare verified):**
```bash
railway run -s fftc-hr -- npx tsx scripts/publish-batch-a.ts --execute --all
```

---

## Files Created

| File | Purpose |
|------|---------|
| `scripts/publish-healthcare-benefits.ts` | Healthcare Benefits publication script |
| `scripts/publish-batch-a.ts` | Batch A (14 pages) publication script |
| `docs/C8X-107BM-Publication-Readiness.md` | This readiness report |

---

## Post-Publication Verification

After execution, verify with:

```sql
-- Check Healthcare chunks retrievable
SELECT COUNT(*) FROM hr_knowledge_chunks c
JOIN hr_page_approvals a ON a.knowledge_page_id = c.page_id
  AND a.approved_content_hash = c.page_content_hash
WHERE c.page_id = '1afe2fa6-7b34-4bed-b0ef-e2bb2c9fdf2d'
  AND a.revoked_at IS NULL
  AND a.valid_from <= CURRENT_DATE
  AND (a.valid_until IS NULL OR a.valid_until >= CURRENT_DATE);

-- Check all Batch A pages retrievable
SELECT p.title, COUNT(c.id) as chunks
FROM hr_knowledge_pages p
JOIN hr_page_approvals a ON a.knowledge_page_id = p.id
JOIN hr_knowledge_chunks c ON c.page_id = p.id
  AND c.page_content_hash = a.approved_content_hash
WHERE p.id IN (
  '8ece09cd-c332-4441-9dae-f1dd7bc3f21f',
  '4663ba64-a887-43d0-b610-132141db243a',
  'a54d8dc5-7db0-4bf5-bd04-e1a81590bde8',
  '43f62913-6883-4420-a934-5e1d3cdca457',
  '68d55713-0e60-4dc3-a7c0-1f92c352fdbb',
  '54ed8b7d-91a1-453f-9256-8345a004d2f6',
  '5a406d06-b76c-49c7-a723-bb20333e4235',
  'b23510f3-15bf-47d7-b9d6-027cb65d0abd',
  'c3b18d71-de28-48e3-b2cd-7743eab549e3',
  'd6414766-603e-4d3a-b0aa-d4fe80da6bcf',
  'ff90da06-1014-4b1c-9a34-f5d65207edf0',
  '49633ae7-f65a-479f-8e1d-ed988faeed34',
  '793f3092-8f3c-437c-8764-8c9fb113f403',
  'aa50616f-00ca-475f-bd92-5f321630b7f3'
)
  AND a.revoked_at IS NULL
  AND a.valid_from <= CURRENT_DATE
  AND (a.valid_until IS NULL OR a.valid_until >= CURRENT_DATE)
GROUP BY p.title
ORDER BY p.title;
```
