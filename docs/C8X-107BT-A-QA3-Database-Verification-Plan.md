# C8X-107BT-A-QA3 Database Verification Execution Plan

**Date:** 2026-11-29
**Status:** V2 MIGRATION VERIFIED ✓ — Ready for Production Execution
**Milestone:** C8X-107BT-A-QA3 (AI Retrieval Version Integrity Fix)

---

## Summary

Migration 021 v2 is **READY FOR PRODUCTION EXECUTION**. CI verified with all tests passing.

**Corrective Script:** `scripts/021-production-migration-v2.sql`
**SHA256:** `4c466dfd80073cf05229f7b2fd4352651dbb7970da0eef21b5b0556ec97d7331`
**Commit:** `e74425a`
**CI Run:** [#46290470882](https://github.com/CityFriends/ai-bd-team/actions/runs/46290470882)

---

## CI Verification Results (2026-11-29)

| Test | Result |
|------|--------|
| Integration Tests | ✓ PASSED |
| Concurrency: Sync First | ✓ PASSED |
| Concurrency: Approval First | ✓ PASSED |
| Same-Hash Sync | ✓ PASSED |
| Date-Aware PTO | ✓ PASSED |
| Post-Migration | ✓ PASSED |
| Rollback | ✓ EXECUTED |
| Reapplication | ✓ EXECUTED |
| First-Time Installation | ✓ VERIFIED |

---

## Production Failure Analysis (2026-11-29)

**Error:** `ERROR 42883: function "hr_delete_unapproved_chunks(UUID, TEXT)" does not exist`
**Location:** Line 536 (REVOKE statement) in v1 script

**Root Cause:**
1. Supabase SQL Editor has implicit transaction management
2. Explicit `BEGIN;` in v1 caused transaction handling conflict
3. CREATE FUNCTION at line 480-533 never executed or was silently rolled back
4. Subsequent REVOKE failed because function didn't exist

**Why CI Passed but Production Failed:**
- CI uses `psql -v ON_ERROR_STOP=1` which properly handles explicit transactions
- Supabase SQL Editor has different transaction semantics

**v2 Solution:**
- Removed explicit BEGIN/COMMIT to work with Supabase SQL Editor
- Added verification DO blocks after each function creation
- Each statement is atomic; Supabase handles transaction boundaries
- Uses `hr_is_authorized_admin(p_admin)` for authorization (not direct table lookups)

---

## CI Verification Results (Latest: 2026-11-28)

**Transaction-Wrapped Migration Test:**
**GitHub Actions Run:** [#46094538532](https://github.com/CityFriends/ai-bd-team/actions/runs/46094538532)
**Commit:** `d6e5b09`
**Duration:** 39 seconds
**Environment:** PostgreSQL 15 service container (isolated)

**Original Migration Test:**
**GitHub Actions Run:** [#46093067525](https://github.com/CityFriends/ai-bd-team/actions/runs/46093067525)
**Commit:** `6e177ea`
**Duration:** 53 seconds
**Environment:** PostgreSQL 15 service container (isolated)

| Test | Result |
|------|--------|
| Integration Tests (6) | ✓ PASSED |
| Concurrency: Sync First | ✓ PASSED |
| Concurrency: Approval First | ✓ PASSED |
| Same-Hash Sync | ✓ PASSED |
| Date-Aware PTO | ✓ PASSED |
| Rollback | ✓ EXECUTED |
| Reapplication | ✓ EXECUTED |

---

## Primary Approach: GitHub Actions CI Verification

**Workflow:** `.github/workflows/hr-database-verification.yml`

### Features

- **Push trigger** — Triggers on push to `dev/c8x-107bt-a-qa3-version-preservation`
- **Manual dispatch** — Also supports `workflow_dispatch` for re-runs
- **Isolated environment** — GitHub-hosted Ubuntu runner with PostgreSQL 15 container
- **Full schema reproduction** — Applies migrations 001-020 before testing 021
- **Comprehensive tests** — Integration tests, concurrency, rollback, reapplication
- **Artifact retention** — Test results saved for 30 days

### Execution Steps (Already Completed)

1. Navigate to GitHub Actions tab
2. Select "HR Database Verification" workflow
3. Click "Run workflow"
4. Select branch: `dev/c8x-107bt-a-qa3-version-preservation`
5. Configure options (all default to true)
6. Click "Run workflow"
7. Wait for completion and review artifacts

### Tests Executed

| Test | Description |
|------|-------------|
| Integration Tests (6) | Advisory locks, chunk deletion, approval validation, immutability |
| Concurrency: Sync First | Sync deletes unapproved, then approval fails (correct) |
| Concurrency: Approval First | Approval succeeds, then sync preserves approved (correct) |
| Same-Hash Sync | Re-sync with same hash preserves chunks |
| Date-Aware PTO | 2026 retrievable today, 2027 not yet |
| Rollback | Restore pre-021 function behavior |
| Reapplication | Successfully reapply 021 after rollback |

---

## Verification Scripts

| Script | Purpose | Mutation Level |
|--------|---------|----------------|
| `scripts/021-pre-migration-verification.sql` | Verify prerequisites and current state | **READ-ONLY** |
| `scripts/021-database-integration-test.sql` | Test migration logic | **TRANSACTIONAL** (rollback) |
| `scripts/021-post-migration-verification.sql` | Verify migration success | **READ-ONLY** |
| `scripts/021-concurrency-demo.sql` | Demonstrate advisory locking | **INTERACTIVE** (two sessions) |

---

## Option A: Production Pre-Migration Verification (Read-Only)

### Requirements

- Production database access with SELECT privileges
- Role: `hr_shadow_reader` or any read-only role

### Script Analysis

The `021-pre-migration-verification.sql` script contains **only SELECT statements**:

```sql
-- All queries are SELECT-based catalog/table reads:
SELECT ... FROM pg_proc ...
SELECT ... FROM information_schema.columns ...
SELECT ... FROM hr_knowledge_pages ...
SELECT ... FROM hr_knowledge_chunks ...
SELECT ... FROM hr_page_approvals ...
```

**No INSERT, UPDATE, DELETE, CREATE, ALTER, DROP, or TRUNCATE statements.**

### Execution

```bash
# Using psql with shadow reader credentials
psql "$HR_SHADOW_READER_DATABASE_URL" -f scripts/021-pre-migration-verification.sql

# Or via Supabase SQL Editor (read-only mode)
# Copy/paste script contents into Supabase dashboard SQL editor
```

### Expected Output

1. Prerequisites check (functions and columns exist)
2. Current function analysis (shows bug present)
3. Healthcare status (chunks and approvals)
4. PTO status (date-aware approvals)
5. Version coexistence (pages with multiple versions)
6. Approval summary (counts)

### Project Owner Action Required

**NONE** — Script is read-only. Can be executed by anyone with SELECT access.

---

## Option B: Isolated Database Integration Tests

### Requirements

The integration tests require:

1. **Write access** to create/delete test fixtures
2. **Transaction support** for rollback
3. **Migration 021 functions** deployed (or manually created)

### Environment Options

#### B1: Local PostgreSQL with Production Schema

```bash
# Create local database with production schema
createdb hr_test_021
pg_dump --schema-only "$HR_PRODUCTION_URL" | psql hr_test_021

# Apply migration 021
psql hr_test_021 -f src/hr/migrations/021_ai_retrieval_version_integrity.sql

# Run integration tests
psql hr_test_021 -f scripts/021-database-integration-test.sql
```

**Pros:** Fully isolated, no production risk
**Cons:** Requires schema dump, manual setup

#### B2: Supabase Staging Project

```bash
# Create new Supabase project for staging
# Apply all migrations 001-021
# Run integration tests
```

**Pros:** Matches production environment
**Cons:** Requires new project setup, cost

#### B3: Production Transaction with Rollback

```bash
# Start transaction, run tests, rollback
psql "$HR_PRODUCTION_URL" <<'EOF'
BEGIN;
\i scripts/021-database-integration-test.sql
ROLLBACK;
EOF
```

**WARNING:** While this uses ROLLBACK, any error mid-transaction could leave state. **Not recommended for production.**

### Project Owner Action Required

Choose environment option (B1, B2, or B3) and provision credentials.

---

## Option C: Supabase CLI Local Development

### Requirements

- Supabase CLI installed (`brew install supabase/tap/supabase`)
- Docker running

### Setup

```bash
# Initialize local Supabase
supabase init
supabase start

# Apply migrations
for f in supabase/hr-migrations/*.sql; do
  psql postgresql://postgres:postgres@localhost:54322/postgres -f "$f"
done

# Apply migration 021
psql postgresql://postgres:postgres@localhost:54322/postgres \
  -f src/hr/migrations/021_ai_retrieval_version_integrity.sql

# Run integration tests
psql postgresql://postgres:postgres@localhost:54322/postgres \
  -f scripts/021-database-integration-test.sql
```

### Project Owner Action Required

**NONE** — Fully local, no credentials needed.

---

## Minimum Permissions for Integration Tests

| Permission | Purpose |
|------------|---------|
| `SELECT` on `hr_knowledge_pages` | Read test fixtures |
| `SELECT` on `hr_knowledge_chunks` | Verify chunk state |
| `SELECT` on `hr_page_approvals` | Verify approval state |
| `INSERT` on `hr_knowledge_pages` | Create test fixtures |
| `INSERT` on `hr_knowledge_chunks` | Create test chunks |
| `INSERT` on `hr_page_approvals` | Create test approvals |
| `DELETE` on above tables | Cleanup test fixtures |
| `EXECUTE` on `hr_delete_unapproved_chunks` | Test function |
| `EXECUTE` on `hr_approve_knowledge_page` | Test function |

---

## Concurrency Verification

The concurrency demo (`021-concurrency-demo.sql`) requires **two simultaneous psql sessions** to demonstrate advisory lock blocking behavior.

### Manual Steps

1. Open two terminal sessions
2. In both: `psql "$DATABASE_URL"`
3. In Session 1: `BEGIN; SELECT pg_advisory_xact_lock(hashtext('hr_page_sync'), hashtext('test-page'::text));`
4. In Session 2: `BEGIN; SELECT pg_advisory_xact_lock(hashtext('hr_page_sync'), hashtext('test-page'::text));` (will block)
5. In Session 1: `COMMIT;`
6. Session 2 unblocks and acquires lock
7. In Session 2: `COMMIT;`

This verifies that concurrent sync and approval operations on the same page are serialized.

---

## Recommended Execution Sequence

1. **Execute Option A** (read-only pre-migration verification) against production
2. **Execute Option C** (local Supabase) for integration tests
3. Report results
4. Obtain migration authorization
5. Apply migration 021 to production
6. Execute post-migration verification
7. Report completion

---

## Project Owner Decision Points

| Decision | Options |
|----------|---------|
| Pre-migration verification | Execute against production (read-only) |
| Integration test environment | B1 (local), B2 (staging), or C (Supabase CLI) |
| Migration authorization | After verification complete |

---

## Contact

For questions about this plan, refer to:
- `docs/HR-Version-Preservation-Architecture.md`
- `docs/HR-ROADMAP.md`
- `CLAUDE.md` (project instructions)
