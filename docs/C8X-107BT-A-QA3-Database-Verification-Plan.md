# C8X-107BT-A-QA3 Database Verification Execution Plan

**Date:** 2026-11-29 (updated 2026-12-07)
**Status:** PR #19 MERGED (`acd1b64`, 2026-12-07). Migration 021 NOT applied. Pending dry-run prerequisites (see [Post-Merge Status and Dry-Run Instructions](#post-merge-status-and-dry-run-instructions-2026-12-07)).
**Milestone:** C8X-107BT-A-QA3 (AI Retrieval Version Integrity Fix)

> **2026-12-07 update:** The migration checkout is now pinned to the full approved commit SHA, and dispatch from `main` is enforced (PR #19 commit `5de1f68`). The sections on input validation and feature-branch dispatch are superseded. See [Final Migration Preparation (2026-12-07)](#final-migration-preparation-2026-12-07).

---

## Summary

Migration 021 production execution failed on 2026-11-28 via Supabase SQL Editor. Root cause unresolved (see Evidence Gaps). Execution strategy revised to use psql-based GitHub Actions workflow with protected production environment.

**CI verification passed:** Run 46291528233 (2026-11-29)

**Production environment verified (2026-12-01):**
- GitHub `hr-production` environment created
- Required reviewers protection enabled
- `hr_delete_unapproved_chunks` does NOT exist (expected pre-021 state)
- Approval baseline reconciled: 90 total (41 active, 1 future, 15 expired, 33 revoked)
- Non-revoked approvals with matching chunks: 57/57 (0 orphaned)
- Function permissions: PASS

---

## Production Failure Analysis (2026-11-28)

**Error:** `ERROR 42883: function "hr_delete_unapproved_chunks(UUID, TEXT)" does not exist`
**Location:** Line 536 (REVOKE statement) in `scripts/021-production-migration.sql`

### Observed Facts

1. The CREATE FUNCTION statement at lines 480-533 did not create the function
2. The subsequent REVOKE statement failed with ERROR 42883
3. CI tests using the same v1 script passed
4. CI uses `psql -v ON_ERROR_STOP=1`
5. Production used Supabase SQL Editor (web interface)

### Root Cause

**UNRESOLVED.** The following hypotheses remain unconfirmed:

- Supabase SQL Editor may handle transactions differently than psql
- Explicit `BEGIN;` may conflict with implicit transaction management
- `SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;` may have failed or behaved unexpectedly
- The CREATE FUNCTION may have been silently rolled back while subsequent statements executed

### Evidence Gaps

1. No production error logs showing exact failure point
2. No confirmation of Supabase SQL Editor transaction behavior
3. No reproduction of the exact failure in a controlled environment

**The root cause cannot be determined without additional evidence.**

---

## Workflow Security Verification

### Workflow Location

**Tested Commit:** `91ec6fc`
**Direct Link:** https://github.com/CityFriends/ai-bd-team/blob/91ec6fca9166059b43d9e5b8563c1d9eee0f08e8/.github/workflows/hr-production-migration.yml

### Immutable Commit Execution

**SUPERSEDED 2026-12-07.** The workflow previously used `ref: ${{ github.sha }}`, which checks out whatever commit was dispatched. It now checks out the hardcoded approved commit `91ec6fca9166059b43d9e5b8563c1d9eee0f08e8`, checks that `git rev-parse HEAD` equals it, and then checks the SHA256. See [Final Migration Preparation](#final-migration-preparation-2026-12-07).

### Input Validation and Injection Prevention

**SUPERSEDED.** The free-text `migration_file`, `expected_checksum`, and `migration_number` inputs have been removed. The migration identity (commit SHA, file path, checksum, project ref) is hardcoded in the workflow `env`. The only inputs left are `dry_run` (boolean) and `confirm_migration_021`. The second is passed through an environment variable and compared to the literal `EXECUTE-021`; it is never put into a shell command.

### Production Credential Scoping

**CONFIRMED.** The secret `HR_PRODUCTION_DATABASE_URL` is defined at the environment level (`hr-production`), not the repository level. It is inaccessible to:

- Workflows that do not declare `environment: hr-production`
- Workflows running on other branches (unless they also specify this environment)
- Pull request workflows from forks (GitHub security boundary)

### Environment Approval Requirement

**CONFIRMED.** Line 42 specifies `environment: hr-production`. With "Required reviewers" enabled:

1. The job will pause before executing any step
2. A configured reviewer must approve via GitHub UI
3. Secrets are not accessible until after approval
4. The approval is logged with reviewer identity and timestamp

### Database Connection Encryption

**CONFIRMED.** The workflow includes SSL verification:

```sql
SELECT
  CASE WHEN ssl THEN '✓ SSL connection active' ELSE '✗ SSL NOT ACTIVE' END as ssl_status,
  current_database() as database_name
FROM pg_stat_ssl WHERE pid = pg_backend_pid();
```

This check runs during preflight verification and will fail the workflow if SSL is not active.

Additionally, Supabase pooler connections (`pooler.supabase.com`) require SSL by default.

### Target Database Identity Validation

**CONFIRMED.** The preflight verification checks for HR-specific schema elements:

- `hr_retrieve_knowledge_v3` function exists
- `hr_policy_date` function exists
- `hr_knowledge_chunks.page_content_hash` column exists

These checks validate the connection targets the correct HR project database.

### Concurrent Migration Prevention

**CONFIRMED.** Lines 45-47 specify:

```yaml
concurrency:
  group: hr-production-migration
  cancel-in-progress: false
```

This ensures:
- Only one migration job can run at a time
- New jobs queue rather than canceling running jobs
- No race conditions between concurrent migration attempts

### Log Credential Protection

**CONFIRMED.** GitHub Actions automatically masks secrets in logs. The `DATABASE_URL` environment variable:

- Is set via `env: DATABASE_URL: ${{ secrets.HR_PRODUCTION_DATABASE_URL }}`
- Is never echoed directly
- If it appears in error messages, GitHub will redact it

HR data (approval counts, function signatures) appears in logs but contains no PII—only aggregated counts and schema metadata.

### Workflow Dispatch

**SUPERSEDED 2026-12-07.** The workflow must be dispatched from `main`. The first step fails if `GITHUB_REF != refs/heads/main`. This ensures the reviewed workflow definition is the one that runs. With `workflow_dispatch`, GitHub runs the workflow file from whichever branch is selected, so a feature-branch dispatch would run an unreviewed copy. The migration SQL always comes from the pinned approved commit, whichever branch is dispatched.

---

## Dry-Run Verification

### What `dry_run=true` Does

When `dry_run=true` (default), the workflow:

1. **DOES execute:**
   - Input validation (migration_file pattern, checksum format)
   - Code checkout at immutable commit
   - Migration file existence check
   - SHA256 checksum verification
   - SSL connection verification
   - Read-only preflight verification:
     - Function existence checks
     - Column existence checks
     - Approval baseline query
     - Current function behavior detection

2. **DOES NOT execute:**
   - Baseline snapshot
   - Migration execution (`psql -f`)
   - Post-migration verification

### Database Changes

**NONE.** All preflight queries are SELECT statements in a DO block with no DML or DDL. The workflow does not persist any changes when `dry_run=true`.

### Expected Dry-Run Output

```
═══════════════════════════════════════════════════════════════
PREFLIGHT VERIFICATION (READ-ONLY)
═══════════════════════════════════════════════════════════════

 ssl_status                | database_name
---------------------------+---------------
 ✓ SSL connection active   | postgres

NOTICE:  PREFLIGHT VERIFICATION
NOTICE:  ═══════════════════════════════════════════════════════════════
NOTICE:  ✓ hr_retrieve_knowledge_v3 exists
NOTICE:  ✓ hr_policy_date exists
NOTICE:  ✓ hr_knowledge_chunks.page_content_hash exists
NOTICE:
NOTICE:  ✓ PREFLIGHT PASSED
NOTICE:  ═══════════════════════════════════════════════════════════════

 active_approvals | revoked_approvals | future_approvals
------------------+-------------------+------------------
               41 |                33 |                1

 retrieval_function_status
----------------------------
 BUG PRESENT: Page-level approval check

✓ Preflight verification complete

═══════════════════════════════════════════════════════════════
DRY RUN COMPLETE
═══════════════════════════════════════════════════════════════

Preflight verification passed.
No migration was executed.

To execute migration, re-run with dry_run=false
═══════════════════════════════════════════════════════════════
```

---

## Production Integrity Verification

**Note:** These queries must be executed by the project owner via Supabase SQL Editor or direct psql connection. Claude Code does not have production database credentials.

### 1. Function Definitions and Permissions

```sql
-- Function existence and behavior
SELECT
  p.proname as function_name,
  CASE
    WHEN p.proname = 'hr_retrieve_knowledge_v3' AND prosrc LIKE '%a.approved_content_hash = p.content_hash%'
    THEN 'BUG PRESENT: Uses page.content_hash'
    WHEN p.proname = 'hr_retrieve_knowledge_v3' AND prosrc LIKE '%a.approved_content_hash = c.page_content_hash%'
    THEN 'FIX APPLIED: Uses chunk.page_content_hash'
    ELSE 'CHECK MANUALLY'
  END as status,
  md5(prosrc) as function_hash
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname IN ('hr_retrieve_knowledge_v3', 'hr_approve_knowledge_page', 'hr_policy_date');

-- Function permissions
SELECT
  p.proname as function_name,
  has_function_privilege('service_role', p.oid, 'EXECUTE') as service_role,
  has_function_privilege('hr_reader', p.oid, 'EXECUTE') as hr_reader,
  has_function_privilege('anon', p.oid, 'EXECUTE') as anon,
  has_function_privilege('authenticated', p.oid, 'EXECUTE') as authenticated
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname IN ('hr_retrieve_knowledge_v3', 'hr_approve_knowledge_page', 'hr_delete_unapproved_chunks');

-- hr_delete_unapproved_chunks should NOT exist (created by 021)
SELECT
  CASE WHEN EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'hr_delete_unapproved_chunks')
  THEN '✗ EXISTS (unexpected pre-021)'
  ELSE '✓ NOT EXISTS (expected pre-021)'
  END as hr_delete_unapproved_chunks_status;
```

### 2. Approval Baseline

**Verified Production Baseline (2026-11-29):**
- Active approvals: 41
- Future approvals: 1
- Revoked approvals: 33
- Total approval records: 75

**Schema verified:** `hr_page_approvals` has 9 columns: `id`, `knowledge_page_id`, `approved_content_hash`, `approved_by`, `approved_at`, `revoked_at`, `revoked_by`, `valid_from`, `valid_until`

```sql
-- Approval counts
SELECT
  COUNT(*) FILTER (WHERE revoked_at IS NULL) as active_approvals,
  COUNT(*) FILTER (WHERE revoked_at IS NOT NULL) as revoked_approvals,
  COUNT(*) FILTER (WHERE valid_from > CURRENT_DATE AND revoked_at IS NULL) as future_approvals,
  COUNT(*) as total_approvals
FROM hr_page_approvals;

-- If counts differ from expected, investigate:
SELECT
  a.id,
  p.title,
  a.approved_content_hash,
  a.valid_from,
  a.valid_until,
  a.revoked_at,
  a.approved_at
FROM hr_page_approvals a
JOIN hr_knowledge_pages p ON p.id = a.knowledge_page_id
ORDER BY a.approved_at DESC
LIMIT 50;
```

### 3. Approved Content and Chunk Preservation

```sql
-- Verify approved chunks exist for each active approval
SELECT
  p.title,
  a.approved_content_hash,
  COUNT(c.id) as chunks_with_hash,
  CASE
    WHEN COUNT(c.id) > 0 THEN '✓ Chunks exist'
    ELSE '✗ ORPHANED APPROVAL'
  END as status
FROM hr_page_approvals a
JOIN hr_knowledge_pages p ON p.id = a.knowledge_page_id
LEFT JOIN hr_knowledge_chunks c ON c.page_id = a.knowledge_page_id
  AND c.page_content_hash = a.approved_content_hash
WHERE a.revoked_at IS NULL
GROUP BY p.title, a.approved_content_hash
ORDER BY status DESC, p.title;

-- Summary count
SELECT
  COUNT(*) FILTER (WHERE chunk_count > 0) as approvals_with_chunks,
  COUNT(*) FILTER (WHERE chunk_count = 0) as orphaned_approvals
FROM (
  SELECT a.id, COUNT(c.id) as chunk_count
  FROM hr_page_approvals a
  LEFT JOIN hr_knowledge_chunks c ON c.page_id = a.knowledge_page_id
    AND c.page_content_hash = a.approved_content_hash
  WHERE a.revoked_at IS NULL
  GROUP BY a.id
) sub;
```

### 4. Function Permissions

```sql
-- Function permissions (pre-021 state)
SELECT
  p.proname as function_name,
  has_function_privilege('service_role', p.oid, 'EXECUTE') as service_role,
  has_function_privilege('hr_reader', p.oid, 'EXECUTE') as hr_reader,
  has_function_privilege('anon', p.oid, 'EXECUTE') as anon
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname IN ('hr_retrieve_knowledge_v3', 'hr_approve_knowledge_page', 'hr_policy_date');
```

### 5. Migration Tracking

HR production has no migration history table, so the migration 021 state is worked out from the three function definitions it changes. Use the single read-only query in [`scripts/021-migration-state.sql`](../scripts/021-migration-state.sql), reproduced in [Final Migration Preparation § 3](#3-read-only-migration-tracking-query).

---

## CI Verification Results

**Run ID:** 46291528233
**URL:** https://github.com/CityFriends/ai-bd-team/actions/runs/46291528233
**Commit:** `91ec6fc`
**Status:** ✓ ALL TESTS PASSED

### Tests Executed

| Test | Result |
|------|--------|
| Migration 021 application | ✓ Checksum verified, applied successfully |
| Integration tests | ✓ All assertions passed |
| Concurrency (Sync-before-approval) | ✓ Correct behavior |
| Concurrency (Approval-before-sync) | ✓ Correct behavior |
| Same-hash sync preservation | ✓ Approved chunks preserved |
| Date-aware PTO retrieval | ✓ Correct date filtering |
| Rollback | ✓ Function restored to pre-021 state |
| Reapplication after rollback | ✓ All 3 functions exist |
| **Mid-migration failure rollback** | ✓ No partial state after failure |
| First-time installation | ✓ hr_delete_unapproved_chunks created by 021 |

---

## Migration Artifacts

| Artifact | Location | SHA256 |
|----------|----------|--------|
| Migration 021 | `src/hr/migrations/021_ai_retrieval_version_integrity.sql` | `f59d6717c27470cd56716f778542e5f57de8317197119965fc65b1bae236f72c` |
| Rollback | `scripts/021-rollback.sql` | — |
| Pre-verification | `scripts/021-pre-migration-verification.sql` | — |
| Post-verification | `scripts/021-post-migration-verification.sql` | — |
| Integration tests | `scripts/021-database-integration-test.sql` | — |
| CI workflow | `.github/workflows/hr-database-verification.yml` | — |
| Production workflow | `.github/workflows/hr-production-migration.yml` | — |

---

## Residual Risks

### RISK-01: Batch Approval Revokes Future Policies

**Description:** `hr_approve_knowledge_page` revokes ALL non-revoked approvals for a page, including scheduled future policy approvals.
**Mitigation:** Do NOT use batch approval on pages containing scheduled future policy versions. Use `hr_stage_future_policy` for date-aware workflows.
**Status:** OPERATIONAL ACTIVATION BLOCKER

### RISK-02: Multi-RPC Sync Workflow

**Description:** Multi-RPC sync workflow not proven safe against partial chunk insertion failures and concurrent sync operations.
**Mitigation:** Keep `HR_NOTION_SYNC_ENABLED=false`. CI tests verify individual RPC atomicity but not complete TypeScript workflow.
**Status:** OPERATIONAL ACTIVATION BLOCKER

---

## Authorization Gates

| Gate | Status | Date |
|------|--------|------|
| SQL review complete | ✓ | 2026-11-28 |
| Migration 021 authorized | ✓ | 2026-11-28 |
| Production execution (SQL Editor) | ✗ FAILED | 2026-11-28 |
| CI verification (revised workflow) | ✓ | 2026-11-29 |
| Production environment setup | ✓ | 2026-11-29 |
| Production baseline verification | ✓ | 2026-12-01 |
| Workflow pinned to approved SHA (PR #19 `5de1f68`) | ✓ | 2026-12-07 |
| Railway autodeploy disabled (owner-confirmed) | ✓ | 2026-12-07 |
| PR #19 merged (`acd1b64`, one-time CI exception) | ✓ | 2026-12-07 |
| No Railway deployment after merge | ✓ | 2026-12-07 |
| `hr-production` restricted to `main` | ✓ | 2026-12-07 |
| `hr-production` required reviewers | **MISSING** | — |
| PR #20 (Supabase root CA) merged | PENDING (draft) | — |
| `HR_PRODUCTION_DATABASE_URL` secret | PENDING | — |
| Production dry-run authorization | PENDING | — |
| Production migration authorization | PENDING | — |

---

## Project Owner Setup Instructions

### 1. Create GitHub Environment

1. Go to Repository Settings > Environments
2. Click "New environment"
3. Name: `hr-production`
4. Enable "Required reviewers" and add project owners
5. Click "Save protection rules"

### 2. Add Environment Secret

1. In the `hr-production` environment, click "Add secret"
2. Name: `HR_PRODUCTION_DATABASE_URL`
3. Value: Supabase connection string from Supabase Dashboard > Project Settings > Database > Connection string (URI)

Format:
```
postgresql://postgres.[project-ref]:[password]@aws-0-[region].pooler.supabase.com:5432/postgres
```

### 3. Pre-Execution Checklist

- [ ] Railway HR service: `HR_NOTION_SYNC_ENABLED` ≠ `'true'`
- [ ] Railway HR service: `HR_APPROVAL_ACTIONS_ENABLED` ≠ `'true'`
- [ ] Supabase: No active connections modifying HR tables
- [ ] Supabase: Latest backup confirmed in dashboard
- [ ] GitHub: `hr-production` environment created with required reviewers
- [ ] GitHub: `HR_PRODUCTION_DATABASE_URL` secret added

### 4. Execute Dry Run

1. Run [`scripts/021-migration-state.sql`](../scripts/021-migration-state.sql) and confirm `migration_021_state = PRE_021`.
2. Go to Actions > **HR Production Migration 021** > **Run workflow**.
3. Use workflow from: **Branch: main** (any other branch fails the first step).
4. Leave `dry_run` checked and `confirm_migration_021` empty.
5. Click **Run workflow** and approve the `hr-production` environment when prompted.
6. Confirm the log shows `✓ Approved commit checked out` with `91ec6fca9166059b43d9e5b8563c1d9eee0f08e8`, `✓ Checksum verified`, `✓ Project reference validated`, and `BUG PRESENT: Page-level approval check`.

---

## Final Migration Preparation (2026-12-07)

### 1. Migration SQL pinned to the approved commit

| Item | Value |
|------|-------|
| Approved commit (full SHA) | `91ec6fca9166059b43d9e5b8563c1d9eee0f08e8` |
| Approved SHA256 (retained) | `f59d6717c27470cd56716f778542e5f57de8317197119965fc65b1bae236f72c` |
| CI evidence for approved commit | Run [46291528233](https://github.com/CityFriends/ai-bd-team/actions/runs/46291528233) |
| Workflow change | PR #19 commit [`5de1f68`](https://github.com/CityFriends/ai-bd-team/commit/5de1f686fb09138252982bbe252ef1fa1bd191c8) |
| Reachability | The commit is on `origin/dev/c8x-107bt-a-qa3-version-preservation`. **Do not delete or force-push that branch** before migration 021 completes. A protected tag would make it permanent (needs authorization). |
| Checksum verified at commit | ✓ The GitHub API copy of the file at `91ec6fc` hashes to `f59d6717…f72c` (2026-12-07) |

Workflow controls added:

```yaml
env:
  APPROVED_COMMIT_SHA: "91ec6fca9166059b43d9e5b8563c1d9eee0f08e8"
steps:
  - name: Validate dispatch ref           # fails unless refs/heads/main
  - name: Checkout approved migration commit
    uses: actions/checkout@v4
    with:
      ref: ${{ env.APPROVED_COMMIT_SHA }}  # not github.sha
      persist-credentials: false
  - name: Verify checked-out commit       # git rev-parse HEAD == APPROVED_COMMIT_SHA
  - name: Verify migration checksum       # unchanged: SHA256 == EXPECTED_CHECKSUM
```

All three identity checks (dispatch ref, commit SHA, file checksum) run before any database connection.

### 2. Railway: prevent an unintended deployment when PR #19 merges

**Correction to the earlier evidence (HR-ROADMAP "PR #19 Merge Gate Evidence"):** the earlier statement "No automatic deployment trigger from workflow file merge" is **incorrect**. Railway's documentation says: *"Services linked to a GitHub repository automatically deploy when new commits are pushed to the connected branch."* A merge to `main` is such a push, whichever files it changes, unless Watch Paths exclude them.

Observed state (Railway CLI, read-only, 2026-12-07), project `illustrious-grace`, environment `production`:

| Service | Config | Active deployment | Source commit | Notes |
|---------|--------|-------------------|---------------|-------|
| `fftc-hr` | `railway-hr.json` | `bea1f741-78d0-4edf-ad11-d30a4271d716` (2026-11-28) | `f0818c4` = current `main` HEAD | Deployed even though CI failed on that commit, so **Wait for CI is not preventing deploys** |
| `ai-bd-team` | `railway.json` | `9c137ded-e92f-4c4a-b3d4-2ef39d203b0d` | `a9148bd` (2026-10-26) | 54 commits behind `main` and did not deploy any of them, so autodeploy is probably disabled. **Unconfirmed.** If it is on, a merge would deploy a month of unreviewed BD changes. |

**Owner steps (Railway dashboard), BEFORE merging PR #19:**

1. Open the Railway dashboard → project **illustrious-grace** → environment **production**.
2. Click the **`fftc-hr`** service tile → **Settings**.
3. Find the GitHub source section showing repo `CityFriends/ai-bd-team` and trigger branch `main`. Screenshot it, noting the trigger branch, Watch Paths, and the Wait for CI flag.
4. If automatic deploys are on, click **Disable** next to the trigger branch. Railway's docs: "Disable" stops it "deploying automatically on new commits".
5. Repeat steps 2–4 for the **`ai-bd-team`** service. If it is already disabled, record that and change nothing.
6. **Do not** change any service variables. A variable change rebuilds and redeploys the service.
7. **Do not** rely on Wait for CI as the safeguard. CI on `main` currently fails, but the 2026-11-28 `fftc-hr` deployment went ahead anyway.

**After merge (verification):**

8. In each service's **Deployments** tab, confirm no new deployment for the merge commit. Click **Show Skipped** to see skipped entries.
9. The active deployments must still be `bea1f741…` (`fftc-hr`) and `9c137ded…` (`ai-bd-team`). Read-only CLI check: `railway deployment list --service fftc-hr` and `railway deployment list --service ai-bd-team`.
10. Leave automatic deploys **disabled** until Railway deployment is authorized (roadmap Phase 5 step 11). Re-enabling or using **Deploy Latest Commit** is itself a deployment and needs authorization. Right after any re-enable, check the Deployments tab in case Railway deploys the latest commit straight away.

Railway's documentation doesn't spell out the exact menu path to the **Disable** control; it only says "Service Settings". If the dashboard labels differ, record what is actually shown in the handover.

Optional, persistent (needs authorization): set **Watch Paths** on each service to `**` then `!/.github/**` then `!/docs/**`, one per line. Commits that change only workflows or docs would then skip deployment. Railway notes that negations only work after an earlier include rule.

### 3. Read-only migration tracking query

Run as a read-only role or in the Supabase SQL Editor. File: [`scripts/021-migration-state.sql`](../scripts/021-migration-state.sql).

```sql
BEGIN READ ONLY;

WITH fn AS (
  SELECT
    bool_or(p.proname = 'hr_retrieve_knowledge_v3'
            AND p.prosrc LIKE '%a.approved_content_hash = c.page_content_hash%') AS retrieve_chunk_level,
    bool_or(p.proname = 'hr_retrieve_knowledge_v3'
            AND p.prosrc LIKE '%a.approved_content_hash = p.content_hash%')      AS retrieve_page_level,
    bool_or(p.proname = 'hr_delete_unapproved_chunks')                            AS delete_fn_exists,
    bool_or(p.proname = 'hr_approve_knowledge_page'
            AND p.prosrc LIKE '%pg_advisory_xact_lock%')                          AS approve_locked,
    max(md5(p.prosrc)) FILTER (WHERE p.proname = 'hr_retrieve_knowledge_v3')     AS retrieve_md5,
    max(md5(p.prosrc)) FILTER (WHERE p.proname = 'hr_approve_knowledge_page')    AS approve_md5
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public'
    AND p.proname IN ('hr_retrieve_knowledge_v3', 'hr_delete_unapproved_chunks', 'hr_approve_knowledge_page')
)
SELECT
  CASE
    WHEN retrieve_chunk_level AND delete_fn_exists AND approve_locked                    THEN 'APPLIED'
    WHEN retrieve_page_level AND NOT delete_fn_exists AND NOT coalesce(approve_locked, false) THEN 'PRE_021'
    ELSE 'PARTIAL_OR_UNKNOWN'
  END                                  AS migration_021_state,
  coalesce(retrieve_chunk_level, false) AS retrieve_uses_chunk_hash,
  coalesce(delete_fn_exists, false)     AS hr_delete_unapproved_chunks_exists,
  coalesce(approve_locked, false)       AS approve_has_advisory_lock,
  retrieve_md5,
  approve_md5,
  now()                                 AS checked_at
FROM fn;

COMMIT;
```

| When | Expected `migration_021_state` | Action if different |
|------|-------------------------------|---------------------|
| Before dry-run and before execution | `PRE_021` | Stop. Capture the output. Do not dispatch. |
| After execution | `APPLIED` | Stop. Run `scripts/021-post-migration-verification.sql` and escalate. |

Record `retrieve_md5` and `approve_md5` before and after execution as the function fingerprints.

### 4. Final workflow validation result

| Check | Result | Evidence |
|-------|--------|----------|
| actionlint (workflow syntax and expressions) | ✓ PASS, no findings | Local run, 2026-12-07 |
| Approved commit exists on GitHub | ✓ | `gh api repos/CityFriends/ai-bd-team/commits/91ec6fca…` |
| Migration checksum at approved commit | ✓ `f59d6717…f72c` | GitHub API contents at `91ec6fc`, SHA256 checked |
| PR #19 CI run [47925385458](https://github.com/CityFriends/ai-bd-team/actions/runs/47925385458) | ✗ build, ✗ format-check | **Pre-existing.** Same counts as `main` run 46058917829: 54 lint errors, 3,874 problems, 164 files with format issues. No error refers to the workflow file. |
| Production dry-run | NOT RUN | Needs PR #19 merge, the database secret, and authorization |

**PR:** https://github.com/CityFriends/ai-bd-team/pull/19 (head `5de1f68`, OPEN, MERGEABLE)

---

## References

- `docs/HR-Version-Preservation-Architecture.md`
- `docs/HR-ROADMAP.md`
- `CLAUDE.md` (project instructions)

---

## Post-Merge Status and Dry-Run Instructions (2026-12-07)

### PR #19 merge evidence

| Check | Result |
|-------|--------|
| Final diff before merge | 1 file: `.github/workflows/hr-production-migration.yml` (+446). Byte-identical to the reviewed file; head `5de1f68` |
| Merge | `acd1b64`, 2026-12-07 21:52:56Z, merge commit with `--match-head-commit 5de1f68` |
| CI exception | One-time, owner-authorized. The failures were the documented pre-existing ones (run 47925385458 = `main` run 46058917829). |
| Branch protection | Nothing bypassed or weakened. **`main` has no branch protection or rulesets** (FIND-01, recorded, not changed). |
| Railway `fftc-hr` | Active deployment still `bea1f741…` (`f0818c4`, 2026-11-28). No new deployment as of 22:07Z. |
| Railway `ai-bd-team` | Active deployment still `9c137ded…` (`a9148bd`, 2026-10-26). No new deployment as of 22:07Z. |
| Pinned identity on `main` | `APPROVED_COMMIT_SHA=91ec6fca9166059b43d9e5b8563c1d9eee0f08e8`, `EXPECTED_CHECKSUM=f59d6717…f72c` |

### `hr-production` environment (verified via GitHub API)

| Setting | Before | After |
|---------|--------|-------|
| Deployment branches | "Protected branches only" (and `main` is unprotected, so **no branch could deploy**) | **Custom policy: `main` only** |
| Required reviewers | **None** | **None. Owner action required.** |
| Admin bypass | Allowed | Unchanged (owner decision) |
| Secrets | None | None |

Earlier records said "Required reviewers: Enabled". That is not the current state. Without reviewers, anyone with write access can dispatch the workflow and reach the production database with no approval pause.

### Dry-run blocker: TLS root certificate (PR #20)

The workflow uses `sslmode=verify-full` but installs no root certificate, and libpq refuses `verify-full` without one. The dry run would fail at **Validate database connection**. That failure is safe because it happens before any query. [PR #20](https://github.com/CityFriends/ai-bd-team/pull/20) (draft, +38/−0) installs the public Supabase Root 2021 CA, the same certificate the production HR reader pool already pins, and checks its fingerprint `80:70:25:AD:…:CA:FA`. Merging it needs review and authorization, and the same CI exception.

### Owner instructions: credential and read-only dry run

**A. Required reviewers (once)**
1. GitHub → repository **Settings** → **Environments** → **hr-production**.
2. Tick **Required reviewers**, add the approving owner(s), then **Save protection rules**.
3. Optional: untick **Allow administrators to bypass configured protection rules**.

**B. Database credential (environment-scoped)**
1. Supabase dashboard → project `vzrlnshdxrupukzhfllf` → **Connect** → copy the **Session pooler** connection string (URI, port 5432).
2. The username must be exactly `postgres.vzrlnshdxrupukzhfllf`; the workflow rejects anything else. Do **not** append `?sslmode=…` or any other query string, because the workflow adds its own.
3. GitHub → **Settings** → **Environments** → **hr-production** → **Environment secrets** → **Add environment secret**. Name: `HR_PRODUCTION_DATABASE_URL`. Value: the URI with the password filled in.
4. Do not add it as a repository secret.

**C. Pre-checks**
1. Run [`scripts/021-migration-state.sql`](../scripts/021-migration-state.sql) in the Supabase SQL Editor and confirm `migration_021_state = PRE_021`. The file contents are in [§ Final Migration Preparation 3](#3-read-only-migration-tracking-query).
2. Confirm `HR_NOTION_SYNC_ENABLED` and `HR_APPROVAL_ACTIONS_ENABLED` are not `true` on `fftc-hr`, without editing any variables.
3. Confirm PR #20 is merged.

**D. Read-only dry run**
1. GitHub → **Actions** → **HR Production Migration 021** → **Run workflow**.
2. **Use workflow from: Branch: main**. Leave **dry_run** ticked and **confirm_migration_021** empty. Click **Run workflow**.
3. Approve the `hr-production` deployment review when prompted.
4. The log must show, in order: `✓ Dispatched from main`, `✓ Approved commit checked out` (`91ec6fca…`), `✓ Checksum verified`, `✓ Supabase root CA installed`, `✓ Project reference validated`, `✓ TLS connection active`, `✓ PREFLIGHT PASSED`, `BUG PRESENT: Page-level approval check`, `✓ NOT EXISTS (expected pre-021 state)`, `DRY RUN COMPLETE`.
5. Every query runs inside `BEGIN READ ONLY`. Baseline snapshot, execution, and post-verification are skipped when `dry_run=true`.

**Migration 021 execution remains separately unauthorized.**

---

## Migration 022 CI Verification and 021 Dry-Run Preconditions (2026-12-09)

### Migration 022 (CI_VERIFIED)

[Run 48385247865](https://github.com/CityFriends/ai-bd-team/actions/runs/48385247865) on `6cf52b8` used a throwaway Postgres with no production credentials. It applied 001–020, then 021 (all existing 021 tests), then 022:

| Stage | Assertion | Result |
|-------|-----------|--------|
| 1 | 021 alone: `022-database-test.sql` fails (RISK-01 reproduced) | ✓ |
| 2 | 022 + injected `SELECT 1/0` in a single transaction: fails; `md5(prosrc)`, ACL, SECURITY DEFINER and search_path byte-identical to 021 | ✓ |
| 3 | 022 applied: future approval preserved; ACL, SECURITY DEFINER and search_path unchanged | ✓ |
| 4 | `022-permissions-test.sql`: P1 EXECUTE only for service_role (not anon, authenticated, hr_reader or PUBLIC); P2 SECURITY DEFINER with `search_path=public`; P3 hr_reader keeps retrieval; F1 unauthorized rejected; F2 future survives two approvals; F3 future `valid_from` unchanged; F4 stale hash rejected | ✓ |
| 5 | Re-apply is idempotent | ✓ |
| 6 | `022-rollback.sql` restores the exact 021 state; re-apply restores the exact 022 state | ✓ |
| 7 | 021 integration tests pass with 022 applied | ✓ |

022 SHA256: `6dd7cbefff28f3c738f311adc1c66754a167b733d049cb4893041ed2c998324e`.

**Production 022 execution (when authorized):**
- Preconditions: 021 is `APPLIED`; both switches are `false`; no sync or approval is running.
- Before the run: `scripts/022-database-test.sql` is test-only; in production, read `prosrc` instead.
- Apply 022 in a single transaction.
- After the run, the verification query in the 022 header returns `risk01_fixed = true`.
- Rollback: `scripts/022-rollback.sql`.

### 021 dry-run preconditions (all must be true before dispatch)

1. ✓ PR #20 merged as `f449ba2` (2026-12-09); no Railway deployment on either service.
2. ✓ FIND-01/02 protection is configured and API-verified. Gate-test run 48414233078 is `waiting`; **the owner must reject it.** Additional precondition: SEC-001 rotation is complete.
3. Only then: the `HR_PRODUCTION_DATABASE_URL` environment secret is added.
4. `scripts/021-migration-state.sql` returns `PRE_021`.
5. `HR_NOTION_SYNC_ENABLED=false` and `HR_APPROVAL_ACTIONS_ENABLED=false`.
6. Approval and approved-chunk baseline refreshed: the counts per state (active, future, expired, revoked) and approved chunks per page, compared with the 2026-12-01 baseline (90 total: 41 active, 1 future, 15 expired, 33 revoked).
7. Backup: the owner confirms in Supabase → Database → Backups that a daily backup from the last 24 hours exists, or that PITR is enabled, and records its timestamp.
8. The owner authorizes and dispatches `dry_run=true` from `main`, and approves the run only if its commit is `f449ba2` (workflow blob `6df22da`) or the workflow file is unchanged since `f449ba2`.

---

## Dry-Run Owner Steps (2026-12-09, final)

These are blocked until SEC-001 is verified complete. Already done, and not repeated here: PR #20 merged, protection configured, gate test rejected.

1. **Environment secret.** GitHub → CityFriends/ai-bd-team → Settings → Environments → `hr-production` → Environment secrets → **Add environment secret**.
   - Name: `HR_PRODUCTION_DATABASE_URL`.
   - Value: Supabase → project `vzrlnshdxrupukzhfllf` → Connect → **Session pooler** URI (`postgresql://postgres.vzrlnshdxrupukzhfllf:<password>@aws-0-<region>.pooler.supabase.com:5432/postgres`).
   - Add it to the **environment**, not to repository secrets.
   - The username must be exactly `postgres.vzrlnshdxrupukzhfllf`; the workflow rejects anything else.
   - Claude verifies `environments/hr-production/secrets` lists only this name.
2. **Migration state.** Supabase SQL editor → run `scripts/021-migration-state.sql` → `migration_021_state` must be **`PRE_021`**. Any other value: stop.
3. **Baseline.** Run `scripts/021-production-baseline.sql` (read-only; counts and digests only). Save all 12 rows.
   - Compare with 2026-12-01: total 90, active 41, future 1, expired 15, revoked 33.
   - Explain any difference before dispatch. For example, a date passing can move a future approval to active, or an active one to expired.
   - The same query re-run after 021 execution must match exactly.
4. **Backup.** Supabase → Database → **Backups**. Record the timestamp of the most recent completed daily backup, which must be from the last 24 hours, and whether PITR is enabled. No backup in 24 hours: stop.
5. **Switches.** Claude re-checks that `HR_NOTION_SYNC_ENABLED=false` and `HR_APPROVAL_ACTIONS_ENABLED=false` immediately before dispatch.
6. **Dry run.** Actions → **HR Production Migration 021** → Run workflow → branch `main` → `dry_run` ✓ → leave the confirmation empty → Run. Open the run → **Review deployments**.
   - Approve **only** if the run's commit is `f449ba2`, or `git diff f449ba2 <sha> -- .github/workflows/hr-production-migration.yml` is empty.
   - Expect every step to pass, including the CA fingerprint, `verify-full` TLS and the read-only preflight. The run makes no database changes.
7. Send Claude the run ID. Claude extracts the evidence and prepares the 021 execution authorization request.
