# HR MVP — Owner Approval Queue (C8X-107BK)

**Prepared:** 2026-12-09
**Status:** PREPARED. No extraction, synchronization, or approval has been executed. Employee access is unchanged.
**Source of truth for classifications:** `src/hr/knowledge/coverage-manifest.ts` (tested by `coverage-acceptance.test.ts`) and the per-page table in [`HR-MVP-Coverage-Manifest.md`](HR-MVP-Coverage-Manifest.md) § 3. This queue only orders them. It changes no classification.

---

## 0. Classification count: needs an owner decision

The manifest summary row says **26 batch / 12 individual**. The per-page records, in both the code and the doc's own page table, give **28 batch / 10 individual**:

| Group | Batch | Individual |
|-------|-------|------------|
| BATCH_A | 15 | 2 (Company Policy Template, Sick Leave Abuse) |
| BATCH_B | 11 | 0 |
| BATCH_C | 2 | 0 |
| INDIVIDUAL | 0 | 5 |
| SENSITIVE_REVIEW | 0 | 3 |
| **Total** | **28** | **10** |

The summary row looks like an arithmetic error. No page has been reclassified. The owner chooses one:

- **(a)** Confirm 28/10 as the per-page records state. The summary row is then corrected to match.
- **(b)** Name the 2 pages to move from batch to individual review, which gives 26/12. This is strictly safer. Candidates are BATCH_C's two leave pages (Military Duty, Unpaid Leave), which are eligibility-rule pages.

Until the owner decides, the queue below follows the per-page records.

## 1. Gates before any approval (all required)

| # | Gate | Evidence |
|---|------|----------|
| G1 | Migration 021 `APPLIED` (`scripts/021-migration-state.sql`) | Not yet: PRE_021 |
| G2 | Migration 022 applied, **or** each approval goes through the RISK-01 preflight and tripwire (`coverage-approval.ts`) | 022 CI-verified; not applied |
| G3 | `HR_NOTION_SYNC_ENABLED=false` and `HR_APPROVAL_ACTIONS_ENABLED=false` on `fftc-hr` during extraction | Both `false` (2026-12-09) |
| G4 | SEC-001 rotated (the pipeline uses `HR_SUPABASE_SERVICE_KEY`) | Pending |
| G5 | Per-group extraction authorization `HR_COVERAGE_EXTRACT_AUTHORIZED=C8X-107BK:<G>` | Pending |
| G6 | Per-group approval authorization `HR_COVERAGE_APPROVAL_AUTHORIZED=C8X-107BK:<G>`, with the review packet's manifest digest | Pending |

Employee access is not expanded by any approval. Rollout is a separate authorization.

## 2. Work the owner can start now (no gate)

Reading the source pages in Notion is read-only and needs no gate. The 10 individual pages hold **61,973 of the 98,325** missing characters, so they are the critical path to 2026-12-15. Reading them now, before extraction, moves most of the review time off the critical path. Extraction then only needs a check that the packet matches what was read (`content_hash` plus chunk text).

## 3. Queue (execution order)

| Unit | Group | Mode | Pages | Chars | Pages in unit |
|------|-------|------|-------|-------|---------------|
| U01 | BATCH_A | batch | 15 | 6,704 | Time & Attendance Policy; Federal Holidays; Getting Paid; Timekeeping in Unanet; Bereavement Leave; Voting Leave; Jury Duty; Sick Leave; General HR Requests; Social Media Policy; Device Password Policy; Cybersecurity Policy; Travel Emergencies Guidelines; Equal Opportunity Statement; Emergency Communication Plan |
| U02 | BATCH_A | individual | 1 | 749 | Company Policy Template (flagged: placeholder content; consider excluding) |
| U03 | BATCH_A | individual | 1 | 165 | Sick Leave Abuse (flagged: disciplinary procedures) |
| U04 | BATCH_B | batch (section sampling) | 11 | 27,033 | Career Tracks & Levels; Temporary Furlough Guidelines; Offboarding; Additional Insurances; Friends Code Of Conduct; Mandatory Training; Onboarding Buddy Hub; Remote Work Policy; Expense Policy; Incident and Response Policy; Rippling HR |
| U05 | BATCH_C | batch | 2 | 2,615 | Military Duty; Unpaid Leave |
| U06 | INDIVIDUAL | individual | 1 | 26,243 | Hiring at Friends (sensitive) |
| U07 | INDIVIDUAL | individual | 1 | 11,447 | Parental Leave (high-impact) |
| U08 | INDIVIDUAL | individual | 1 | 8,774 | Healthcare Benefits (high-impact; C8X-107BM) |
| U09 | INDIVIDUAL | individual | 1 | 7,189 | Travel Policy (high-impact) |
| U10 | INDIVIDUAL | individual | 1 | 2,140 | Compensation Bands & Step Increases (sensitive; most sensitive page) |
| U11 | SENSITIVE_REVIEW | individual | 1 | 3,974 | Sexual Harassment Prevention Policy (verify verbatim) |
| U12 | SENSITIVE_REVIEW | individual | 1 | 1,131 | Performance Tracking |
| U13 | SENSITIVE_REVIEW | individual | 1 | 161 | Termination of Employment Policy |

That is 13 approval decisions in total: 3 batch units and 10 individual pages.

## 4. Per-unit procedure

The pipeline enforces every step in code (`scripts/coverage-pipeline.ts`).

1. `resolve --group G` (read-only). Every page resolves to exactly one knowledge page.
2. `extract --group G` (dry run), then `extract --group G --execute`, under gates G1, G3, G4 and G5. Staging runs under the sync lease. The page hash advances only after the chunk count is verified (RISK-02).
3. `review --group G --out packet.json` (read-only). The packet holds the chunk text, the content hash per page, the sensitive-term scan and the manifest digest.
4. Owner review:
   - **Batch units:** read every page title, sample sections (BATCH_B: at least one section per page), and check the sensitive-term scan is empty.
   - **Individual pages:** read the full text, including nested toggles.
5. `approve --packet packet.json --reviewer <admin> --digest <sha> --mode batch|individual [--page "<title>"] --execute` under G6. The preflight blocks the approval when there is a stale hash, a future approval, a partial version or a manifest mismatch.
6. Acceptance: `scripts/coverage-publication-status.sql` shows `APPROVED_EFFECTIVE`. Then `coverage-acceptance-live.ts` (owner-authorized) checks that the expected page is the top citation.

## 5. Status tracker

| Unit | Extracted | Packet | Reviewed | Approved | Accepted |
|------|-----------|--------|----------|----------|----------|
| U01–U13 | — | — | — | — | — |
