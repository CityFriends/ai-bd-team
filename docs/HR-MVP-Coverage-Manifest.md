# HR MVP Full Knowledge Coverage — 38-Page Processing Manifest

**Workstream:** C8X-107BK (content remediation inventory); Batch A pages under C8X-107BL, Healthcare Benefits under C8X-107BM
**Generated:** 2026-12-07
**Status:** ACCEPTED FOR IMPLEMENTATION PLANNING (owner, 2026-12-07). Pipeline built and tested. **No extraction, synchronization, or approval executed.**
**Scope:** MANDATORY MVP SCOPE (project owner, 2026-12-07). All 38 pages must reach `ACCEPTED` before employee rollout on 2026-12-15.

Machine-readable source: [`src/hr/knowledge/coverage-manifest.ts`](../src/hr/knowledge/coverage-manifest.ts). The tables below are generated from it. If they disagree, the TypeScript file wins.

---

**Owner approval queue:** [`HR-Owner-Approval-Queue.md`](HR-Owner-Approval-Queue.md). **FIND-05 resolved (owner, 2026-12-09):** 26 batch / 12 individual. Military Duty and Unpaid Leave moved to individual review (commit `b479829`).

## 1. Summary

| Group | Pages | Missing chars | Approval mode | Order |
|-------|-------|---------------|---------------|-------|
| BATCH_A — routine Tier 3 (C8X-107BL) | 17 | 7,618 | 15 batch + 2 individual (flagged) | 1 |
| BATCH_B — routine operational Tier 2 | 11 | 27,033 | batch with section sampling | 2 |
| BATCH_C — leave policies not covered elsewhere | 2 | 2,615 | individual (FIND-05) | 3 |
| INDIVIDUAL — high-impact | 5 | 55,793 | individual | 4 |
| SENSITIVE_REVIEW — sensitive flag | 3 | 5,266 | individual | 5 |
| **Total** | **38** | **98,325** | 26 batch, 12 individual | — |

### Reconciliation with earlier documents

The inventory's batch lists overlap: Batch C repeats four Batch A pages, and Parental Leave appears in both Batch C and Individual. This manifest assigns each page to exactly one group. Corrections:

| Source | Stated | Corrected | Reason |
|--------|--------|-----------|--------|
| HR-Remediation-Inventory.md, Batch B | 29,033 chars | **27,033** | Arithmetic sum of the 11 listed pages. The 38-page total of 98,325 only reconciles with 27,033. |
| HR-ROADMAP.md Phase 7, Batch C | 4 pages, 14,062 | **2 pages, 2,615** | Parental Leave moved to INDIVIDUAL. Bereavement, Voting, Jury Duty, and Sick Leave stay in BATCH_A. |
| HR-ROADMAP.md Phase 7, Individual | 38,838 chars | **55,793** (5 pages) + 5,266 (3 sensitive-flagged) | Sum of the listed pages |
| HR-ROADMAP.md timeline, "Batch A approval (14 routine)" | 14 | **15 batch + 2 individual** | BatchA-Manifest status column shows 15 SAFE and 2 FLAG. Its "Safe for batch: 14" summary line counts a third flag that was later cleared. |

The automated tests check that every page is in exactly one group and that the totals match (`coverage-acceptance.test.ts`).

---

## 2. Processing rules (binding)

1. **Nothing in this manifest is authorized for execution yet.** Extraction, sync, staging, and approval against production each need explicit project owner authorization.
2. **No concurrent production synchronization** until RISK-01 and RISK-02 are resolved. Extract one page at a time, in group order. `HR_NOTION_SYNC_ENABLED` and `HR_APPROVAL_ACTIONS_ENABLED` stay off.
3. **Migration 021 comes first.** Chunk-level approval validation must be in production before any re-extraction. Otherwise re-synced pages lose their approved content (the C8X-107BT-A-QA3 defect).
4. **RISK-01 gate before every batch approval.** Run `scripts/coverage-publication-status.sql`. Any page with `future_approvals > 0` is removed from the batch and approved individually through the date-aware workflow (`hr_stage_future_policy`).
5. **Sensitive pages are always approved individually**, regardless of size. The test suite enforces this.
6. **Batch approval needs a manifest digest.** Use `createBatchManifest`/`validateBatchManifest` (`src/hr/notion/batch-manifest.ts`) so that only the reviewed content hashes are approved.
7. **Approval is human.** Each approval names the reviewer, and the reviewed hash must equal the hash being approved.

### Per-page pipeline

| Step | Action | Gate | Evidence |
|------|--------|------|----------|
| 1 | Deep extraction (single page) | Owner authorization for the group, no sync active | New `content_hash`, chunk count |
| 2 | Diff review against the current approved version | — | Char diff, sensitive-term scan |
| 3 | Human review | Individual for sensitive or flagged pages, sampled for batches | Reviewer, timestamp |
| 4 | Approval | RISK-01 gate, manifest digest | `hr_page_approvals` row |
| 5 | Publication check | — | `coverage-publication-status.sql` → `ACCEPTED` |
| 6 | Retrieval acceptance | — | `scripts/coverage-acceptance-live.ts` → PASS |

A page is **ACCEPTED** only when steps 5 and 6 both pass.

---

## 3. Manifest

### BATCH_A — 17 pages, 7,618 chars

| # | Page | Tier | Missing | Sensitivity | Approval | Workstream | Page ID | Acceptance question | Notes |
|---|------|------|---------|-------------|----------|------------|---------|---------------------|-------|
| 1 | Time & Attendance Policy | 3 | 859 | routine | batch | C8X-107BL | `793f3092` | What is the time and attendance policy? | — |
| 2 | Company Policy Template | 3 | 749 | routine | individual | C8X-107BL | `704a5c09` | Where is the company policy template? | Flagged in BatchA-Manifest: template page, verify placeholder content is intentional. Consider excluding from employee retrieval. |
| 3 | Federal Holidays | 3 | 736 | routine | batch | C8X-107BL | `4663ba64` | What are the federal holidays? | — |
| 4 | Getting Paid | 3 | 735 | routine | batch | C8X-107BL | `a54d8dc5` | How do I get paid? | — |
| 5 | Timekeeping in Unanet | 3 | 655 | routine | batch | C8X-107BL | `68d55713` | How do I do timekeeping in Unanet? | — |
| 6 | Bereavement Leave | 3 | 585 | routine | batch | C8X-107BL | `5a406d06` | What is the bereavement leave policy? | — |
| 7 | Voting Leave | 3 | 539 | routine | batch | C8X-107BL | `54ed8b7d` | Do I get voting leave? | — |
| 8 | Jury Duty | 3 | 530 | routine | batch | C8X-107BL | `972e58f7` | What happens if I get called for jury duty? | — |
| 9 | Sick Leave | 3 | 421 | routine | batch | C8X-107BL | `43f62913` | How much sick leave do I get? | — |
| 10 | General HR Requests | 3 | 404 | routine | batch | C8X-107BL | `8ece09cd` | How do I submit general HR requests? | — |
| 11 | Social Media Policy | 3 | 397 | routine | batch | C8X-107BL | `49633ae7` | What is the social media policy? | — |
| 12 | Device Password Policy | 3 | 211 | routine | batch | C8X-107BL | `c3b18d71` | What are the device password requirements? | — |
| 13 | Cybersecurity Policy | 3 | 171 | routine | batch | C8X-107BL | `b23510f3` | What is the cybersecurity policy? | — |
| 14 | Sick Leave Abuse | 3 | 165 | routine | individual | C8X-107BL | `e2147791` | What counts as sick leave abuse? | Flagged in BatchA-Manifest: contains disciplinary procedures. Review nested content individually. |
| 15 | Travel Emergencies Guidelines | 3 | 157 | routine | batch | C8X-107BL | `aa50616f` | What should I do in a travel emergency? | GAP-01: no stemming in keyword extraction; "emergency" does not match title "Emergencies", so "Travel Policy" ranks first. |
| 16 | Equal Opportunity Statement | 3 | 155 | routine | batch | C8X-107BL | `ff90da06` | What is the equal opportunity statement? | — |
| 17 | Emergency Communication Plan | 3 | 149 | routine | batch | C8X-107BL | `d6414766` | What is the emergency communication plan? | — |

### BATCH_B — 11 pages, 27,033 chars

| # | Page | Tier | Missing | Sensitivity | Approval | Workstream | Page ID | Acceptance question | Notes |
|---|------|------|---------|-------------|----------|------------|---------|---------------------|-------|
| 18 | Career Tracks & Levels | 2 | 3,931 | routine | batch | C8X-107BK | resolve by title | What are the career tracks and levels? | — |
| 19 | Temporary Furlough Guidelines | 2 | 3,740 | routine | batch | C8X-107BK | resolve by title | What are the temporary furlough guidelines? | — |
| 20 | Offboarding | 2 | 3,146 | routine | batch | C8X-107BK | resolve by title | What is the offboarding process? | — |
| 21 | Additional Insurances | 2 | 2,757 | routine | batch | C8X-107BK | resolve by title | What additional insurances are offered? | — |
| 22 | Friends Code Of Conduct | 2 | 2,746 | routine | batch | C8X-107BK | resolve by title | What is the code of conduct? | — |
| 23 | Mandatory Training | 2 | 2,493 | routine | batch | C8X-107BK | resolve by title | What mandatory training do I need to complete? | — |
| 24 | Onboarding Buddy Hub | 2 | 2,470 | routine | batch | C8X-107BK | resolve by title | How does the onboarding buddy program work? | — |
| 25 | Remote Work Policy | 2 | 1,750 | routine | batch | C8X-107BK | resolve by title | What is the remote work policy? | — |
| 26 | Expense Policy | 2 | 1,743 | routine | batch | C8X-107BK | resolve by title | What is the expense policy? | — |
| 27 | Incident and Response Policy | 2 | 1,232 | routine | batch | C8X-107BK | resolve by title | What is the incident response policy? | — |
| 28 | Rippling HR | 2 | 1,025 | routine | batch | C8X-107BK | resolve by title | How do I use Rippling? | — |

### BATCH_C — 2 pages, 2,615 chars

| # | Page | Tier | Missing | Sensitivity | Approval | Workstream | Page ID | Acceptance question | Notes |
|---|------|------|---------|-------------|----------|------------|---------|---------------------|-------|
| 29 | Military Duty | 2 | 1,400 | routine | individual | C8X-107BK | resolve by title | What is the military duty leave policy? | Reclassified to individual review (FIND-05, owner 2026-12-09). |
| 30 | Unpaid Leave | 2 | 1,215 | routine | individual | C8X-107BK | resolve by title | Can I take unpaid leave? | Reclassified to individual review (FIND-05, owner 2026-12-09). |

### INDIVIDUAL — 5 pages, 55,793 chars

| # | Page | Tier | Missing | Sensitivity | Approval | Workstream | Page ID | Acceptance question | Notes |
|---|------|------|---------|-------------|----------|------------|---------|---------------------|-------|
| 31 | Hiring at Friends | 1 | 26,243 | sensitive | individual | C8X-107BK | resolve by title | What is the hiring process at Friends? | Interview processes and candidate evaluation. Full review of nested toggle content required. |
| 32 | Parental Leave | 1 | 11,447 | high-impact | individual | C8X-107BK | resolve by title | What is the parental leave policy? | Eligibility rules, state-specific requirements, benefit calculations. |
| 33 | Healthcare Benefits | 1 | 8,774 | high-impact | individual | C8X-107BM | resolve by title | What are the healthcare benefits? | Publication report prepared (docs/C8X-107BM-Publication-Readiness.md). |
| 34 | Travel Policy | 1 | 7,189 | high-impact | individual | C8X-107BK | resolve by title | What is the travel policy? | Expense limits and approval workflows. |
| 35 | Compensation Bands & Step Increases | 2 | 2,140 | sensitive | individual | C8X-107BK | resolve by title | How do compensation bands and step increases work? | Most sensitive page. Salary information and promotion criteria. |

### SENSITIVE_REVIEW — 3 pages, 5,266 chars

| # | Page | Tier | Missing | Sensitivity | Approval | Workstream | Page ID | Acceptance question | Notes |
|---|------|------|---------|-------------|----------|------------|---------|---------------------|-------|
| 36 | Sexual Harassment Prevention Policy | 2 | 3,974 | sensitive | individual | C8X-107BK | resolve by title | What is the sexual harassment prevention policy? | Policy language is legally significant; verify verbatim. |
| 37 | Performance Tracking | 2 | 1,131 | sensitive | individual | C8X-107BK | resolve by title | How does performance tracking work? | Review process details. |
| 38 | Termination of Employment Policy | 3 | 161 | sensitive | individual | C8X-107BK | resolve by title | What is the termination of employment policy? | Legal implications. Excluded from Batch A for this reason. |

Page IDs: Batch A IDs come from `docs/BatchA-Manifest.md`. Other pages are matched by exact title in `coverage-publication-status.sql`, which reports `MISSING_PAGE` or `DUPLICATE_TITLE` if the title doesn't match exactly one page.

---

## 4. Automated acceptance tests

| Layer | File | Runs | What it proves |
|-------|------|------|----------------|
| Manifest integrity | `src/hr/__tests__/coverage-acceptance.test.ts` | CI (`npm test`) | 38 unique pages, group counts, 98,325-char total, sensitive pages approved individually, SQL page list matches the manifest |
| Retrieval routing (offline) | same file | CI | Each acceptance question, run through the production pipeline (keyword extraction → per-term RPC → relevance scoring) against a mocked RPC, returns the expected page as the top citation |
| Publication status (read-only SQL) | `scripts/coverage-publication-status.sql` | Owner, any time | Per page: page exists, current hash approved and effective, chunks stored at that hash, future approvals (RISK-01) |
| Live retrieval (production) | `scripts/coverage-acceptance-live.ts` | Owner-authorized (`HR_ACCEPTANCE_LIVE_AUTHORIZED=C8X-107BK`) | Through the `hr_reader` role and `hr_retrieve_knowledge_v3`, each question's top citation is the expected page |

**Current offline result (2026-12-07, after the GAP-01 fix):** 52/52 pass, and **all 38 pages route correctly**. No production run has been done.

The live runner uses only the least-privilege `hr_reader` pool and makes no changes to content, approvals, or sync. `hr_retrieve_knowledge_v3` writes `hr_audit_events` rows when it returns personalized pages, which is by design. The 38 pages are expected to be `employee_safe`, so no audit rows are expected. The live runner must not run during sync or approval activity.

### Known gaps

| ID | Page | Question | Result | Cause | Fix (needs authorization) |
|----|------|----------|--------|-------|---------------------------|
| GAP-01 | Travel Emergencies Guidelines | "What should I do in a travel emergency?" | **FIXED in code 2026-12-07** (was: Travel Policy) | (1) `%emergency%` does not match "Emergencies"; (2) the generic "travel" synonym added "travel policy", which gave Travel Policy the top title bonus | 2-entry targeted change in `HR_SYNONYMS`: singular/plural bridge, and the "travel policy" expansion suppressed only for emergency questions. Regression: `gap-01-travel-emergency.test.ts` (11). Not deployed. |

---

## 5. Automated pipeline (C8X-107BK, prepared 2026-12-07)

| Stage | Command | Writes | Gate |
|-------|---------|--------|------|
| Resolve | `npx tsx scripts/coverage-pipeline.ts resolve --group <G>` | None | — |
| Extract (dry run) | `… extract --group <G>` | None (reads Notion, plans hash and chunks) | — |
| Extract and index | `… extract --group <G> --execute` | Chunks and page hash, via `stagePageVersion` | `HR_COVERAGE_EXTRACT_AUTHORIZED=C8X-107BK:<G>`, `HR_COVERAGE_MIGRATION_021_STATE=APPLIED`; holds the `hr_wiki_sync` lease; one page at a time; stops on first failure |
| Review | `… review --group <G> --out packet.json` | None | Produces a digest-protected manifest, sensitive-term flags, and future-approval counts |
| Approve (batch) | `… approve --packet packet.json --mode batch --reviewer <admin> --digest <digest> --execute` | Approvals | `HR_COVERAGE_APPROVAL_AUTHORIZED=C8X-107BK:<G>`; RISK-01 preflight and tripwire; routine pages with no future approvals only |
| Approve (individual) | `… --mode individual --page "<title>" …` | One approval | Same gates; required for sensitive, flagged, and future-approval pages |
| Validate | `coverage-publication-status.sql`, then `coverage-acceptance-live.ts` | None | Live runner needs `HR_ACCEPTANCE_LIVE_AUTHORIZED=C8X-107BK` |

Indexing: chunks written to `hr_knowledge_chunks` are indexed by the keyword search (migrations 017–018) on write. Approval publishes to the existing pilot retrieval path only. **It never grants employee access.**

**Recommended order:** migration 021 `APPLIED` → migration 022 `APPLIED` (resolves RISK-01 in the database) → BATCH_A → BATCH_B → BATCH_C → INDIVIDUAL → SENSITIVE_REVIEW, with validation after each group.
