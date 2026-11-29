# C8X-107BT-A-QA3 Database Verification Execution Plan

**Date:** 2026-11-29
**Status:** PENDING CI VERIFICATION — Migration Strategy Revised
**Milestone:** C8X-107BT-A-QA3 (AI Retrieval Version Integrity Fix)

---

## Summary

Migration 021 production execution failed on 2026-11-28. Root cause investigation incomplete. Execution strategy revised to use psql-based GitHub Actions workflow with controlled production environment.

**Awaiting CI verification before production reattempt.**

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

### Hypothesized Cause (UNCONFIRMED)

The Supabase SQL Editor may handle transactions differently than psql:
- Explicit `BEGIN;` may conflict with implicit transaction management
- `SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;` may have failed or behaved unexpectedly
- The CREATE FUNCTION may have been silently rolled back while subsequent statements executed

**This hypothesis is NOT confirmed.** The actual root cause may differ.

### Evidence Gaps

1. No production error logs showing exact failure point
2. No confirmation of Supabase SQL Editor transaction behavior
3. No reproduction of the exact failure in a controlled environment

---

## Revised Execution Strategy

### 1. Use Original Migration File

The original migration file is confirmed to have correct SQL:

**File:** `src/hr/migrations/021_ai_retrieval_version_integrity.sql`
**SHA256:** `f59d6717c27470cd56716f778542e5f57de8317197119965fc65b1bae236f72c`

### 2. psql-Based Execution via GitHub Actions

A new workflow (`hr-production-migration.yml`) provides:

- Protected production environment with required approval
- Environment-scoped database credentials (not in repository)
- Checksum verification before execution
- Single implicit transaction (psql default behavior)
- `-v ON_ERROR_STOP=1` for complete rollback on error
- Read-only preflight verification
- Post-migration verification
- No automatic execution or retry

### 3. CI Verification

The CI workflow (`hr-database-verification.yml`) now tests:

- Clean migration 020 installation (first-time)
- Checksum verification
- Integration tests
- Concurrency tests
- Same-hash sync preservation
- Date-aware PTO retrieval
- Rollback
- Reapplication
- **NEW:** Mid-migration failure with complete rollback
- First-time installation verification

---

## v2 Script Issues (ARCHIVED)

The v2 script (`scripts/021-production-migration-v2.sql`) introduced bugs and is not authorized for use:

1. **References non-existent table:** `hr_elevated_admins` in `hr_retrieve_knowledge_v3`
2. **Changed authorization logic:** Direct table lookups instead of `hr_is_authorized_admin()`
3. **Changed token validation:** Different payload field names
4. **Removed temp table pattern:** Structural change without justification

The v2 script is retained in the repository for reference but must NOT be used for production.

---

## Project Owner Setup Instructions

### 1. Create GitHub Environment

1. Go to Repository Settings > Environments
2. Create environment: `hr-production`
3. Enable "Required reviewers" and add project owners
4. Configure environment secrets:
   - `HR_PRODUCTION_DATABASE_URL`: Supabase connection string for project `vzrlnshdxrupukzhfllf`

### 2. Database Credentials

The connection string format:
```
postgresql://postgres.[project-ref]:[password]@aws-0-[region].pooler.supabase.com:5432/postgres
```

Obtain from Supabase Dashboard > Project Settings > Database > Connection string (URI)

### 3. Pre-Execution Checklist

- [ ] Sync engine disabled
- [ ] Approval workflows disabled
- [ ] No active transactions on target tables
- [ ] Database backup completed
- [ ] CI verification workflow passed

---

## Read-Only Production Verification

Execute before and after migration to verify data integrity:

```sql
-- Approval baseline
SELECT
  COUNT(*) FILTER (WHERE revoked_at IS NULL) as active_approvals,
  COUNT(*) FILTER (WHERE revoked_at IS NOT NULL) as revoked_approvals,
  COUNT(*) FILTER (WHERE valid_from > CURRENT_DATE) as future_approvals
FROM hr_page_approvals;

-- Approved chunks per page
SELECT
  p.notion_page_id,
  p.title,
  COUNT(DISTINCT c.page_content_hash) as chunk_versions,
  COUNT(DISTINCT a.approved_content_hash) as approved_versions
FROM hr_knowledge_pages p
LEFT JOIN hr_knowledge_chunks c ON c.page_id = p.id
LEFT JOIN hr_page_approvals a ON a.knowledge_page_id = p.id AND a.revoked_at IS NULL
GROUP BY p.id, p.notion_page_id, p.title
ORDER BY approved_versions DESC
LIMIT 20;

-- Function permissions
SELECT
  p.proname as function_name,
  has_function_privilege('service_role', p.oid, 'EXECUTE') as service_role,
  has_function_privilege('hr_reader', p.oid, 'EXECUTE') as hr_reader,
  has_function_privilege('anon', p.oid, 'EXECUTE') as anon
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname IN ('hr_retrieve_knowledge_v3', 'hr_delete_unapproved_chunks', 'hr_approve_knowledge_page');

-- Migration tracking (if applicable)
SELECT * FROM hr_migration_history WHERE migration_id = '021' ORDER BY applied_at DESC LIMIT 5;
```

---

## Residual Risks

### RISK-01: Stale Approvals

**Description:** Approval records referencing non-existent content_hash values after old chunk deletion.
**Mitigation:** Approval revocation workflow + audit.
**Status:** OPERATIONAL ACTIVATION BLOCKER

### RISK-02: Concurrent Approval/Sync

**Description:** Approval and sync operating on same page simultaneously.
**Mitigation:** Advisory locks serialize operations.
**Status:** OPERATIONAL ACTIVATION BLOCKER

---

## Contact

For questions about this plan, refer to:
- `docs/HR-Version-Preservation-Architecture.md`
- `docs/HR-ROADMAP.md`
- `CLAUDE.md` (project instructions)
