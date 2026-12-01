# C8X-107BT-A-QA3 Database Verification Execution Plan

**Date:** 2026-11-29
**Status:** PRODUCTION_BASELINE_VERIFIED — Pending Dry-Run Authorization
**Milestone:** C8X-107BT-A-QA3 (AI Retrieval Version Integrity Fix)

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

**CONFIRMED.** Line 54 uses `ref: ${{ github.sha }}` which checks out the exact commit hash of the workflow dispatch, not `HEAD` or a branch reference. The migration file executed is the exact version at that commit.

### Input Validation and Injection Prevention

**CONFIRMED.** The workflow includes a "Validate inputs" step that:

1. **migration_file:** Must match pattern `^src/hr/migrations/[0-9]{3}_[a-z_]+\.sql$`
   - Rejects shell metacharacters: `$`, backticks, `\`, `|`, `;`, `&`, `<`, `>`, `(`, `)`, `{`, `}`, single/double quotes
   - Restricts to `src/hr/migrations/` directory
   - Requires `.sql` extension

2. **expected_checksum:** Must match pattern `^[a-f0-9]{64}$` (exactly 64 lowercase hex characters)

3. **migration_number:** Must match pattern `^[0-9]{3}$` (exactly 3 digits)

User-supplied inputs cannot inject shell commands through these validated fields.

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

### Workflow Dispatch from Feature Branch

**CONFIRMED.** The workflow triggers on `workflow_dispatch`, which:

- Can be executed from any branch where the workflow file exists
- Does not require merging to main
- The "Run workflow" UI in GitHub Actions allows branch selection

To execute from `dev/c8x-107bt-a-qa3-version-preservation`:
1. Go to Actions > HR Production Migration
2. Click "Run workflow"
3. Select branch: `dev/c8x-107bt-a-qa3-version-preservation`
4. Fill in required inputs
5. Click "Run workflow"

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

```sql
-- Check if migration tracking table exists
SELECT
  CASE WHEN EXISTS (
    SELECT 1 FROM information_schema.tables
    WHERE table_schema = 'public' AND table_name = 'hr_migration_history'
  ) THEN 'Migration tracking table exists'
  ELSE 'No migration tracking table (expected)'
  END as tracking_status;
```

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
| Production environment setup | PENDING | — |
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

1. Go to Actions > HR Production Migration
2. Click "Run workflow"
3. Select branch: `dev/c8x-107bt-a-qa3-version-preservation`
4. Fill in:
   - `migration_number`: `021`
   - `migration_file`: `src/hr/migrations/021_ai_retrieval_version_integrity.sql`
   - `expected_checksum`: `f59d6717c27470cd56716f778542e5f57de8317197119965fc65b1bae236f72c`
   - `dry_run`: `true`
5. Click "Run workflow"
6. Approve when prompted
7. Verify dry-run output matches expected format

---

## References

- `docs/HR-Version-Preservation-Architecture.md`
- `docs/HR-ROADMAP.md`
- `CLAUDE.md` (project instructions)
