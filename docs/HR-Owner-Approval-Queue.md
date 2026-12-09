# HR MVP — Owner Approval Queue (C8X-107BK)

**Updated:** 2026-12-09 (owner source review of the 12 individual pages recorded; extraction completeness fail-closed)
**Status:** PREPARED. No extraction, synchronization, or approval has been executed. Employee access is unchanged.
**Classification of record:** `src/hr/knowledge/coverage-manifest.ts` (commit `b479829`). It is asserted by `coverage-acceptance.test.ts`, which checks 26 batch / 12 individual, and mirrored in [`HR-MVP-Coverage-Manifest.md`](HR-MVP-Coverage-Manifest.md) § 3.

---

## 0. Classification (FIND-05 resolved)

Owner decision, 2026-12-09: **26 batch-review pages and 12 individual-review pages.** Military Duty and Unpaid Leave (BATCH_C) move from batch to individual review. Their groups, processing order and totals are unchanged. This decision authorizes no content approval.

| Group | Batch | Individual |
|-------|-------|------------|
| BATCH_A | 15 | 2 (Company Policy Template, Sick Leave Abuse) |
| BATCH_B | 11 | 0 |
| BATCH_C | 0 | 2 (Military Duty, Unpaid Leave) |
| INDIVIDUAL | 0 | 5 |
| SENSITIVE_REVIEW | 0 | 3 |
| **Total** | **26** | **12** |

The result is **14 approval decisions**: 2 batch units and 12 individual pages.

## 1. Gates before any approval (all required)

| # | Gate | Status (2026-12-09) |
|---|------|---------------------|
| G1 | Migration 021 `APPLIED` (`scripts/021-migration-state.sql`) | PRE_021 |
| G2 | Migration 022 applied, **or** each approval goes through the RISK-01 preflight and tripwire | 022 CI-verified, not applied |
| G3 | `HR_NOTION_SYNC_ENABLED=false` and `HR_APPROVAL_ACTIONS_ENABLED=false` during extraction | ✓ both `false` |
| G4 | SEC-001 rotated (the pipeline uses `HR_SUPABASE_SERVICE_KEY`) | ✗ Verification failed 2026-12-09; completion pending |
| G5 | Per-group extraction authorization `HR_COVERAGE_EXTRACT_AUTHORIZED=C8X-107BK:<G>` | Pending |
| G5a | Extraction completeness: the extract report shows no `INCOMPLETE_EXTRACTION` for any page in the group (enforced in code, `0a622ea`) | Enforced at extraction |
| G6 | Per-group approval authorization `HR_COVERAGE_APPROVAL_AUTHORIZED=C8X-107BK:<G>`, with the review packet's manifest digest | Pending |

## 2. Owner source review in Notion

**Status: COMPLETE for all 12 individual pages (owner, 2026-12-09).**

**Source review is not approval.** It records that the owner read the Notion source. Formal approval happens only in step 5 of § 4. It applies to the extracted packet (content hash plus chunk text), is authorized per group, and is recorded immutably in `hr_page_approvals`. Before approving an individual page, the owner confirms two things: the packet matches the source as reviewed, and nothing changed in Notion since then. If the content changed, re-read the changed sections.

The 12 individual pages hold **64,588 of the 98,325** missing characters. Read them in Notion now. Once extraction runs, approval only needs a check that the review packet matches what you read.

| # | Page | Chars | What to check |
|---|------|-------|---------------|
| 1 | Hiring at Friends | 26,243 | Open every nested toggle. Interview and evaluation content must be suitable for all employees. |
| 2 | Parental Leave | 11,447 | Eligibility, state-specific rules and benefit calculations are current. |
| 3 | Healthcare Benefits | 8,774 | Plan year, carriers and contribution figures are current. See `docs/C8X-107BM-Publication-Readiness.md`. |
| 4 | Travel Policy | 7,189 | Expense limits and approval workflow. Differs from Travel Emergencies Guidelines (GAP-01). |
| 5 | Sexual Harassment Prevention Policy | 3,974 | Legal language. The packet text must match the source verbatim. |
| 6 | Compensation Bands & Step Increases | 2,140 | Most sensitive page. Confirm employee-wide exposure of the bands is intended. |
| 7 | Military Duty | 1,400 | Eligibility and pay rules (reclassified FIND-05). |
| 8 | Unpaid Leave | 1,215 | Eligibility and approval rules (reclassified FIND-05). |
| 9 | Performance Tracking | 1,131 | Review process details. |
| 10 | Company Policy Template | 749 | Placeholder content. **Decide whether to approve it or exclude it from employee retrieval.** |
| 11 | Sick Leave Abuse | 165 | Disciplinary procedure, including nested content. |
| 12 | Termination of Employment Policy | 161 | Legal implications. |

**Extraction completeness (`0a622ea`, enforced in code):**
- Coverage extraction follows nesting to depth 100, far beyond the 6-level routine-sync limit.
- A page **fails closed** (`INCOMPLETE_EXTRACTION`, never staged) if any of these occur:
  - a subtree is truncated;
  - a table's rows cannot be read;
  - a child database or unsupported block is present;
  - Notion returns a non-200 response;
  - the fetcher cannot report completeness.
- Images, files and embeds have no text. They are listed in the extract report as `NON-TEXT(check in Notion)` so the reviewer can confirm nothing material is lost.
- Each row of the extract report also shows the deepest level visited (`depth=`).

## 3. Queue (execution order)

| Unit | Group | Mode | Pages | Chars | Pages in unit |
|------|-------|------|-------|-------|---------------|
| U01 | BATCH_A | batch | 15 | 6,704 | Time & Attendance Policy; Federal Holidays; Getting Paid; Timekeeping in Unanet; Bereavement Leave; Voting Leave; Jury Duty; Sick Leave; General HR Requests; Social Media Policy; Device Password Policy; Cybersecurity Policy; Travel Emergencies Guidelines; Equal Opportunity Statement; Emergency Communication Plan |
| U02 | BATCH_A | individual | 1 | 749 | Company Policy Template |
| U03 | BATCH_A | individual | 1 | 165 | Sick Leave Abuse |
| U04 | BATCH_B | batch (section sampling) | 11 | 27,033 | Career Tracks & Levels; Temporary Furlough Guidelines; Offboarding; Additional Insurances; Friends Code Of Conduct; Mandatory Training; Onboarding Buddy Hub; Remote Work Policy; Expense Policy; Incident and Response Policy; Rippling HR |
| U05 | BATCH_C | individual | 1 | 1,400 | Military Duty |
| U06 | BATCH_C | individual | 1 | 1,215 | Unpaid Leave |
| U07 | INDIVIDUAL | individual | 1 | 26,243 | Hiring at Friends (sensitive) |
| U08 | INDIVIDUAL | individual | 1 | 11,447 | Parental Leave (high-impact) |
| U09 | INDIVIDUAL | individual | 1 | 8,774 | Healthcare Benefits (high-impact; C8X-107BM) |
| U10 | INDIVIDUAL | individual | 1 | 7,189 | Travel Policy (high-impact) |
| U11 | INDIVIDUAL | individual | 1 | 2,140 | Compensation Bands & Step Increases (sensitive) |
| U12 | SENSITIVE_REVIEW | individual | 1 | 3,974 | Sexual Harassment Prevention Policy (sensitive) |
| U13 | SENSITIVE_REVIEW | individual | 1 | 1,131 | Performance Tracking (sensitive) |
| U14 | SENSITIVE_REVIEW | individual | 1 | 161 | Termination of Employment Policy (sensitive) |

Extraction runs **per group** (5 runs, one per row of § 0). Approval runs **per unit** (14 decisions).

## 4. Per-unit procedure

The pipeline enforces every step in code (`scripts/coverage-pipeline.ts`).

1. Run `resolve --group G` (read-only). Every page must resolve to exactly one knowledge page.
2. Run `extract --group G` as a dry run, then `extract --group G --execute`, under gates G1, G3, G4 and G5.
   - The dry run must show no `FAIL`/`INCOMPLETE_EXTRACTION` row (G5a).
   - Review any `NON-TEXT` entries.
   - Extraction takes the sync lease. The page hash advances only after the chunk count is verified (RISK-02).
3. Run `review --group G --out packet.json` (read-only). The packet holds chunk text, the content hash per page, the sensitive-term scan and the manifest digest.
4. Owner review:
   - Batch units: read every page title, sample sections (BATCH_B: at least one section per page), and confirm the sensitive-term scan is empty.
   - Individual pages: read the full text against § 2.
5. Approve under gate G6:
   ```
   approve --packet packet.json --reviewer <admin> --digest <sha> --mode batch|individual [--page "<title>"] --execute
   ```
   The preflight blocks a stale hash, a future approval, a partial version, a manifest mismatch, and batch mode on any individual page.
6. Acceptance:
   - `scripts/coverage-publication-status.sql` shows `APPROVED_EFFECTIVE`.
   - `coverage-acceptance-live.ts` (owner-authorized) shows the expected top citation.

## 5. Status tracker

"Source read" means the owner read the page in Notion. It is not approval.

| Unit | Page(s) | Source read | Extracted | Packet | Reviewed | Approved | Accepted |
|------|---------|-------------|-----------|--------|----------|----------|----------|
| U01 | BATCH_A batch (15) | — | — | — | — | — | — |
| U02 | Company Policy Template | ✓ 2026-12-09 | — | — | — | — | — |
| U03 | Sick Leave Abuse | ✓ 2026-12-09 | — | — | — | — | — |
| U04 | BATCH_B batch (11) | — | — | — | — | — | — |
| U05 | Military Duty | ✓ 2026-12-09 | — | — | — | — | — |
| U06 | Unpaid Leave | ✓ 2026-12-09 | — | — | — | — | — |
| U07 | Hiring at Friends | ✓ 2026-12-09 | — | — | — | — | — |
| U08 | Parental Leave | ✓ 2026-12-09 | — | — | — | — | — |
| U09 | Healthcare Benefits | ✓ 2026-12-09 | — | — | — | — | — |
| U10 | Travel Policy | ✓ 2026-12-09 | — | — | — | — | — |
| U11 | Compensation Bands & Step Increases | ✓ 2026-12-09 | — | — | — | — | — |
| U12 | Sexual Harassment Prevention Policy | ✓ 2026-12-09 | — | — | — | — | — |
| U13 | Performance Tracking | ✓ 2026-12-09 | — | — | — | — | — |
| U14 | Termination of Employment Policy | ✓ 2026-12-09 | — | — | — | — | — |

**Outstanding owner decision:** Company Policy Template (U02). Approve it, or exclude it from employee retrieval. It is a placeholder template page.
