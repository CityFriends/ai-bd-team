# HR Knowledge System Roadmap

**Last Updated:** 2026-12-09
**Current Workstream:** C8X-107BT-A-QA3 (Version Integrity Fix), with C8X-107BK (full knowledge coverage) prepared in parallel
**Status:** Dry run attempt 1 (run 48428167566) **failed safely** with a database password authentication error. No query ran and nothing changed. TLS and project checks passed. Next gate: the owner corrects `HR_PRODUCTION_DATABASE_URL`, pre-checks it locally, then re-dispatches. SEC-001: REMEDIATED — FINAL REVOCATION VERIFICATION PENDING (non-blocking).
**Launch target:** 2026-12-15. Full 38-page knowledge coverage is **mandatory MVP scope**.
**Handover:** [`docs/HR-HANDOVER.md`](HR-HANDOVER.md)

---

## Current Execution Status (2026-12-09)

Consolidated evidence for the "Final Production Execution and Security Remediation" instruction. Nothing in this section was mutated in production.

| # | Item | Status | Evidence |
|---|------|--------|----------|
| 1 | PR #20 TLS CA | ✓ **MERGED** `f449ba2` (2026-12-09 21:51 UTC). No Railway deployment. | § PR #20 Merge Evidence |
| 2 | Workflow protection (FIND-01/02) | ✓ **CONFIGURED + API-verified**. Gate-test run 48414233078 was rejected by the owner (2026-12-09). The DB secret is not yet introduced. | § FIND-01 Configuration |
| 3 | SEC-001 rotation | **REMEDIATED — FINAL REVOCATION VERIFICATION PENDING.** The replacement is live and verified; legacy keys are disabled (owner-attested); 0 dependencies. It is independent of the 021 dry run. | § SEC-001 Verification |
| 4 | Migration 021 dry run | ✓ **READY** (23:11 UTC). Awaiting owner dispatch and gate approval. | § Dry-Run Readiness |
| 5 | Release candidate | Baseline `6cf52b8` + FIND-05 classification commit `b479829`. CI_VERIFIED; not merged or deployed. | § Release Candidate |
| 6 | Coverage queue | ✓ 26 batch / 12 individual; 14 approval decisions. Owner **source review** of the 12 individual pages is done (not approval). Extraction is fail-closed on any omission (`0a622ea`). | [`HR-Owner-Approval-Queue.md`](HR-Owner-Approval-Queue.md) |
| 7 | INC-001 / DEF-001 / DEF-002 / DEF-003 | Containment maintained; assessment OPEN. DEF-001 and DEF-002 are on separate BD branches. DEF-003 is recorded. | § Incidents, Issue Register |

### SEC-001 Verification (2026-12-09 22:12 UTC): FAILED

The owner reported both Supabase keys rotated and the dependency SQL executed. Verification shows the rotation **has not reached `fftc-hr`, and the exposed key is not revoked**:

| Check | Result |
|-------|--------|
| `fftc-hr` `HR_SUPABASE_SERVICE_KEY` | ✗ Type **legacy JWT**, fingerprint `sha256:45efb44a6d36` = **the exposed key** (read from Railway, value never printed) |
| `fftc-hr` deployment | Unchanged: `bea1f741` (`f0818c4`), 2026-11-28. No redeploy happened. |
| Exposed key accepted by Supabase? | ✗ **Yes.** `scripts/sec-001-key-check.ts` via `railway run -s fftc-hr` returned HTTP 200 on a read-only HEAD count (41 pages). The legacy JWT keys are **not** disabled. |
| App health | ✓ `GET /health` → 200 (still on the exposed key) |
| Operational switches | ✓ `HR_NOTION_SYNC_ENABLED=false`, `HR_APPROVAL_ACTIONS_ENABLED=false` |
| `ai-bd-team` | ✓ Unchanged: `9c137ded` (`a9148bd`). It is not a consumer. |
| Dependency SQL results | Not yet received from the owner |

**Re-verification after the owner fix (2026-12-09 22:34–22:38 UTC):**

| Check | Result |
|-------|--------|
| `fftc-hr` key | ✓ `sb_secret`, fingerprint `sha256:b790c03fce86`. Not the exposed key. |
| Replacement key accepted | ✓ HTTP 200 via `railway run … sec-001-key-check.ts --expect accept` (22:34 and 22:37) |
| Deployment | ✓ `90f9f811` SUCCESS 22:28 UTC on `f449ba2` (`main`). Railway built `main`, not `f0818c4`; the app code is **identical** (`git diff f0818c4 f449ba2` touches only the migration workflow file). The release candidate was not deployed. |
| Health and connectivity | ✓ `/health` 200. Logs show `Database: connected`, `Slack: connected` (Socket Mode), `Ready.` No auth, 401 or PGRST errors. |
| Switches | ✓ Both `false` |
| BD Team | ✓ `ai-bd-team` `9c137ded` unchanged and processing normally (collector run 22:00, scheduler ticks) |
| Legacy keys disabled | ✓ Owner-confirmed in the dashboard |
| Dependency SQL | ✓ Owner: 0 dependencies |
| Exposed key rejected | **PENDING.** The owner's attempts failed on input (empty or unrecognized format), so no valid rejection test has completed. Claude does not handle the exposed key. The credential-free probe is **inconclusive**: a forged legacy-format key returns `401 Invalid API key` both before and after the disable, so it cannot distinguish the two states. |

**Final revocation verification: alternatives (2026-12-09)**

0. *Result 2026-12-09 ~23:00 UTC:* the owner ran `sec-001-legacy-status.sh`, which returned **HTTP 401**: the CLI login is not authorized for this Management API call, so the result is inconclusive. Remaining options: run `supabase login` again (or use a short-lived personal access token in `SUPABASE_ACCESS_TOKEN`) and re-run, or use option 2.
1. **Preferred, no exposed-key handling:** `bash scripts/sec-001-legacy-status.sh` (owner). It is a read-only Supabase Management API GET of `/v1/projects/vzrlnshdxrupukzhfllf/api-keys/legacy`. It authenticates with the owner's existing Supabase CLI login (keychain) and prints only `legacy_api_keys_enabled` plus PASS/FAIL. Claude's attempt to run this check was blocked by the session's permission policy (keychain credential access), so the owner runs it.
2. **Definitive key test, no typing:** copy the legacy `service_role` key in the dashboard, then run `HR_SUPABASE_URL=https://vzrlnshdxrupukzhfllf.supabase.co npx tsx scripts/sec-001-key-check.ts --expect reject --clipboard`. The key is read from the clipboard and trimmed, never echoed. Format errors now report the length only. Clear the clipboard afterwards.
3. The credential-free gateway probe is **not** usable: it returns the same 401 before and after the disable.

**Independence from the 021 dry run:** independent. The dry run authenticates with the Postgres connection string in `HR_PRODUCTION_DATABASE_URL`, not with any Supabase API key. Disabling or re-enabling legacy API keys has no effect on it, and the verification touches nothing the dry run uses. The outstanding check runs in parallel and does not gate migration 021.

**Prohibited:** re-enabling legacy keys, retrieving the exposed key from transcripts, or printing any credential.

Earlier diagnosis, kept for the record. Likely cause: a new secret key was created, but the Railway variable was not changed or its staged change was not deployed, and the legacy keys were not disabled. The alternative is a change made in a different Supabase project. Owner steps to finish are in handover § 5, "Completion steps".

### PR #20 Verification (2026-12-09)

| Check | Result |
|-------|--------|
| Diff scope | ✓ 1 file (`.github/workflows/hr-production-migration.yml`), +38/−0. One `EXPECTED_CA_SHA256` env line plus one "Install Supabase root CA" step before "Validate database connection" |
| Certificate source | ✓ SHA256 `80:70:25:AD:…:E6:CA:FA` equals Supabase's published `prod-ca-2021.crt` (downloaded from Supabase's official distribution bucket and fingerprinted 2026-12-09). It also equals the CA pinned in `src/hr/database/hr-client.ts`. Self-signed root `CN=Supabase Root 2021 CA`, valid until 2031-04-26 |
| Fail-closed | ✓ Fingerprint mismatch → `exit 1`. Missing or unreadable cert → empty fingerprint → mismatch → `exit 1`. `psql … sslmode=verify-full … \|\| exit 1` is unchanged. Nothing falls back to `require` or `prefer`. The step runs before any secret is used. |
| Approved migration identity | ✓ Unchanged: `91ec6fca…e0f08e8`, SHA256 `f59d6717…f72c` (re-hashed from the approved commit 2026-12-09) |
| CI | ✗ `format-check` (Prettier, 164 files) and `build (20.x)` (ESLint errors in BD files). These are **identical** to `main` run 47927869817. The diff touches no linted or formatted source. Same narrowly scoped exception as PR #19. |
| Railway | Autodeploy owner-confirmed disabled on both services (2026-12-07). Pre-merge baseline: `fftc-hr` `bea1f741` (`f0818c4`), `ai-bd-team` `9c137ded` (`a9148bd`). The app code on `main` and on the PR #20 head is identical to the deployed `f0818c4`: the only diff is the workflow file. |

### Pre-021 Production Baseline (recorded 2026-12-09)

| Metric | Value | Source |
|--------|-------|--------|
| Migration state | **PRE_021**. `retrieve_md5 f17791fbdb45ec7943d97b8a8bff39f8`, `approve_md5 78103280f5af6014ff2d220f1c1b3460` | Claude, `hr_shadow_reader`, verify-full TLS, 22:38 and 23:11 UTC |
| Policy date | 2026-12-09 | Owner, SQL editor |
| Approvals | total **90**: active **41**, future **1**, expired **15**, revoked **33** | Owner; independently matched by Claude (22:38 UTC) |
| Pages with an active approval | **41** | Owner and Claude |
| Approvals digest | `096a9b558bba273ae80382cf49434376` | Owner = Claude (identical) |
| Approved versions with chunks | **57** (= 41 + 1 + 15 non-revoked approvals) | Owner |
| Approved chunks / total chunks | **114 / 114** | Owner |
| Approved-chunks digest | `5087103808cc2dc3498f73e1585c528e` | Owner |
| Backup | Latest completed backup 2026-12-09 13:13 UTC, within 24 h. PITR status was not reported. | Owner |
| vs 2026-12-01 | Approval counts identical (90/41/1/15/33) | — |

**Post-021 acceptance:** after execution, re-running `scripts/021-production-baseline.sql` must reproduce every value above, including both digests. Migration 021 changes function definitions only, not data.

### Dry-Run Readiness (2026-12-09 23:11 UTC): READY

| Check | Result |
|-------|--------|
| `HR_PRODUCTION_DATABASE_URL` | ✓ Environment secret on `hr-production` (added 23:09:47 UTC). The repo has only `RAILWAY_TOKEN`; the DB URL is not at repository level. |
| `hr-production` protection | ✓ Required reviewer CityFriends; `can_admins_bypass=false`; `main` only |
| `main` ruleset | ✓ deletion, non_fast_forward, pull_request |
| Workflow revision | ✓ `main` = `f449ba2`, workflow blob `6df22da`, as approved |
| Prior runs | Gate test 48414233078 was rejected (`failure`). No run is in progress. |
| Switches | ✓ `HR_NOTION_SYNC_ENABLED=false`, `HR_APPROVAL_ACTIONS_ENABLED=false` (23:11 UTC) |
| `fftc-hr` | `90f9f811` on `f449ba2`, healthy |
| Migration state | ✓ PRE_021 (23:11 UTC) |
| SEC-001 | Final revocation verification still pending. The Management API check returned HTTP 401 (CLI login not authorized for this call). This does not block the dry run. |

### Dry Run Attempt 1: Run 48428167566 (2026-12-09 23:14 UTC): FAILED SAFELY, credential

| Step | Result |
|------|--------|
| Dispatch ref, approved commit `91ec6fca`, checksum `f59d6717`, workflow `f449ba2` | ✓ |
| Supabase root CA install + fingerprint | ✓ |
| Project reference (username `postgres.vzrlnshdxrupukzhfllf`) | ✓ exact match |
| Connection | ✗ `FATAL: password authentication failed for user "postgres"` from `aws-1-us-west-2.pooler.supabase.com:5432`. The server returned this **after** the TLS handshake, so verify-full TLS with the pinned CA worked. The step's message "TLS certificate verification failed" is a mislabel: the workflow uses that text for any psql failure. |
| Preflight / migration | Skipped. **No query ran, no database change.** |

Cause: the password in `HR_PRODUCTION_DATABASE_URL` is wrong. Possible reasons: a `[YOUR-PASSWORD]` placeholder was left in, special characters are not URL-encoded, or the database password is not the current one. Fix: handover § 2. Workflow message cleanup is deferred; it would need a new approved workflow revision.

### PR #20 Merge Evidence (2026-12-09)

| Check | Result |
|-------|--------|
| Authorization | Owner, 2026-12-09 (narrow CI exception) |
| Merge | `f449ba2` at 21:51:44 UTC, `--match-head-commit 3e345ba` (the reviewed head). `main` tree equals the PR head tree. |
| Approved workflow revision | `main` @ `f449ba28934f8c253d97e0e4877f66d7321c3940`, workflow blob `6df22da6f3a6add99597c442d95639c9ddea7c14` |
| Migration identity | `91ec6fca…e0f08e8` / `f59d6717…f72c` unchanged |
| `main` vs deployed app | `git diff f0818c4 f449ba2` touches only `.github/workflows/hr-production-migration.yml` |
| Railway after merge | `fftc-hr` `bea1f741` (`f0818c4`) and `ai-bd-team` `9c137ded` (`a9148bd`) both unchanged. Checked at 21:51:31 (pre-merge), 21:52:58, 21:55:20, 21:57:19, 22:01:08 and **22:02:17 UTC (10.5 min after the merge)**: no new deployment on either service. |

### FIND-01 Configuration (2026-12-09, owner-authorized)

Pre-change settings were snapshotted for rollback before any change was made.

| Control | Setting applied | API verification |
|---------|-----------------|------------------|
| Ruleset `protect-main` (id 29144228) on `refs/heads/main` | Restrict deletion; block force push; pull request required (0 approvals); **no bypass actors** | `rules/branches/main` returns `deletion`, `non_fast_forward`, `pull_request(approvals=0)`. `current_user_can_bypass: never`. |
| Actions token | `default_workflow_permissions=read`; `can_approve_pull_request_reviews=false` | Confirmed. Dependencies checked first: no workflow writes or uses `GITHUB_TOKEN` (`checkout`, `setup-node` and `upload-artifact` only), and there are no webhooks or Dependabot config. |
| `hr-production` | Required reviewer **CityFriends**; `can_admins_bypass=false`; branch policy `main` only | Rules `branch_policy` and `required_reviewers`; `can_admins_bypass:false`; policies `["main/branch"]`; **0 secrets** |
| Gate test | `dry_run=true` dispatched from `main` (`f449ba2`), with no secret present | [Run 48414233078](https://github.com/CityFriends/ai-bd-team/actions/runs/48414233078): status `waiting` on `hr-production`, **0 steps executed**, reviewer CityFriends. **The owner must reject it.** |

**How privileged workflow changes reach owner review.** The repository has one GitHub identity (CityFriends, the sole collaborator), so required PR approvals cannot add a second reviewer. A sole maintainer cannot approve their own PR. The trusted review therefore happens at execution:

- No change reaches `main` except through a PR. Force pushes and deletions are blocked, with no bypass.
- No run receives `HR_PRODUCTION_DATABASE_URL` unless the owner approves that run in `hr-production`. Admin bypass is off.
- Before approving, the owner checks that the run's commit is the approved revision above, or that `git diff f449ba2 <run-sha> -- .github/workflows/hr-production-migration.yml` is empty.

**Residual risk (owner action recommended):**
- The CityFriends credential can approve the environment. Any session holding it, including Claude Code sessions using the owner's `gh` login (`current_user_can_approve: true` on the gate test), could technically approve.
- Governance rule recorded: **Claude never approves or rejects `hr-production` deployments.**
- To enforce this technically, give agent sessions a fine-grained token with no *Administration*, *Environments*, *Deployments* or *Actions* write access, or add a second human reviewer and enable *Prevent self-review*.

### Release Candidate (2026-12-09)

| Field | Value |
|-------|-------|
| Release commit | `6cf52b8f321f7b197dd1b7c998890372ba61b7cb` (branch `dev/c8x-107bt-a-qa3-version-preservation`) |
| `src/` tree | `1f64908db7eb3fb77257c79778bb8ec5b1a80915`. Later doc-only commits leave it unchanged. |
| Diff | [main...6cf52b8](https://github.com/CityFriends/ai-bd-team/compare/main...6cf52b8f321f7b197dd1b7c998890372ba61b7cb): 37 files, 14 under `src/` (+4,819/−85) |
| Migration 021 | `src/hr/migrations/021_ai_retrieval_version_integrity.sql` SHA256 `f59d6717…f72c` (unchanged, approved) |
| Migration 022 | `src/hr/migrations/022_preserve_future_approvals.sql` SHA256 `6dd7cbef…324e`; rollback `scripts/022-rollback.sql` |
| DB CI (021 → 022) | ✓ [Run 48385247865](https://github.com/CityFriends/ai-bd-team/actions/runs/48385247865): 001–020 → 021 (integration, both concurrency orders, rollback, reapply, mid-migration failure) → 022 stages 1–7 below |
| 022 stages | 1 defect reproduced on 021 · 2 injected failure leaves 021 definition and ACL byte-identical · 3 applied, ACL/SECURITY DEFINER/search_path identical · 4 permissions + future policy (P1–P3, F1–F4) · 5 idempotent · 6 rollback restores 021 exactly · 7 021 integration tests pass on 022 |
| App-level failure recovery | RISK-02 `stagePageVersion`: 11 tests. They cover no hash advance on insert failure or partial write, repair of a partial unapproved version, refusal to modify a partial approved version, and fail-closed on page update and count errors. Coverage pipeline: stops at first failure, refuses when the lease is held. RISK-01 tripwire. |
| HR regression | ✓ 41 files, **1,309 passed**, 18 skipped (clean worktree of `6cf52b8`, untracked local files excluded). `tsc --noEmit` clean. ESLint on the 14 changed `src` files: 0 errors. |
| Full suite | 3,011 passed, 5 failed. The 5 failures (provider-boundary ×2, rls-security ×2, maya pursuit-recommendation ×1) are **identical on `main`**. They are pre-existing and not HR. |
| Not in release | Untracked local files `src/hr/notion-deep-extract.ts` and 5 untracked tests are excluded. They are unreviewed. |
| FIND-05 classification | `b479829`: manifest data and acceptance test only (`src/` +14/−2). `src/` tree `6246d436`. HR regression in a clean worktree: 41 files, **1,310 passed**, 18 skipped. `tsc` clean. |
| Untracked extraction module | **Not required.** `src/hr/notion-deep-extract.ts` (C8X-107BH) is imported only by untracked legacy scripts (`publish-batch-a.ts`, `publish-healthcare-benefits.ts`, `stage-future-pto-v2.ts`). The release pipeline uses the tracked `fetchPageBlocks`, which recurses through toggles, callouts and columns, paginates, and extracts tables as Markdown. The difference: the tracked fetcher stops at nesting depth 5 without an error. That is covered by the owner's character-count check on individual pages (queue § 2). |
| Extraction completeness | `0a622ea`. `fetchPageBlocks` reports truncated subtrees, failed tables, non-text blocks and the deepest level visited. Non-200 Notion responses now throw. The coverage pipeline requests depth 100 and fails a page closed (`INCOMPLETE_EXTRACTION`, never staged) on any omission. Routine sync is unchanged (depth 5). 12 new tests, including a 12-level nesting extraction. HR regression: 42 files, **1,322 passed**. Full suite: only the 5 known failures. `src/` tree `74c256b2`. |
| Status | IMPLEMENTATION_COMPLETE + CI_VERIFIED. **Not merged, not applied, not deployed.** |

**Ordering constraint:** do not merge the release to `main` before the SEC-001 rotation is complete. The rotation redeploys `fftc-hr`. As long as `main` app code equals the deployed `f0818c4`, that redeploy cannot ship unreviewed code, whichever commit Railway builds.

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

**Status:** ◐ PR #19 MERGED. Migration 021 not applied. Pending dry-run prerequisites.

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
| Migration checkout pinned to approved SHA | ✓ PR #19 `5de1f68` | 2026-12-07 |
| Railway autodeploy disabled (owner-confirmed, both services) | ✓ | 2026-12-07 |
| Workflow-only PR merge (one-time CI exception, owner-authorized) | ✓ `acd1b64` | 2026-12-07 |
| No Railway deployment after merge (verified 14 min post-merge) | ✓ | 2026-12-07 |
| `hr-production` restricted to `main` (custom branch policy) | ✓ | 2026-12-07 |
| **`hr-production` required reviewers (owner)** | **MISSING**: environment has none | — |
| **PR #20: Supabase root CA for `verify-full` TLS** | DRAFT, needs review and merge authorization | — |
| **`HR_PRODUCTION_DATABASE_URL` environment secret (owner)** | PENDING | — |
| **Production dry-run authorization** | PENDING | — |
| Production migration authorization | PENDING | — |

### Workflow-Only PR

| Field | Value |
|-------|-------|
| PR | https://github.com/CityFriends/ai-bd-team/pull/19 |
| Branch | `workflow/hr-production-migration-021` |
| Head | `5de1f68` (pin to approved SHA, 2026-12-07) |
| Changed file | `.github/workflows/hr-production-migration.yml` |
| Railway impact | **A merge to `main` triggers autodeploy** unless it is disabled first. See the runbook in the verification plan, § Final Migration Preparation 2. |

**CI Note:** PR CI failures are pre-existing lint/format issues on `main`, unrelated to the workflow. Run 47925385458 matches `main` run 46058917829 (54 errors, 164 files with format issues). actionlint passes.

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
| RISK-01 | Batch approval (`hr_approve_knowledge_page`) revokes ALL non-revoked approvals for a page, including scheduled future policy approvals | Medium | **MITIGATED (application, 2026-12-07):** `src/hr/knowledge/coverage-approval.ts` preflight blocks pages with future approvals, plus a post-approval tripwire (13 tests). **RESOLUTION PREPARED:** migration 022 (`022_preserve_future_approvals.sql`, SHA256 `6dd7cbef…324e`) verified on a local Postgres: 021 reproduces the defect, 022 fixes it, rollback restores it, re-apply passes. **Not applied.** | 022 applied (authorization) |
| RISK-02 | Multi-RPC sync workflow not proven safe against partial chunk insertion failures and concurrent sync operations | Medium | **Defect confirmed in code:** chunk upserts were unchecked and the page hash advanced anyway, leaving permanently partial versions. **MITIGATED (application, 2026-12-07, not deployed):** `stagePageVersion` does a single bulk upsert, checks every error, verifies chunk count before advancing the hash, and repairs partial unapproved versions. The coverage pipeline holds the `hr_wiki_sync` lease and works one page at a time (11 + 7 tests). Residual: cross-statement DB atomicity needs a staging RPC (future migration). | `HR_NOTION_SYNC_ENABLED` stays off; coverage extraction only through the leased pipeline |

**Operational Restrictions (until RISK-01/RISK-02 are fully resolved; the mitigations apply only to the coverage pipeline):**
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
4a. ~~Pin migration checkout to approved commit SHA~~ ✓ `5de1f68` (2026-12-07)
4b. ~~Owner: disable Railway autodeploy on `fftc-hr` and `ai-bd-team`~~ ✓ owner-confirmed (2026-12-07)
5. ~~Merge workflow-only PR #19~~ ✓ `acd1b64` (2026-12-07). No Railway deployment (verified).
5a. ~~Restrict `hr-production` to `main`~~ ✓ (2026-12-07)
5b. **Owner: add required reviewers to `hr-production`.** None are configured.
5c. **Review and merge PR #20** (Supabase root CA). Without it the dry run fails at TLS verification (fails safe).
6. **Owner: add the `HR_PRODUCTION_DATABASE_URL` environment secret** (verification plan § Dry-Run Instructions)
7. **Authorize production dry-run** (dispatch from **main**, `dry_run=true`). Run `scripts/021-migration-state.sql` first and expect `PRE_021`.
8. Review dry-run output and confirm production state
9. Authorize production migration (`dry_run=false`, `confirm_migration_021=EXECUTE-021`)
10. Post-migration verification (`scripts/021-migration-state.sql` → `APPLIED`, then `scripts/021-post-migration-verification.sql`)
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

**Status:** ◐ PREPARED. Manifest and acceptance tests are ready. Execution is blocked by Phase 5 and authorization.
**Scope:** **Full knowledge coverage (all 38 pages) is MANDATORY MVP SCOPE** (project owner, 2026-12-07). Employee rollout must not proceed until every page is `ACCEPTED`.

### Processing Manifest

Authoritative: [`docs/HR-MVP-Coverage-Manifest.md`](HR-MVP-Coverage-Manifest.md), generated from [`src/hr/knowledge/coverage-manifest.ts`](../src/hr/knowledge/coverage-manifest.ts). Each page belongs to exactly one group:

| Order | Group | Pages | Characters | Approval | Status |
|-------|-------|-------|------------|----------|--------|
| 1 | BATCH_A, routine (C8X-107BL) | 17 | 7,618 | 15 batch + 2 individual | Prepared |
| 2 | BATCH_B, operational | 11 | 27,033 | batch with sampling | Prepared |
| 3 | BATCH_C, leave | 2 | 2,615 | batch | Prepared |
| 4 | INDIVIDUAL, high-impact (incl. Healthcare, C8X-107BM) | 5 | 55,793 | individual | Prepared |
| 5 | SENSITIVE_REVIEW | 3 | 5,266 | individual | Prepared |

**Total:** 38 pages, 98,325 characters. Earlier figures here (Batch B 29,033; Batch C 4 pages/14,062; Individual 38,838) double-counted overlapping pages or had arithmetic errors. The reconciliation is in the manifest § 1.

### Acceptance Tests

| Layer | File | Result (2026-12-07) |
|-------|------|---------------------|
| Manifest integrity and offline retrieval routing (CI) | `src/hr/__tests__/coverage-acceptance.test.ts` | ✓ 52/52: **38 of 38 pages route correctly** after the GAP-01 fix |
| GAP-01 regression (singular/plural, wrong-page routing) | `src/hr/__tests__/gap-01-travel-emergency.test.ts` | ✓ 11/11 |
| Pipeline: extraction, review, approval units | `src/hr/__tests__/coverage-pipeline.test.ts` | ✓ 7/7 |
| Per-page publication status (read-only SQL) | `scripts/coverage-publication-status.sql` | Not run (owner) |
| Live retrieval (production, gated) | `scripts/coverage-acceptance-live.ts` | Not run (needs authorization) |

**GAP-01: FIX IMPLEMENTED, not deployed.** Root cause: (1) `%emergency%` does not match "Emergencies"; (2) every travel question was expanded with the synonym "travel policy", which gave the Travel Policy page the top title bonus (this would misroute in production too, not only in the synthetic test). Fix: a 2-entry targeted change in `HR_SYNONYMS` (`src/hr/llm/keyword-extractor.ts`) that adds the singular/plural bridge and suppresses the "travel policy" expansion only when the question mentions emergencies. No other ranking changes. Ordinary travel and emergency-communication questions still route as before.

### Coverage Pipeline (prepared, not executed)

`scripts/coverage-pipeline.ts` (logic in `src/hr/knowledge/coverage-pipeline.ts`): `resolve` → `extract` (dry-run by default; `--execute` needs `HR_COVERAGE_EXTRACT_AUTHORIZED=C8X-107BK:<GROUP>` and migration 021 `APPLIED`, and holds the sync lease) → `review` (packet with digest, sensitive-term flags, future approvals) → `approve` (needs `HR_COVERAGE_APPROVAL_AUTHORIZED=C8X-107BK:<GROUP>` and the reviewed digest; batch only for routine pages without future approvals; sensitive and flagged pages go one at a time). Indexing happens on write. Validation: `coverage-publication-status.sql` and `coverage-acceptance-live.ts`. Approval does not grant employee access.

### Execution Constraints

- No production synchronization or approval until authorized.
- No unrestricted concurrent production sync until RISK-01 and RISK-02 are resolved. Extract one page at a time.
- Migration 021 must be `APPLIED` before any re-extraction.
- RISK-01 gate: exclude pages with `future_approvals > 0` from batch approval.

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

**Status:** CONTAINED (app removed, verified 2026-12-07). DEF-001 fix prepared. Confidentiality assessment OPEN.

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
| Remove FFTC from HR channel | ✓ owner-confirmed | 2026-12-07 |
| Containment check 1: app not in channel | ✓ `#hr-leadership` (`C098Y803YVC`) members: 2 people + Notion bot, **no FFTC** | 2026-12-07 |
| Containment check 2: BD logs | ✓ consistent, not conclusive: 0 lines reference `C098Y803YVC` (12-06 21:05Z → 12-07 22:04Z), but the BD service logs no channel IDs or message events at all | 2026-12-07 |
| Containment check 3: BD records | ✓ 0 rows, **but not evidential**: BD persistence (`agent_thread_participation`, `agent_memory`, `agent_handoffs`) has written nothing since **2026-04-10** (confirmed same Supabase project as Railway) | 2026-12-07 |
| DEF-001 fail-closed fix | PREPARED: branch `dev/def-001-app-mention-fail-closed` @ `7872865`, 8/8 tests; **not merged or deployed** | 2026-12-07 |
| DEF-002: `message` handler lacks channel isolation (bot mentions, active-thread replies) | OPEN: found while preparing DEF-001, not fixed | 2026-12-07 |
| Unauthorized HR content processing assessment | **OPEN**. Evidence so far: no HR-channel content persisted in BD tables (persistence inactive since April). Not established: what was processed or sent to the LLM provider around 2026-12-01 (BD logs retain only about 25 hours). | — |
| Add SLACK_CHANNEL_ID to Railway | PENDING | — |
| BD Supabase audit | PENDING | — |
| Code fix authorized | PENDING | — |
| Fix implemented | PENDING | — |
| Regression tests pass | PENDING | — |

**Containment Verification (after the owner removes FFTC from the HR leadership channel):**

DEF-001 and its fail-closed fix (above) are retained unchanged. Containment is verified only when all three checks pass. Record the removal timestamp (UTC) first.

| # | Check | How | Pass condition |
|---|-------|-----|----------------|
| 1 | App removed | Slack → HR leadership channel → channel name → **Integrations** → Apps | FFTC Assistant not listed |
| 2 | No new BD processing | Railway `ai-bd-team` service logs after the removal timestamp (`railway logs --service ai-bd-team`, read-only), filtered for the HR channel ID | No events from the HR channel ID |
| 3 | No new BD records | Read-only query on the BD Supabase project: `SELECT agent, thread_ts, last_response_at FROM agent_thread_participation WHERE channel_id = '<HR_CHANNEL_ID>' ORDER BY last_response_at DESC;` | No `last_response_at` after the removal timestamp |

**Unauthorized HR content processing assessment remains OPEN.** Nothing concludes yet whether HR content was processed or stored. Evidence needed: the full result set of check 3 across the whole period, matching `agent_memory`/`agent_handoffs` rows by `thread_ts`, and LLM call volume from BD logs over the exposure window. No deletion until authorized.

---

## Security Findings

### SEC-001: Plaintext production HR `service_role` key in local scripts (2026-12-07)

| Field | Value |
|-------|-------|
| Severity | High (production service_role credential, valid until 2036-10-22) |
| Credential | HR Supabase `vzrlnshdxrupukzhfllf`, role `service_role`, fingerprint `sha256:45efb44a6d36` (the key itself is never recorded) |
| Affected files | 7 untracked scripts: `check-v3-exists.ts`, `debug-v3-error.ts`, `final-verification-018.ts`, `test-live-retrieval.ts`, `test-retrieval-018.ts`, `test-v2-fallback.ts`, `verify-migration-018.ts` |
| Remediation | ✓ Hardcoded credential and URL replaced with `HR_SUPABASE_SERVICE_KEY` / `HR_SUPABASE_URL` (fail closed if unset), 2026-12-07. Files stay untracked and uncommitted. |
| Never committed | ✓ No commit, stash, or reflog entry on any branch contains it (`git grep` across `rev-list --all --reflog`) |
| GitHub | ✓ Not present. 7 unreachable local blobs (one per script) hold the key; all 7 return 404 from the GitHub blob API (a known pushed blob returns 200 as a control). PR and issue text: 0 matches. |
| Local git object store | ⚠ The 7 unreachable blobs remain in `.git`. They were not pruned because the repo also holds 145 unreachable commits (possible lost work). Rotation makes them harmless. |
| Shell history | ✓ 0 matches (zsh, bash) |
| Claude Code transcripts | ⚠ **6 local transcripts contain the key, including this session.** The key was displayed twice in this session's tool output (a full-file read on 2026-12-07 and a failed edit verification), so it was **sent to the model API as conversation content**. |
| Railway / CI logs | Not applicable. The scripts were local-only and never ran in CI or Railway. |
| Rotation | **PLAN PREPARED. Not rotated** (needs authorization). See the handover § SEC-001 rotation plan. |

**Recommendation:** rotate. The key has existed outside its intended storage (local transcripts, model API context).

## Issue Register

| ID | Type | Status | Location |
|----|------|--------|----------|
| SEC-001 | Security | REMEDIATED — FINAL REVOCATION VERIFICATION PENDING (replacement verified; legacy disabled, owner-attested; 0 dependencies). Non-blocking for 021. | § SEC-001 Verification |
| INC-001 | Incident | Contained; confidentiality assessment OPEN | § Incidents |
| DEF-001 | Defect (BD) | Fix prepared on branch, needs authorization | § Incidents |
| DEF-002 | Defect (BD) | Fix prepared: `dev/def-002-message-channel-isolation` @ `8baef6c` (14 tests); not merged or deployed | § Incidents |
| DEF-003 | Defect (BD) | No channel isolation on slash commands (`src/live/slash-commands.ts`), reaction listeners (`feedback-listener.ts`) or button actions (`button-handlers.ts`). Open; no change authorized. | § Incidents |
| GAP-01 | Retrieval defect | Fixed in code (`dev/c8x-107bt-a-qa3-version-preservation`), not deployed | Phase 7 |
| RISK-01 | Residual risk | Mitigated (application); migration 022 prepared and locally verified | Phase 5 |
| RISK-02 | Residual risk | Mitigated (application); DB staging RPC is future work | Phase 5 |
| FIND-01 | Governance | ✓ Configured 2026-12-09: ruleset `protect-main`, read-only token, `hr-production` reviewer and no admin bypass. Residual risk: single identity (see § FIND-01 Configuration). | § FIND-01 Configuration |
| FIND-02 | Governance | ✓ Required reviewer CityFriends; admin bypass off (2026-12-09) | § FIND-01 Configuration |
| FIND-03 | Workflow | ✓ Resolved: PR #20 merged `f449ba2` | § PR #20 Merge Evidence |
| FIND-04 | BD defect | BD persistence inactive since 2026-04-10 | § Incidents |
| FIND-05 | Coverage | ✓ Resolved: owner decided 26/12; Military Duty and Unpaid Leave are now individual (`b479829`) | Approval queue § 0 |

---

## PR #19 Merge Gate Evidence

### Railway Deployment Trigger

**CORRECTED 2026-12-07.** The earlier statement "No automatic deployment trigger from workflow file merge" was **wrong**. Railway autodeploys a GitHub-linked service on every push to its connected branch, whatever files changed, unless Watch Paths exclude them. A PR #19 merge is a push to `main`.

| Railway service | Config | Active commit | Risk on merge if autodeploy is on |
|-----------------|--------|---------------|-----------------------------------|
| `fftc-hr` | `railway-hr.json` | `f0818c4` (= `main` HEAD) | Rebuild and restart with identical app code: an unauthorized deployment |
| `ai-bd-team` | `railway.json` | `a9148bd` (2026-10-26) | Would deploy 54 unreviewed BD commits. Autodeploy appears to be off (it skipped all 54) but this is **unconfirmed**. |

`fftc-hr` deployed `f0818c4` even though CI failed on that commit, so Wait for CI is not a safeguard. **Owner action before merge:** the dashboard steps in [verification plan § Final Migration Preparation 2](C8X-107BT-A-QA3-Database-Verification-Plan.md#2-railway-prevent-an-unintended-deployment-when-pr-19-merges).

### PR CI Failure Comparison

| Branch | Run | format-check | build (20.x) |
|--------|-----|--------------|--------------|
| PR #19 | 46755588706 | ✗ Check formatting | ✗ Lint |
| main | 46058917829 | ✗ Check formatting | ✗ Lint |

**Conclusion:** PR #19 CI failures are identical to main branch failures. Pre-existing lint/format issues, not workflow-related.

### Immutable Migration Checkout

**UPDATED 2026-12-07.** The checkout is pinned to the full approved commit, not `github.sha`:

```yaml
env:
  APPROVED_COMMIT_SHA: "91ec6fca9166059b43d9e5b8563c1d9eee0f08e8"
  EXPECTED_CHECKSUM: "f59d6717c27470cd56716f778542e5f57de8317197119965fc65b1bae236f72c"
...
- uses: actions/checkout@v4
  with:
    ref: ${{ env.APPROVED_COMMIT_SHA }}
    persist-credentials: false
- name: Verify checked-out commit   # HEAD must equal APPROVED_COMMIT_SHA
```

Dispatch from `main` is enforced. The commit `91ec6fc` must stay reachable: do not delete or force-push `dev/c8x-107bt-a-qa3-version-preservation` before migration 021 completes.

### Migration Tracking Verification

There is no migration history table. A single read-only query, [`scripts/021-migration-state.sql`](../scripts/021-migration-state.sql), returns `migration_021_state` = `PRE_021` / `APPLIED` / `PARTIAL_OR_UNKNOWN` plus function fingerprints. The full SQL is in the verification plan § Final Migration Preparation 3.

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
| 7. Content extraction (38 pages, sequential, one page at a time) | Migration 021 `APPLIED` + authorization | ~1.5 hrs (38 × ~2 min) | — | Automated |
| 8. Batch A+B+C approval (26 batch pages, RISK-01 gate) | Extraction complete | — | 2-4 hrs | HR Team |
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
| Content extraction | Automated | ~1.5 hrs total | **No.** Sequential until RISK-01/RISK-02 are resolved |
| Chunk generation | Automated | Included above | Yes |
| Hash computation | Automated | Included above | Yes |
| Batch A approval (15 routine + 2 flagged individually) | Human approval | 1-2 hrs | Yes |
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
1. Run extraction for all 38 pages one at a time (automated, ~2 min each; no concurrent sync, RISK-02)
2. Stage extracted content with new hashes
3. Approve Batch A (15 pages) in a single call after the RISK-01 gate (`future_approvals = 0`)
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
| 2026-12-09 | Claude Code | Dry run attempt 1 (48428167566) failed at DB password authentication. TLS, project ref and identity checks passed; no queries ran. Secret correction steps recorded. |
| 2026-12-09 | Claude Code | Pre-021 production baseline recorded (90/41/1/15/33; 57 approved versions; 114/114 chunks; digests `096a9b55…`, `50871038…`; backup 13:13 UTC). Dry-run readiness verified (23:11 UTC). SEC-001 Management API check returned 401, so verification stays pending. |
| 2026-12-09 | Claude Code | SEC-001 recorded as REMEDIATED — FINAL REVOCATION VERIFICATION PENDING; Management-API legacy-status script and clipboard reject test added; confirmed independent of the 021 dry run |
| 2026-12-09 | Claude Code | SEC-001 remediated (replacement key live on `90f9f811`/`f449ba2`, app code identical to `f0818c4`; legacy disabled; 0 dependencies). Production read-only checks: PRE_021; approvals baseline 90/41/1/15/33 matches 2026-12-01 (digest `096a9b55…`) |
| 2026-12-09 | Claude Code | SEC-001 verification FAILED (exposed key still live and accepted); gate test rejected by owner; owner source review of the 12 individual pages recorded (not approval); extraction completeness made fail-closed (`0a622ea`); production baseline SQL added; dry-run owner steps finalized |
| 2026-12-09 | Claude Code | PR #20 merged (`f449ba2`), no Railway deployment; FIND-01 protection configured and API-verified, gate test run 48414233078 waiting for review; FIND-05 resolved (26/12, `b479829`); SEC-001 rotation authorized, dependency SQL added; deep-extract module confirmed not required; DEF-003 recorded |
| 2026-12-09 | Claude Code | PR #20 verified (cert = Supabase published root, fail-closed, identity unchanged, CI failures identical to main); FIND-01 re-verified and extended; SEC-001 coordinated rotation procedure finalized; migration 022 CI stage added (run 48385247865, 7/7); release candidate `6cf52b8`; owner approval queue prepared; FIND-05 (26/12 vs 28/10) recorded; DEF-002 BD branch prepared |
| 2026-12-07 | Claude Code | PR #19 merged (`acd1b64`, owner-authorized CI exception) with no Railway deployment; `hr-production` restricted to main; PR #20 TLS CA drafted; SEC-001 registered and scripts remediated; GAP-01 fixed; RISK-01/RISK-02 mitigated in application code, migration 022 prepared and locally verified; coverage pipeline built; INC-001 containment verified; DEF-001 fix prepared |
| 2026-12-07 | Claude Code | Final migration preparation: workflow pinned to approved SHA (PR #19 `5de1f68`), Railway autodeploy claim corrected plus dashboard runbook, single migration-021 state query, 38-page manifest and acceptance tests, full coverage recorded as mandatory MVP scope, GAP-01 recorded, INC-001 containment verification defined |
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
