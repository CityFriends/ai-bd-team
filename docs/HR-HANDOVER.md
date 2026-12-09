# HR Knowledge System — Project Handover

**Updated:** 2026-12-09 (PR #20 verified; release candidate CI_VERIFIED)
**Launch target:** 2026-12-15 (employee rollout). Full 38-page knowledge coverage is mandatory MVP scope.
**Working branch:** `dev/c8x-107bt-a-qa3-version-preservation`
**Authoritative roadmap:** [`docs/HR-ROADMAP.md`](HR-ROADMAP.md) § Current Execution Status

---

## 1. State (2026-12-09)

| Item | Status | Evidence |
|------|--------|----------|
| PR #20 (Supabase root CA) | VERIFIED; **awaiting owner merge authorization** | Roadmap § PR #20 Verification |
| Release candidate `6cf52b8` | IMPLEMENTATION_COMPLETE + CI_VERIFIED (run 48385247865). Not merged, applied or deployed. | Roadmap § Release Candidate |
| Migration 021 | PRE_021. Workflow merged, not executed. | — |
| Migration 022 | CI-verified on top of 021, 7 of 7 stages. Not applied. | Run 48385247865 |
| Operational switches | `HR_NOTION_SYNC_ENABLED=false`, `HR_APPROVAL_ACTIONS_ENABLED=false` (re-verified 2026-12-09) | Railway `fftc-hr` |
| Railway | `fftc-hr` `bea1f741` (`f0818c4`), `ai-bd-team` `9c137ded` (`a9148bd`). Both unchanged since 2026-12-07. | `railway deployment list` |
| Coverage | Queue prepared, 13 approval decisions. FIND-05 count discrepancy needs an owner decision. | [`HR-Owner-Approval-Queue.md`](HR-Owner-Approval-Queue.md) |
| DEF-002 | Fix prepared: `dev/def-002-message-channel-isolation` @ `8baef6c` (on top of DEF-001 `7872865`). 14 new tests plus 8 DEF-001 tests pass. Not merged or deployed. | § 7 below |

## 2. Gate sequence (each step needs its own authorization)

| # | Action | Who | Blocks |
|---|--------|-----|--------|
| 1 | Authorize the PR #20 merge (CI exception: same pre-existing lint and Prettier failures as `main`). Claude marks it ready, merges it, and confirms that neither Railway service deploys. | Owner → Claude | 4 |
| 2 | Configure `hr-production` required reviewers, turn off admin bypass, and set up the § 6 protection. Claude then verifies through the API and runs a gate test. | Owner, then Claude | 4 |
| 3 | SEC-001 rotation (§ 5). Do it **before any HR app code reaches `main`.** | Owner (dashboards) + Claude (verification) | Coverage (G4) |
| 4 | Add the `HR_PRODUCTION_DATABASE_URL` environment secret, **only after step 2 is verified**. Run `021-migration-state.sql` and expect PRE_021. Confirm a backup or PITR exists. Authorize and dispatch the dry run. | Owner | 021 execution |
| 5 | Authorize 021 execution, then 022, then the release merge and `fftc-hr` deploy | Owner | Coverage |
| 6 | Coverage per group, U01–U13 | Owner | Rollout |

## 3. Release candidate

The release is commit `6cf52b8`, `src/` tree `1f64908d`. It contains 021 (approved), 022 + rollback, RISK-02 `stagePageVersion`, the RISK-01 approval guard, the coverage pipeline and the GAP-01 fix. Evidence: the DB CI run, 1,309 passing HR tests, and the same 5 non-HR full-suite failures as `main`. The roadmap § Release Candidate has the full table.

## 4. Issue register

| ID | Status | Next action |
|----|--------|-------------|
| SEC-001 | Live `fftc-hr` key = exposed key (fp `45efb44a6d36`, legacy JWT), confirmed 2026-12-09 | § 5 |
| INC-001 | Contained. Confidentiality assessment **OPEN** | LLM provider usage logs for around 2026-12-01 |
| DEF-001 / DEF-002 | Fixes prepared on BD branches. Separate BD security workstream. | § 7 |
| GAP-01 / RISK-01 / RISK-02 | In release candidate | Gate 5 |
| FIND-01 / FIND-02 | Unprotected `main`; no reviewers | § 6 |
| FIND-03 | PR #20 | Gate 1 |
| FIND-04 | BD persistence inactive since 2026-04-10 | Separate BD investigation |
| FIND-05 | 26/12 vs 28/10 batch/individual count | Owner decision (queue § 0) |

## 5. SEC-001 coordinated rotation procedure

**Credential:** HR Supabase `vzrlnshdxrupukzhfllf`, legacy JWT `service_role`, fp `sha256:45efb44a6d36`. Treat it as exposed.

**Consumers (verified 2026-12-09):**

| Consumer | Uses key | Notes |
|----------|----------|-------|
| Railway `fftc-hr` `HR_SUPABASE_SERVICE_KEY` | **Yes** (fp matches the exposed key) | The only deployed consumer |
| Railway `ai-bd-team` | No | No `HR_*` variables |
| GitHub Actions | No | Repo secret `RAILWAY_TOKEN` only. `hr-production` has no secrets yet. |
| `hr_reader` / shadow reader / migration workflow | No | Postgres role passwords, not API keys |
| Local operator scripts | Yes, via env | Owner updates the local env afterwards |
| Inside the database (pg_cron, webhooks, Vault) | **Unverified.** Read-only check in step 0 | |

**Compatibility of the replacement (`sb_secret_…` secret API key):**
- `@supabase/supabase-js` 2.93.3 is installed (lockfile) and supports secret keys.
- HR code passes the key only to `createClient(url, key)` (`src/hr/database/hr-client.ts:67`). It does no JWT parsing, has no `Authorization` header code and does not use Supabase Auth.
- Secret keys map to the `service_role` Postgres role, so RLS and grants behave identically.
- The only JWT-parsing code (`src/commissioning/denise-preflight-inference.ts`) reads the BD key, not the HR key.

**Deployment constraint:** a Railway variable change redeploys `fftc-hr`. `main` app code equals the deployed `f0818c4`, so the redeploy cannot ship unreviewed HR changes whichever commit Railway builds. Keep it that way: no HR app merge before rotation.

**Procedure.** Never paste the key into chat, a terminal argument, a file or a commit.

0. **Pre-checks** (owner, read-only, in the SQL editor). These count matches without showing values:
   ```sql
   SELECT (SELECT count(*) FROM pg_extension WHERE extname='pg_cron') AS pg_cron,
          (SELECT count(*) FROM pg_extension WHERE extname='pg_net')  AS pg_net;
   -- if pg_cron = 1:
   SELECT count(*) FROM cron.job WHERE command ILIKE '%eyJhbGci%' OR command ILIKE '%service_role%';
   -- database webhooks:
   SELECT count(*) FROM pg_trigger WHERE tgname NOT LIKE 'RI_%' AND pg_get_triggerdef(oid) ILIKE '%http_request%';
   ```
   All counts should be 0. Also check that Dashboard → Edge Functions is empty. Confirm both switches are `false` and no sync or approval is running. Claude records the `fftc-hr` deployment ID.
1. **Create** (owner): Supabase → Project Settings → **API Keys** → Secret keys → **Create new secret key** (name `fftc-hr-2026-12`). Do **not** rotate the JWT secret.
2. **Validate before use** (owner, local):
   ```
   read -rs HR_SUPABASE_SERVICE_KEY && export HR_SUPABASE_SERVICE_KEY
   npx tsx scripts/sec-001-key-check.ts --expect accept
   ```
   Expected output: `key type: sb_secret`, `accepted (HTTP 200…)`, `PASS`. Record the fingerprint only.
3. **Configure** (owner, **deployment authorization required**): Railway → `fftc-hr` → Variables → `HR_SUPABASE_SERVICE_KEY` → new value. Review the staged diff: only that variable changes. Deploy. Do not change any other variable. Git autodeploy stays disabled.
4. **Verify** (Claude + owner):
   - The new deployment is `SUCCESS`.
   - The deployed commit is still `f0818c4`.
   - The live variable's fingerprint equals the step-2 fingerprint. It is computed without printing.
   - `/health` is OK.
   - Logs over 15 minutes show no `Invalid API key`, 401 or PGRST errors.
   - The owner asks one pilot DM question and gets a cited answer.
5. **Revoke** (owner, only after step 4 passes): Supabase → API Keys → Legacy API keys → **Disable JWT-based API keys**. This disables the legacy `anon` and `service_role` keys together. HR uses neither of them after step 3.
6. **Confirm revocation:** run `scripts/sec-001-key-check.ts --expect reject` with the old key (from the owner's local env), or confirm that the dashboard shows the legacy keys disabled. Then repeat the step 4 health check.
7. **Clean up** (owner): replace the key in local env files. The old key in transcripts and the 7 unreachable git blobs becomes harmless once revoked. Purging the blobs stays optional (it would also delete 145 unreachable commits).

**Recovery:**

| Failure point | Recovery |
|---------------|----------|
| Step 2 fails | Delete the new secret key and create another. Nothing is deployed. |
| Step 4 fails (before revocation) | Set `HR_SUPABASE_SERVICE_KEY` back to the legacy `service_role` value, still shown under Legacy API keys, and redeploy. This needs the same authorization. The old key remains exposed, so retry promptly. |
| Problem after step 5 | Prefer fixing forward with a new secret key. Re-enabling legacy keys is a single toggle in the same screen, and also restores the exposed key. Use it only if an outage outweighs the exposure. |
| New key exposed | Delete it in API Keys. Each secret key can be revoked individually. |

## 6. FIND-01 minimum repository protection proposal

**Findings (API, 2026-12-09):**
- `main` has no branch protection and 0 rulesets.
- The repo is **public**, on a personal account with a single admin collaborator.
- `hr-production`: branch policy `main` only, **`can_admins_bypass=true`**, no required reviewers.
- Actions: default `GITHUB_TOKEN` permission is **write**, and Actions can approve PRs.
- The repo-level `RAILWAY_TOKEN` secret is unused by any workflow.

**Risk:** the environment trusts whatever workflow file is on `main`. Anything that can push to `main` can change the migration workflow before a dispatch. That includes:
- the owner's token;
- an agent session using it;
- a workflow on any branch holding a write `GITHUB_TOKEN`.

**Proposed minimum.** Every item is owner-applied. Claude will not change repository settings.

| # | Control | Setting | Effect on BD |
|---|---------|---------|--------------|
| P1 | Ruleset `protect-main` on `refs/heads/main` | Restrict deletions; block force pushes; require a pull request before merging with **0 required approvals** (a sole maintainer cannot self-approve); **no** required status checks, since CI is red on `main` for pre-existing reasons; bypass list empty | Direct pushes to `main` stop and changes go through a PR merge. Services, CI and Railway are unaffected. |
| P2 | `hr-production` | Required reviewer = owner; **turn off "Allow administrators to bypass"**; keep branch policy `main` | None. Only the HR migration workflow uses this environment. |
| P3 | Actions → General | Workflow permissions **Read repository contents**; untick "Allow GitHub Actions to create and approve pull requests" | None: `ci.yml` and `hr-database-verification.yml` only read |
| P4 | Approved workflow revision | After the PR #20 merge, record the approved `main` SHA and the workflow blob SHA in the roadmap. Before approving any `hr-production` run, the reviewer confirms that the run's commit equals that SHA, or that `git diff <approved> <run-sha> -- .github/workflows/hr-production-migration.yml` is empty. | None |

Optional, not in the minimum: delete the unused `RAILWAY_TOKEN` after confirming nothing external reads it, and pin `actions/checkout` to a SHA.

**Verification before the DB secret is introduced (Claude, read-only):**
1. `GET environments/hr-production` shows `required_reviewers` = owner and `can_admins_bypass=false`.
2. `GET rules/branches/main` shows the deletion, non_fast_forward and pull_request rules.
3. `GET actions/permissions/workflow` shows `read` and `false`.
4. Gate test: dispatch `dry_run=true` from `main`. The run must show **Waiting for review**, and the owner **rejects** it. This proves the gate with no secret present.

## 7. BD security workstream (separate from the HR release)

| Item | Branch / commit | Tests | Deploy prerequisite |
|------|-----------------|-------|---------------------|
| DEF-001 `app_mention` fail-closed | `dev/def-001-app-mention-fail-closed` @ `7872865` | 8 | Set `SLACK_CHANNEL_ID` on `ai-bd-team` in the same change |
| DEF-002 `message` handler isolation | `dev/def-002-message-channel-isolation` @ `8baef6c` (contains DEF-001) | 14 new + 8. `src/live` 22/22. Full suite has only the 5 known failures. | Same, plus verify that every BD agent bot ID is in `AGENT_SLACK_IDS`, because unknown bots are now ignored |

What DEF-002 gates:
- bot @mentions, active-thread replies and the "hey team" trigger outside the BD channel;
- DMs;
- edit, delete and join subtypes;
- self-messages and unknown bots.

Rejections log the reason only, never message text. Still unguarded, for a follow-up review: slash commands, reaction listeners and button actions (`src/live/slash-commands.ts`, `feedback-listener.ts`, `button-handlers.ts`). These branches are not merged or deployed as part of the HR release.

## 8. Constraints (unchanged)

No production migration, application deployment, content approval, synchronization, employee access expansion, or BD application change without the applicable authorization.

## 9. Decisions recorded

| Decision | Record |
|----------|--------|
| Migration SQL pinned to approved SHA; dispatch from `main` only | `DESIGN_DECISIONS.md` § 16 |
| 38-page coverage mandatory; one group per page | § 17 |
| Page version staging must be complete before the hash advances (RISK-02) | § 18 |
| Coverage approvals go through the RISK-01 guard; 022 preserves future approvals | § 19 |
| SEC-001: replace with an individually revocable secret key; never rotate the JWT secret | § 20 |
| FIND-01: minimum protection = PR-only `main`, no admin bypass, read-only token, revision check | § 21 |

## 10. Key files

| Purpose | Path |
|---------|------|
| Production migration workflow | `.github/workflows/hr-production-migration.yml` (on `main`) |
| Migration state query | `scripts/021-migration-state.sql` |
| Migration 022 + rollback + test | `src/hr/migrations/022_preserve_future_approvals.sql`, `scripts/022-rollback.sql`, `scripts/022-database-test.sql`, `scripts/022-local-db-verification.sh` |
| Coverage manifest / pipeline / approval guard | `src/hr/knowledge/coverage-manifest.ts`, `coverage-pipeline.ts`, `coverage-approval.ts` |
| Coverage CLI | `scripts/coverage-pipeline.ts` |
| Acceptance | `scripts/coverage-publication-status.sql`, `scripts/coverage-acceptance-live.ts` |
| Migration 022 CI stage / permissions test | `.github/workflows/hr-database-verification.yml`, `scripts/022-permissions-test.sql` |
| SEC-001 key check (read-only) | `scripts/sec-001-key-check.ts` |
| Owner approval queue | `docs/HR-Owner-Approval-Queue.md` |
| Verification plan | `docs/C8X-107BT-A-QA3-Database-Verification-Plan.md` |
| Coverage manifest (doc) | `docs/HR-MVP-Coverage-Manifest.md` |
