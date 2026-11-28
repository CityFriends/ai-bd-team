# HR Knowledge System Roadmap

**Last Updated:** 2026-11-27
**Current Workstream:** C8X-107BT-A-QA3 (Version Integrity Fix)
**Status:** IMPLEMENTATION_COMPLETE — Pending Database Verification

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

**Status:** ◐ CI_VERIFIED — Pending Production Pre-Migration and Authorization

### Current Workstream

| ID | Description | Commits | Status |
|----|-------------|---------|--------|
| C8X-107BT-A-QA3 | Version integrity fix | `70fc6f2`, `7765652`, `4f9f50a`, `6e177ea` | CI_VERIFIED |

### Problem Statement

The `hr_retrieve_knowledge_v3` function validated approvals against `page.content_hash` instead of `chunk.page_content_hash`, causing approved content to disappear when pages were re-synced.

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
| CI workflow | `.github/workflows/hr-database-verification.yml` | ✓ Written |

### Verification Status

| Check | Result |
|-------|--------|
| TypeScript build | ✓ Passed |
| ESLint | ✓ No new errors (54 pre-existing) |
| Unit tests | ✓ 1311 passed |
| Database integration tests | ✓ 6/6 passed (CI run #46093067525) |

### CI Verification Results (2026-11-28)

**GitHub Actions Run:** [#46093067525](https://github.com/CityFriends/ai-bd-team/actions/runs/46093067525)
**Commit:** `6e177ea`
**Environment:** PostgreSQL 15 service container (isolated, no production connection)

| Test | Description | Result |
|------|-------------|--------|
| Integration Tests (6) | Advisory locks, chunk deletion, approval validation, immutability | ✓ PASSED |
| Concurrency: Sync First | Sync deletes unapproved, then approval fails (correct) | ✓ PASSED |
| Concurrency: Approval First | Approval succeeds, then sync preserves approved (correct) | ✓ PASSED |
| Same-Hash Sync | Re-sync with same hash preserves chunks | ✓ PASSED |
| Date-Aware PTO | 2026 retrievable today, 2027 not yet | ✓ PASSED |
| Rollback | Restore pre-021 function behavior | ✓ EXECUTED |
| Reapplication | Successfully reapply 021 after rollback | ✓ EXECUTED |

### Remaining Blockers

1. ~~Production pre-migration verification~~ ✓ PASSED (2026-11-28)
2. ~~Migration 021 authorization~~ ✓ AUTHORIZED (2026-11-28)
3. ~~Final SQL review~~ ✓ COMPLETE (2026-11-28)
4. **Migration 021 execution** — Awaiting operational safeguard confirmation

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

1. Verify operational safeguards in Railway HR service configuration
2. Confirm no active HR transactions immediately before migration
3. Execute transaction-wrapped migration 021 via Supabase SQL Editor
4. Execute post-migration verification
5. Report results
6. Railway deployment authorization (with operational switches disabled)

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
| `4f9f50a` | fix(hr): advisory locking and approval atomicity for version integrity (C8X-107BT-A-QA3) |
| `7765652` | fix(hr): AI retrieval version integrity with chunk-level approval (C8X-107BT-A-QA3) |
| `70fc6f2` | feat(hr): implement approved version preservation in sync engine |

### Remote Sync

```
Branch: dev/c8x-107bt-a-qa3-version-preservation
Local:  4f9f50a
Remote: 4f9f50a (synchronized)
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

## Change Log

| Date | Author | Change |
|------|--------|--------|
| 2026-11-27 | Claude Code | Add GitHub Actions CI verification workflow |
| 2026-11-27 | Claude Code | Initial roadmap creation from Git history and documentation |
