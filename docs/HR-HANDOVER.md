# HR Knowledge System — Project Handover

**Updated:** 2026-12-07
**Launch target:** 2026-12-15 (employee rollout)
**Working branch:** `dev/c8x-107bt-a-qa3-version-preservation`
**Authoritative roadmap:** [`docs/HR-ROADMAP.md`](HR-ROADMAP.md)

---

## 1. Where things stand

| Workstream | Status | Evidence |
|------------|--------|----------|
| C8X-107BT-A-QA3: migration 021 (version integrity) | CI_VERIFIED. Workflow pinned to approved SHA. **Not applied to production.** | CI run 46291528233; PR #19 head `5de1f68` |
| PR #19: production migration workflow | OPEN, MERGEABLE, not merged | https://github.com/CityFriends/ai-bd-team/pull/19 |
| C8X-107BK: full knowledge coverage (38 pages) | PREPARED. Manifest and acceptance tests written. **Nothing extracted or approved.** | [`HR-MVP-Coverage-Manifest.md`](HR-MVP-Coverage-Manifest.md) |
| INC-001: BD assistant in HR leadership channel | Root cause confirmed (DEF-001). Containment pending owner action. | Roadmap § Incidents |

Full 38-page coverage is **mandatory MVP scope** (owner decision, 2026-12-07).

## 2. Owner action queue (in order)

Each item needs the project owner. Claude Code must not do any of them without explicit authorization.

| # | Action | Reference | Gate |
|---|--------|-----------|------|
| 1 | Remove FFTC Assistant from the HR leadership channel, then record the UTC timestamp | Roadmap § INC-001 | — |
| 2 | Run the three containment checks | Roadmap § INC-001 Containment Verification | After #1 |
| 3 | Disable Railway autodeploy on `fftc-hr` and `ai-bd-team` (screenshot before and after) | Verification plan § Final Migration Preparation 2 | Before #4 |
| 4 | Authorize and merge PR #19, then confirm no new Railway deployment | Same | #3 |
| 5 | Add the `HR_PRODUCTION_DATABASE_URL` environment secret | Verification plan § Project Owner Setup 2 | #4 |
| 6 | Run `scripts/021-migration-state.sql` and expect `PRE_021` | Verification plan § Final Migration Preparation 3 | — |
| 7 | Authorize the dry run (dispatch from **main**, `dry_run=true`) | Verification plan § Execute Dry Run | #5, #6 |
| 8 | Authorize migration 021 execution | Roadmap Phase 5 | #7 reviewed |
| 9 | Run `021-migration-state.sql` and expect `APPLIED`, then post-verification | — | #8 |
| 10 | Authorize sequential extraction for the coverage groups | Manifest § 2 | #9 |
| 11 | HR review and approval per group, with the RISK-01 gate | Manifest § 2 | #10 |
| 12 | Run the publication status SQL and the live acceptance runner | Manifest § 4 | #11 |

## 3. Blockers and dependencies

| ID | Item | Blocks |
|----|------|--------|
| RISK-01 | Batch approval revokes scheduled future approvals | Batch approval of any page with `future_approvals > 0`; `HR_APPROVAL_ACTIONS_ENABLED` |
| RISK-02 | Multi-RPC sync not proven safe under concurrency or partial failure | Concurrent or unrestricted sync; `HR_NOTION_SYNC_ENABLED` |
| PR #19 CI | Pre-existing lint and format failures on `main` (54 errors, 164 files) | Branch policy says "PRs require passing CI". The owner must waive it or authorize a separate cleanup. |
| Approved commit reachability | `91ec6fc` exists only on the dev branch | Do not delete or force-push that branch before migration 021 completes |

## 4. Known defects

| ID | Description | Status |
|----|-------------|--------|
| DEF-001 | `app_mention` has no channel or bot filter (`src/live/agent.ts:357-384`) | Fail-closed fix documented. Code fix pending authorization. |
| GAP-01 | "travel emergency" routes to Travel Policy, not Travel Emergencies Guidelines (no stemming) | Recorded and asserted in tests. Fix pending authorization. |
| Railway evidence error | The 2026-12-01 roadmap said a PR #19 merge would not trigger a deploy | **Corrected 2026-12-07** |

## 5. Security observation (2026-12-07)

The production HR Supabase **`service_role` key is hardcoded in plaintext** in 7 untracked local scripts: `scripts/check-v3-exists.ts`, `debug-v3-error.ts`, `final-verification-018.ts`, `test-live-retrieval.ts`, `test-retrieval-018.ts`, `test-v2-fallback.ts`, `verify-migration-018.ts`. `git log --all -S` shows the key was **never committed**. These files must not be staged. Recommendation for the owner: move to environment variables, and decide whether to rotate the key.

## 6. Decisions recorded (2026-12-07)

| Decision | Rationale | Record |
|----------|-----------|--------|
| Migration SQL is checked out from the hardcoded approved commit SHA, not `github.sha` | The dispatched ref must not decide which SQL runs | `DESIGN_DECISIONS.md` § 16 |
| Production migration workflow may only be dispatched from `main` | `workflow_dispatch` runs the workflow file from the selected branch, so only `main` guarantees the reviewed copy | `DESIGN_DECISIONS.md` § 16 |
| Full 38-page coverage is mandatory MVP scope; each page in exactly one processing group | Owner direction; prevents double approval | `DESIGN_DECISIONS.md` § 17 |
| Wait for CI is not a deployment safeguard | `fftc-hr` deployed on a commit whose CI failed | Verification plan § Final Migration Preparation 2 |

## 7. Next authorized workstream

**C8X-107BT-A-QA3: PR #19 merge.** It depends on owner action #3 (Railway autodeploy disabled) and explicit merge authorization. After that comes the dry run (#5–#7). C8X-107BK execution cannot start until migration 021 is `APPLIED`.

## 8. Key files

| Purpose | Path |
|---------|------|
| Production migration workflow | `.github/workflows/hr-production-migration.yml` |
| Migration 021 | `src/hr/migrations/021_ai_retrieval_version_integrity.sql` (SHA256 `f59d6717…f72c`) |
| Migration state query | `scripts/021-migration-state.sql` |
| Coverage manifest (code) | `src/hr/knowledge/coverage-manifest.ts` |
| Coverage manifest (doc) | `docs/HR-MVP-Coverage-Manifest.md` |
| Offline acceptance tests | `src/hr/__tests__/coverage-acceptance.test.ts` |
| Publication status (read-only) | `scripts/coverage-publication-status.sql` |
| Live acceptance (gated) | `scripts/coverage-acceptance-live.ts` |
| Verification plan | `docs/C8X-107BT-A-QA3-Database-Verification-Plan.md` |
