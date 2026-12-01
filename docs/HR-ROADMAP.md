# HR Knowledge System Roadmap

**Last Updated:** 2026-11-29
**Current Workstream:** C8X-107BT-A-QA3 (Version Integrity Fix)
**Status:** PRODUCTION_BASELINE_VERIFIED — Pending Dry-Run Authorization

---

## Roadmap Sequence

The HR Knowledge System follows this agreed sequence:

| Phase | Workstream | Description | Status |
|-------|------------|-------------|--------|
| 1 | Knowledge Foundation | Secure HR foundation, schema, Notion sync | ✓ DEPLOYED |
| 2 | Keyword Search | Full-text search with relevance tuning | ✓ DEPLOYED |
| 3 | Conversational Follow-ups | Thread-aware context in responses | ✓ DEPLOYED |
| 4 | Private Channel Conversations | DM pilot with gated access | ✓ DEPLOYED |
| 5 | **BT-A: Final Verification** | Version integrity fix and deployment | ◐ IN PROGRESS |
| 6 | BT-B: Channel Questions | @mentions with private DM responses | ○ NOT STARTED |
| 7 | Knowledge Expansion | Healthcare, Batch A, remaining content | ○ NOT STARTED |
| 8 | Relevance Optimization | Search ranking improvements | ○ NOT STARTED |
| 9 | Employee Rollout | General employee access | ○ NOT STARTED |

---

## Phase 1: Knowledge Foundation

**Status:** ✓ DEPLOYED

### Workstreams

| ID | Description | Commits | Status |
|----|-------------|---------|--------|
| M1 | Secure HR foundation | `3badfeb` | ✓ Deployed |
| M3.2 | Notion knowledge connector | `a9148bd`, `4196f1c`, `d3bae02` | ✓ Deployed |
| — | LLM foundation, citation validator | `7e1e396` | ✓ Deployed |
| — | Gated private pilot pipeline | `0ee8c80`, `c63a441` | ✓ Deployed |

### Deliverables

- HR-isolated Supabase project (`vzrlnshdxrupukzhfllf`)
- Notion connector with approved roots
- Chunk-based content storage with versioning
- RLS policies for all HR tables
- Citation validator for answer integrity

### Migrations

- 001–014 applied to production

---

## Phase 2: Keyword Search

**Status:** ✓ DEPLOYED

### Workstreams

| ID | Description | Commits | Status |
|----|-------------|---------|--------|
| C8X-107BQ | Keyword search deployment | `7302aac` | ✓ Deployed |
| C8X-107BS | Keyword search with relevance tuning | `7302aac` | ✓ Deployed |
| C8X-107BS-QA | Retrieval deduplication | `0d0c33e` | ✓ Deployed |
| C8X-107BS-QA4 | Informal question reliability | `b32965b`, `ba5ca79` | ✓ Deployed |

### Deliverables

- `pg_trgm` trigram search
- `tsvector` keyword search
- Relevance-tuned ranking
- `hr_retrieve_knowledge_v3` RPC

### Migrations

- 017 (keyword search)
- 017a-c (relevance fixes)
- 018 (retrieval deduplication)

### Documentation

- `docs/HR-Keyword-Search-Design.md`
- `docs/C8X-107BQ-Deployment.md`

---

## Phase 3: Conversational Follow-ups

**Status:** ✓ DEPLOYED

### Workstreams

| ID | Description | Commits | Status |
|----|-------------|---------|--------|
| C8X-107BT | Conversational follow-ups | `f5b7042`, `29cdb4b` | ✓ Deployed |

### Deliverables

- Thread-aware context extraction
- In-thread bot responses
- Follow-up question handling

---

## Phase 4: Private Channel Conversations (DM Pilot)

**Status:** ✓ DEPLOYED

### Workstreams

| ID | Description | Commits | Status |
|----|-------------|---------|--------|
| C8X-107BT-A | DM pilot access | `b61a046`, `d75af05` | ✓ Deployed |
| C8X-107BT-A-QA1 | Query augmentation | `80f1be3` | ✓ Deployed |
| C8X-107BT-A-QA2 | Healthcare synonyms, thread-first UX | `d8e234d`, `01df8a1` | ✓ Deployed |

### Deliverables

- Private DM handling via `dm-handler.ts`
- Pilot user gating via `hr-pilot-access.ts`
- RLS for search and publication tables

### Migrations

- 019 (search tables RLS)
- 020 (publication tables RLS)

---

## Phase 5: BT-A Final Verification and Deployment

**Status:** ◐ PRODUCTION_BASELINE_VERIFIED — Pending Dry-Run Authorization

### Current Workstream

| ID | Description | Commits | Status |
|----|-------------|---------|--------|
| C8X-107BT-A-QA3 | Version integrity fix | `70fc6f2`, `7765652`, `4f9f50a`, `91ec6fc` | CI_VERIFIED |

### Problem Statement

The `hr_retrieve_knowledge_v3` function validated approvals against `page.content_hash` instead of `chunk.page_content_hash`, causing approved content to disappear when pages were re-synced.

### Production Failure (2026-11-28)

**Error:** `ERROR 42883: function "hr_delete_unapproved_chunks(UUID, TEXT)" does not exist`
**Location:** Line 536 in `scripts/021-production-migration.sql`
**Execution Method:** Supabase SQL Editor

**Root Cause:** UNRESOLVED. Evidence gaps prevent confirmation:
1. No production error logs showing exact failure point
2. No confirmation of Supabase SQL Editor transaction behavior
3. No reproduction in controlled environment

**Post-Failure State:** Production rolled back to pre-021 state. All functions at migration 020 baseline.

### Revised Execution Strategy (2026-11-29)

1. **Use original migration file** (no explicit transaction wrapping)
2. **psql-based execution via GitHub Actions** (not Supabase SQL Editor)
3. **`--single-transaction` flag** ensures atomic rollback on any error
4. **Protected production environment** with required approval
5. **Input validation** prevents shell injection via workflow inputs
6. **SSL verification** confirms encrypted database connection
7. **Same execution mechanism** in CI and production

### CI Verification

**Run ID:** 46291528233
**URL:** https://github.com/CityFriends/ai-bd-team/actions/runs/46291528233
**Commit:** `91ec6fc`
**Date:** 2026-11-29
**Result:** ✓ ALL 23 TESTS PASSED

Key tests verified:
- Migration application with checksum verification
- Mid-migration failure rollback (confirms `--single-transaction` atomicity)
- Concurrency tests (sync/approval serialization)
- Rollback and reapplication
- First-time installation

### Deliverables

| Artifact | Location | Status |
|----------|----------|--------|
| Migration 021 | `src/hr/migrations/021_ai_retrieval_version_integrity.sql` | ✓ Written |
| Rollback script | `scripts/021-rollback.sql` | ✓ Written |
| Pre-migration verification | `scripts/021-pre-migration-verification.sql` | ✓ Written |
| Post-migration verification | `scripts/021-post-migration-verification.sql` | ✓ Written |
| Integration tests | `scripts/021-database-integration-test.sql` | ✓ Written |
| Concurrency demo | `scripts/021-concurrency-demo.sql` | ✓ Written |
| TypeScript tests | `src/hr/__tests__/version-integrity-integration.test.ts` | ✓ Written |
| Architecture doc | `docs/HR-Version-Preservation-Architecture.md` | ✓ Written |
| CI workflow | `.github/workflows/hr-database-verification.yml` | ✓ CI_VERIFIED |
| Production workflow | `.github/workflows/hr-production-migration.yml` | ✓ Security verified |
| Verification plan | `docs/C8X-107BT-A-QA3-Database-Verification-Plan.md` | ✓ Updated |

### Migration File

**File:** `src/hr/migrations/021_ai_retrieval_version_integrity.sql`
**SHA256:** `f59d6717c27470cd56716f778542e5f57de8317197119965fc65b1bae236f72c`

### Authorization Gates

| Gate | Status | Date |
|------|--------|------|
| SQL review complete | ✓ | 2026-11-28 |
| Migration 021 authorized | ✓ | 2026-11-28 |
| Production execution (SQL Editor) | ✗ FAILED | 2026-11-28 |
| CI verification (revised workflow) | ✓ | 2026-11-29 |
| Production environment setup | ✓ | 2026-11-29 |
| Production baseline verification | ✓ | 2026-11-29 |
| Workflow-only PR | ✓ PR #19 | 2026-12-01 |
| **Workflow-only PR merge** | PENDING | — |
| **Production dry-run authorization** | PENDING | — |
| Production migration authorization | PENDING | — |

### Workflow-Only PR

| Field | Value |
|-------|-------|
| PR | https://github.com/CityFriends/ai-bd-team/pull/19 |
| Branch | `workflow/hr-production-migration-021` |
| Changed file | `.github/workflows/hr-production-migration.yml` |
| Railway impact | None (workflow file, not application code) |

**CI Note:** PR CI failures are pre-existing lint/format issues on `main`, unrelated to workflow. Workflow YAML is valid.

### Verified Production Baseline (2026-12-01)

| Metric | Value |
|--------|-------|
| Total approval records | 90 |
| Active approvals | 41 |
| Future approvals | 1 |
| Expired approvals | 15 |
| Revoked approvals | 33 |
| Non-revoked approvals | 57 |
| Non-revoked with matching chunks | 57 |
| Orphaned approvals | 0 |
| `hr_delete_unapproved_chunks` | NOT EXISTS (expected) |
| GitHub `hr-production` environment | Created |
| Required reviewers | Enabled |

**Note:** Previous 75-record count excluded 15 expired non-revoked approvals. Expired historical approvals and their associated chunks are preserved.

### Residual Risks

| ID | Risk | Severity | Mitigation | Resolution Gate |
|----|------|----------|------------|-----------------|
| RISK-01 | Batch approval (`hr_approve_knowledge_page`) revokes ALL non-revoked approvals for a page, including scheduled future policy approvals | Medium | Do NOT use batch approval on pages containing scheduled future policy versions. Use `hr_stage_future_policy` for date-aware workflows. | Document in operational runbook before enabling `HR_APPROVAL_ACTIONS_ENABLED` |
| RISK-02 | Multi-RPC sync workflow not proven safe against partial chunk insertion failures and concurrent sync operations | Medium | Keep `HR_NOTION_SYNC_ENABLED=false`. CI tests verify individual RPC atomicity but not complete TypeScript workflow. | Full end-to-end sync workflow testing required before enabling sync |

**Operational Restrictions (until risks resolved):**
- Do NOT enable `HR_NOTION_SYNC_ENABLED`
- Do NOT enable `HR_APPROVAL_ACTIONS_ENABLED`
- Do NOT use batch approval on pages with scheduled future versions
- Do NOT enable background sync or publication jobs

### Operational Safeguards Required

| Safeguard | Variable | Required State |
|-----------|----------|----------------|
| Sync disabled | `HR_NOTION_SYNC_ENABLED` | NOT `'true'` |
| Approval actions disabled | `HR_APPROVAL_ACTIONS_ENABLED` | NOT `'true'` |
| No active transactions | Active connections query | Empty result |
| Backup available | Supabase dashboard | Latest backup confirmed |

### Next Steps

1. ~~CI verification of revised workflow~~ ✓ PASSED (Run 46291528233)
2. ~~Production environment setup~~ ✓ COMPLETE (2026-11-29)
3. ~~Production baseline verification~~ ✓ COMPLETE (90 total: 41 active, 1 future, 15 expired, 33 revoked)
4. ~~Workflow-only PR created~~ ✓ PR #19 (2026-12-01)
5. **Merge workflow-only PR #19** (requires authorization)
6. Add `HR_PRODUCTION_DATABASE_URL` secret to `hr-production` environment
7. **Authorize production dry-run** (dispatch from QA3 branch, `dry_run=true`)
8. Review dry-run output and confirm production state
9. Authorize production migration (`dry_run=false`, `confirm_migration_021=EXECUTE-021`)
10. Post-migration verification
11. Railway deployment authorization (with operational switches disabled)

---

## Phase 6: BT-B Channel Questions and @mentions

**Status:** ○ NOT STARTED

### Planned Workstream

| ID | Description | Dependencies |
|----|-------------|--------------|
| C8X-107BT-B | Channel questions with @mentions | C8X-107BT-A complete |

### Planned Deliverables

- Channel message handling
- @mention detection
- Private DM responses to public questions
- Access control for channel vs DM

### Acceptance Criteria

**[CANNOT BE RECOVERED]** — Original specification not found in repository. Must be defined by project owner before work begins.

---

## Phase 7: Knowledge Expansion

**Status:** ○ NOT STARTED (blocked by Phase 5)

### Content Remediation Pipeline

From `docs/HR-Remediation-Inventory.md`:

| Batch | Scope | Pages | Characters | Status |
|-------|-------|-------|------------|--------|
| Phase 1 | Healthcare Benefits | 1 | 8,774 | Report prepared |
| Batch A | Routine policies | 17 | 7,618 | Backlog |
| Batch B | Operational policies | 11 | 29,033 | Backlog |
| Batch C | Leave policies | 4 | 14,062 | Backlog |
| Individual | Sensitive policies | 5 | 38,838 | Backlog |

**Total:** 38 pages, 98,325 characters remaining

### Dependencies

- C8X-107BT-A-QA3 must be deployed (version integrity fix)
- Healthcare Benefits requires individual review
- Each batch requires human approval

### Documentation

- `docs/HR-Remediation-Inventory.md`
- `docs/C8X-107BM-Publication-Readiness.md`
- `docs/Healthcare-Benefits-Remediation.md`
- `docs/BatchA-Manifest.md`

---

## Phase 8: Relevance Optimization

**Status:** ○ NOT STARTED

### Planned Improvements

**[CANNOT BE RECOVERED]** — Original specification not found in repository. Known considerations:

- Search ranking tuning based on production usage
- Query understanding improvements
- Result diversity optimization

---

## Phase 9: Employee Rollout

**Status:** ○ NOT STARTED

### Dependencies

- All prior phases complete
- Content remediation complete (38 remaining pages)
- Security audit complete
- Project owner authorization

### Acceptance Criteria

**[CANNOT BE RECOVERED]** — Original specification not found in repository. Must be defined by project owner.

---

## Git Reference

### Current Branch

```
dev/c8x-107bt-a-qa3-version-preservation
```

### Commits Ahead of Main

| Commit | Message |
|--------|---------|
| `91ec6fc` | fix(hr): add --single-transaction to psql migration execution (C8X-107BT-A-QA3) |
| `f044cbb` | docs(hr): update verification plan with workflow security analysis |
| `4f9f50a` | fix(hr): advisory locking and approval atomicity for version integrity (C8X-107BT-A-QA3) |
| `7765652` | fix(hr): AI retrieval version integrity with chunk-level approval (C8X-107BT-A-QA3) |
| `70fc6f2` | feat(hr): implement approved version preservation in sync engine |

### Remote Sync

```
Branch: dev/c8x-107bt-a-qa3-version-preservation
Local:  91ec6fc
Remote: 91ec6fc (synchronized)
```

---

## Unrecovered Information

The following items could not be recovered from repository documentation or Git history:

1. **Original workstream definitions** — The sequence "Knowledge foundation → Keyword search → Conversational follow-ups → Private channel conversations → BT-A → BT-B → Knowledge expansion → Relevance optimization → Employee rollout" was provided by the project owner but specific acceptance criteria for BT-B, relevance optimization, and employee rollout were not found.

2. **BT-B acceptance criteria** — Channel @mention handling specifications not documented.

3. **Relevance optimization specifications** — No detailed plan found.

4. **Employee rollout criteria** — No formal acceptance criteria documented.

These items require project owner input before work can begin.

---

## Incidents

### INC-001: BD Assistant Responding to HR Leadership Channel (2026-12-01)

**Status:** ROOT CAUSE CONFIRMED — Pending Remediation

**Symptom:** FFTC assistant (BD team agents) responding to messages in HR leadership channel.

**Owner Verification (2026-12-01):**
- ✗ FFTC Assistant IS listed under Apps in HR leadership channel
- ✗ `SLACK_CHANNEL_ID` is NOT present in Railway variables

**Root Cause:**

| Issue | Location | Impact |
|-------|----------|--------|
| **No channel filtering on @mentions** | `src/live/agent.ts:357-384` | Responds to ANY channel where bot is a member |
| **Missing SLACK_CHANNEL_ID** | Railway config | `this.channelId = ''` (empty string default at line 268) |
| **BD app in HR channel** | Slack workspace | Bot receives all HR channel events |

The `app_mention` handler at `src/live/agent.ts:357-384` processes @mentions without any channel validation:

```typescript
this.app.event('app_mention', async ({ event }) => {
  // NO CHANNEL CHECK - responds regardless of which channel
  const message = await this.parseIncomingMessage(event);
  if (message) {
    await this.handleMessage(message);  // Processes and responds
  }
});
```

**Code Defect: DEF-001 (Confirmed)**

The `app_mention` handler at `src/live/agent.ts:357-384` lacks both channel and bot filtering:

| Missing Check | Impact |
|---------------|--------|
| Channel filter | Responds to @mentions in ANY channel where bot is a member |
| Bot filter | Responds to @mentions from integration bots (Notion, etc.) |

This is a **fail-open** defect. When `SLACK_CHANNEL_ID` is absent:
- `this.channelId = ''` (empty string default at line 268)
- Channel comparison is never true
- BUT `app_mention` bypasses channel check entirely

**Notion Integration Message Analysis:**

| Event Type | Has bot_id | Has subtype | Filtered by message handler | Filtered by app_mention |
|------------|------------|-------------|----------------------------|------------------------|
| Notion notification | Yes | `bot_message` | ✓ Filtered (line 433) | ✗ NOT filtered |
| Notion with @mention | Yes | `bot_message` | ✓ Filtered | ✗ NOT filtered |

**Conclusion:** If Notion integration @mentions a BD agent in HR channel, `app_mention` handler will process and respond. The defect explains automated Notion message responses.

**Data Contamination Assessment:**

BD Supabase tables that may contain HR channel data:
| Table | Fields at Risk |
|-------|----------------|
| `agent_thread_participation` | `channel_id`, `thread_ts` |
| `agent_memory` | `response_text`, `message_ts`, `thread_ts` |
| `agent_handoffs` | `context_summary`, `thread_ts` |

**Immediate Containment (Authorized):**

1. **Remove FFTC Assistant from HR leadership channel** in Slack workspace
   - This prevents further processing immediately
   - Does not affect FFTC functionality in other channels
   - Sufficient to prevent further Notion notification processing

**Additional Remediation (Requires Authorization):**

| Action | Scope | Authorization |
|--------|-------|---------------|
| Add `SLACK_CHANNEL_ID` to Railway | BD config | Project owner |
| Audit BD Supabase for HR channel IDs | Data cleanup | Project owner |
| Delete HR-related records from BD tables | Data cleanup | Project owner |
| Add channel filtering to `app_mention` handler | Code fix | Development |

**Minimal Fail-Closed Fix (DEF-001):**

Location: `src/live/agent.ts:357-384`

```typescript
// Handle @mentions
this.app.event('app_mention', async ({ event }) => {
  const msg = event as any;
  const messageId = msg.ts;

  // FAIL-CLOSED: Require explicit channel configuration
  if (!this.channelId) {
    console.error(`${this.displayName}: SLACK_CHANNEL_ID not configured - ignoring mention`);
    return;
  }

  // Channel filtering (fail-closed)
  if (msg.channel !== this.channelId) {
    console.log(`${this.displayName}: Ignoring mention in channel ${msg.channel} (expected ${this.channelId})`);
    return;
  }

  // Bot filtering (prevent integration loops)
  if (msg.bot_id || msg.subtype === 'bot_message') {
    console.log(`${this.displayName}: Ignoring bot mention (bot_id=${msg.bot_id})`);
    return;
  }

  // Dedupe: skip if we already processed this message
  if (this.processedMessages.has(messageId)) return;
  this.processedMessages.add(messageId);

  // ... existing code
});
```

**Regression Tests Required:**

| Test | Assertion |
|------|-----------|
| `app_mention with missing SLACK_CHANNEL_ID` | Returns immediately, no processing |
| `app_mention in wrong channel` | Returns immediately, logs channel mismatch |
| `app_mention from bot (has bot_id)` | Returns immediately, no processing |
| `app_mention from integration (subtype=bot_message)` | Returns immediately, no processing |
| `app_mention in correct channel from human` | Processes normally |

**Resolution Gates:**

| Gate | Status | Date |
|------|--------|------|
| Root cause identified | ✓ | 2026-12-01 |
| Defect documented (DEF-001) | ✓ | 2026-12-01 |
| Remove FFTC from HR channel | PENDING | — |
| Add SLACK_CHANNEL_ID to Railway | PENDING | — |
| BD Supabase audit | PENDING | — |
| Code fix authorized | PENDING | — |
| Fix implemented | PENDING | — |
| Regression tests pass | PENDING | — |

---

## PR #19 Merge Gate Evidence

### Railway Deployment Trigger

Railway deploys on push to main branch (standard configuration):

| File | Deployment Trigger |
|------|-------------------|
| `railway.json` | `startCommand: "npm run start:prod"` |
| `railway-hr.json` | `startCommand: "node dist/hr/index.js"` |

PR #19 adds `.github/workflows/hr-production-migration.yml` only. No Railway config changes. No automatic deployment trigger from workflow file merge.

### PR CI Failure Comparison

| Branch | Run | format-check | build (20.x) |
|--------|-----|--------------|--------------|
| PR #19 | 46755588706 | ✗ Check formatting | ✗ Lint |
| main | 46058917829 | ✗ Check formatting | ✗ Lint |

**Conclusion:** PR #19 CI failures are identical to main branch failures. Pre-existing lint/format issues, not workflow-related.

### Immutable Migration Checkout

Workflow uses exact commit checkout (`hr-production-migration.yml:75-79`):

```yaml
- name: Checkout code
  uses: actions/checkout@v4
  with:
    ref: ${{ github.sha }}  # Immutable - dispatched commit
```

### Migration Tracking Verification

Pre-migration and post-migration SQL scripts exist:
- `scripts/021-pre-migration-verification.sql`
- `scripts/021-post-migration-verification.sql`

Post-migration verification checks:
1. `hr_retrieve_knowledge_v3` uses `c.page_content_hash` (not `p.content_hash`)
2. `hr_delete_unapproved_chunks` exists with advisory locking
3. `hr_approve_knowledge_page` has advisory locking
4. Permissions: `anon` and `authenticated` cannot EXECUTE
5. Healthcare and PTO retrieval simulation

---

## December 15 Launch Timeline

**Target Date:** 2026-12-15 (Employee Rollout)
**Business Days Remaining:** 10 (as of 2026-12-01)
**Scope:** Full HR knowledge coverage (38 pages, 98,325 chars)

### Critical Path

| Step | Dependency | Automated | Human | Owner |
|------|------------|-----------|-------|-------|
| 1. Merge PR #19 | Authorization | — | < 1 day | Project Owner |
| 2. Add database secret | PR #19 merged | — | < 1 hr | Project Owner |
| 3. Production dry-run | Secret configured | 5 min | 1 hr review | Project Owner |
| 4. Migration 021 execution | Dry-run approved | 5 min | 1 hr verify | Project Owner |
| 5. Railway deployment | Migration verified | — | < 1 day | Project Owner |
| 6. INC-001 containment | — | — | 1 hr | Project Owner |
| 7. Content extraction (38 pages) | Migration deployed | 1-2 hrs | — | Automated |
| 8. Batch A+B approval (28 pages) | Extraction complete | — | 2-4 hrs | HR Team |
| 9. Individual review (5 pages) | — | — | 4-8 hrs | HR Team |
| 10. Sensitive pages (5 pages) | — | — | 2-4 hrs | HR Team |
| 11. Branding customization | — | 2-4 hrs | 1 hr review | Development |
| 12. Security review | All above | — | 2-4 hrs | Project Owner |
| 13. Employee rollout | All above | — | 1 day | Project Owner |

### Full Knowledge Coverage Assessment

**Inventory Status:** Exhaustive (38 pages identified in `docs/HR-Remediation-Inventory.md`)

| Tier | Pages | Characters | Remediation Type |
|------|-------|------------|------------------|
| 1 (Critical) | 4 | 53,653 | Individual review required |
| 2 (Significant) | 16 | 36,893 | Batch review with sampling |
| 3 (Minor) | 18 | 7,779 | Batch approval |
| **Total** | **38** | **98,325** | — |

### Why Pages Require Remediation

| Cause | Affected Pages | Resolution |
|-------|----------------|------------|
| Incomplete extraction (shallow vs deep) | All 38 | Re-extract with deep extraction |
| Missing nested toggle content | ~20 | Automated extraction |
| Missing table content | ~10 | Automated Markdown conversion |
| Missing callout/quote content | ~15 | Automated extraction |

**None require manual content editing.** Remediation is:
1. **Automated:** Re-extract content with full depth
2. **Manual:** Approve extracted content

### Automated vs Manual Work

| Phase | Work Type | Effort | Parallelizable |
|-------|-----------|--------|----------------|
| Content extraction | Automated | 1-2 hrs total | Yes (38 parallel) |
| Chunk generation | Automated | Included above | Yes |
| Hash computation | Automated | Included above | Yes |
| Batch A approval (14 routine) | Human approval | 1-2 hrs | Yes |
| Batch B approval (11 operational) | Human approval | 1-2 hrs | Yes |
| Batch C approval (4 leave) | Human approval | 1 hr | Yes |
| Individual review (5 sensitive) | Human review + approval | 4-8 hrs | Sequential |

### Batch Processing Capability

Existing infrastructure supports parallel processing:

| Component | Capability |
|-----------|------------|
| `syncPageContent()` | Individual page extraction |
| `hr_approve_knowledge_page()` | Batch approval RPC |
| `hr_stage_future_policy()` | Date-aware staging |
| Chunk upsert | Idempotent, conflict-safe |

**Parallel batch plan:**
1. Run extraction for all 38 pages (automated, ~2 min each)
2. Stage extracted content with new hashes
3. Approve Batch A (14 pages) in single call
4. Approve Batch B (11 pages) in single call
5. Approve Batch C (4 pages) after Parental Leave review
6. Individual review and approval (5 sensitive pages)

### Risk Assessment

| Risk | Impact | Likelihood | Mitigation |
|------|--------|------------|------------|
| Extraction failures | Medium | Low | Re-run individual pages |
| Approval conflicts | Medium | Low | Sequential approval for sensitive |
| Human review delays | High | Medium | Prioritize by sensitivity |
| Authorization bottlenecks | High | Medium | Batch authorizations where possible |

---

## Change Log

| Date | Author | Change |
|------|--------|--------|
| 2026-12-01 | Claude Code | PR #19 merge evidence, DEF-001 documented, full knowledge coverage assessment |
| 2026-12-01 | Claude Code | INC-001 root cause confirmed: missing channel filter in app_mention, FFTC in HR channel, missing SLACK_CHANNEL_ID |
| 2026-12-01 | Claude Code | Add INC-001 investigation (BD/HR channel isolation), December 15 timeline analysis |
| 2026-12-01 | Claude Code | Correct baseline to 90 total (41 active, 1 future, 15 expired, 33 revoked) |
| 2026-11-29 | Claude Code | Production baseline verified, environment confirmed, queries corrected |
| 2026-11-29 | Claude Code | CI verification passed (Run 46291528233), add security gate documentation |
| 2026-11-29 | Claude Code | Add --single-transaction to psql, input validation, SSL verification |
| 2026-11-28 | Claude Code | Production migration failed via SQL Editor, root cause unresolved |
| 2026-11-27 | Claude Code | Add GitHub Actions CI verification workflow |
| 2026-11-27 | Claude Code | Initial roadmap creation from Git history and documentation |
