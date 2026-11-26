# BD Team RLS Security Findings

**Date:** 2026-11-26
**Status:** Documented for follow-up (not remediated)

## Summary

During C8X-107BT-A security audit, the following BD Team tables were identified as lacking Row Level Security:

## Affected Tables

| Table | Migration | Risk Level |
|-------|-----------|------------|
| `opportunity_evidence` | `20261019_phase2a_evidence_and_pursuit.sql` | HIGH |
| `_evidence_remediation_rollback_20261014` | `20261014_evidence_remediation.sql` | LOW (temp) |

## Test Failures

The RLS security regression test (`src/architecture/__tests__/rls-security.test.ts`) reports:

```
20261014_evidence_remediation.sql: table '_evidence_remediation_rollback_20261014' created without ENABLE ROW LEVEL SECURITY
20261019_phase2a_evidence_and_pursuit.sql: table 'opportunity_evidence' created without ENABLE ROW LEVEL SECURITY
```

## Impact Assessment

- **opportunity_evidence**: May contain evidence text and metadata. If RLS is not enabled and anon/authenticated have grants, this data could be publicly accessible.
- **_evidence_remediation_rollback**: Temporary rollback table. Lower risk but should still have RLS for consistency.

## Recommended Actions

1. Audit `opportunity_evidence` table grants for anon/authenticated roles
2. Create RLS migration following the pattern in BD migrations
3. Add deny policies for anon and authenticated
4. Add service_role full access policy
5. Test that existing functionality is preserved

## NOT MODIFIED

Per instructions, no BD Team database changes have been made. This document is for tracking purposes only.

---

*This finding was documented during HR project security audit. BD Team remediation requires separate authorization.*
