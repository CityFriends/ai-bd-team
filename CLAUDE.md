# Claude Code Project Instructions

This file contains persistent instructions for Claude Code sessions working on the AI BD Team project.

## Project Structure

- **BD Team Agents** (`src/agents/`): 7 AI agents for business development (Maya, David, Rosa, James, Patricia, Jodie, Marcus)
- **HR Knowledge System** (`src/hr/`): Employee knowledge assistant with Notion sync and Slack integration
- **Documentation** (`docs/`): Architecture, roadmaps, and milestone records

## HR Production Database

- **Supabase Project:** `vzrlnshdxrupukzhfllf`
- **Environment Variables:** `HR_SUPABASE_URL`, `HR_SUPABASE_SERVICE_KEY`, `HR_READER_DATABASE_URL`
- **Shadow Reader Role:** `hr_shadow_reader` (read-only discovery)

## Milestone Documentation Governance

### Mandatory Workflow

At the completion of every milestone, QA iteration, deployment, or acceptance gate:

1. **Update the authoritative roadmap** (`docs/HR-ROADMAP.md`) with the current workstream status.
2. **Record completed deliverables** and acceptance evidence (test results, verification SQL output).
3. **Record relevant commit hashes**, test results, migrations, and deployment status.
4. **Record outstanding blockers**, dependencies, and known defects.
5. **Identify the exact next authorized workstream** with its identifier and dependencies.
6. **Update the project handover** and relevant architecture decision records.
7. **Commit and push** the documentation updates to the appropriate working branch.
8. **Include direct GitHub links** to updated documentation in the completion report.

### Status Definitions

| Status | Definition |
|--------|------------|
| `IMPLEMENTATION_COMPLETE` | Code written, tests pass, ready for verification |
| `VERIFICATION_COMPLETE` | Database tests executed, all assertions pass |
| `DEPLOYED` | Migration applied to production, Railway deployed |
| `ACCEPTED` | Project owner has verified production behavior |
| `CLOSED` | Documentation finalized, merged to main |

A milestone must not be reported as closed until its acceptance criteria and documentation updates are complete.

### Governance Constraints

- Never change roadmap priorities, scope, workstream identifiers, or acceptance criteria without explicit project owner authorization.
- Never apply migrations without explicit authorization.
- Never merge to main without explicit authorization.
- Never expand employee access or enable production switches without explicit authorization.
- Always distinguish between implementation complete, verification complete, deployed, accepted, and formally closed.

## HR Workstream Identifiers

| Identifier | Description | Status |
|------------|-------------|--------|
| C8X-107BK | Content remediation inventory | ACTIVE |
| C8X-107BL | Batch A manifest | BACKLOG |
| C8X-107BM | Healthcare Benefits publication | BACKLOG |
| C8X-107BQ | Keyword search deployment | DEPLOYED |
| C8X-107BS | Keyword search with relevance tuning | DEPLOYED |
| C8X-107BT | Conversational follow-ups | DEPLOYED |
| C8X-107BT-A | DM pilot (private channel conversations) | DEPLOYED |
| C8X-107BT-A-QA3 | Version integrity fix | CI_VERIFIED |
| C8X-107BT-B | Channel questions and @mentions | NOT_STARTED |

## Operational Safety

### Database Mutations

- All migrations require explicit authorization
- Pre-migration and post-migration verification SQL must be executed
- Rollback scripts must be provided for reversibility
- Never apply migrations during active sync operations

### Content Publication

- Human approval required for all content before employee exposure
- Sensitive pages require individual review regardless of size
- Approval creates immutable record; revocation is soft-delete via `revoked_at`

### Concurrency Safety

- Sync engine and approval workflow can race on same page
- Advisory locking serializes operations per page (migration 021)
- Never run approval workflow while sync is active on same page (pre-021)

## Incidents and Defects

| ID | Description | Status | Location |
|----|-------------|--------|----------|
| INC-001 | BD Assistant responding to HR leadership channel | Contained (verified 2026-12-07); confidentiality assessment open | `docs/HR-ROADMAP.md` |
| DEF-001 | Missing channel/bot filter in `app_mention` handler | Fix prepared on `dev/def-001-app-mention-fail-closed`, pending authorization | `src/live/agent.ts:357-384` |
| GAP-01 | "travel emergency" routed to Travel Policy | Fixed in code (dev branch), not deployed | `docs/HR-MVP-Coverage-Manifest.md` |
| DEF-002 | `message` handler lacks channel isolation (bot mentions, active threads) | Open | `src/live/agent.ts` |
| SEC-001 | Production HR service_role key in plaintext in 7 local scripts; key also exposed in transcripts | Scripts remediated; rotation pending authorization | `docs/HR-ROADMAP.md` § Security Findings |
| RISK-01 / RISK-02 | Approval revokes future approvals / partial chunk staging | Mitigated in application code; migration 022 prepared, not applied | `docs/HR-ROADMAP.md` Phase 5 |

## Source of Truth

| Artifact | Location |
|----------|----------|
| HR Roadmap | `docs/HR-ROADMAP.md` |
| BD Team Roadmap | `docs/ROADMAP.md` |
| Architecture | `docs/ARCHITECTURE.md` |
| Design Decisions | `docs/DESIGN_DECISIONS.md` |
| HR Version Architecture | `docs/HR-Version-Preservation-Architecture.md` |
| Content Remediation | `docs/HR-Remediation-Inventory.md` |
| MVP Coverage Manifest (38 pages) | `docs/HR-MVP-Coverage-Manifest.md` |
| HR Handover | `docs/HR-HANDOVER.md` |

## Git Workflow

- `main` branch is production baseline
- Feature work on `dev/*` branches
- All PRs require passing CI (TypeScript build + tests)
- Never force push to main or merge without authorization
