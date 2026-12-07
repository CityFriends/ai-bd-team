# HR Knowledge System — Project Handover

**Updated:** 2026-12-07 (PR #19 merged)
**Launch target:** 2026-12-15 (employee rollout). Full 38-page knowledge coverage is mandatory MVP scope.
**Working branch:** `dev/c8x-107bt-a-qa3-version-preservation`
**Authoritative roadmap:** [`docs/HR-ROADMAP.md`](HR-ROADMAP.md)

---

## 1. Milestone completed (2026-12-07)

| Item | Result | Evidence |
|------|--------|----------|
| PR #19 workflow-only merge | ✓ MERGED `acd1b64` | Diff byte-identical to reviewed head `5de1f68`; one-time CI exception (owner-authorized) |
| No Railway deployment after merge | ✓ VERIFIED | `fftc-hr` still `bea1f741` (`f0818c4`); `ai-bd-team` still `9c137ded` (`a9148bd`); checked 14 min after merge |
| `hr-production` restricted to `main` | ✓ | Custom deployment branch policy `main` |
| Pinned migration identity | ✓ preserved | `91ec6fca9166059b43d9e5b8563c1d9eee0f08e8` / SHA256 `f59d6717…f72c` |
| INC-001 containment | ✓ app removed and verified | Roadmap § INC-001 |

**Status definitions:** C8X-107BT-A-QA3 is CI_VERIFIED. The workflow is merged. Migration 021 is **NOT applied** (not DEPLOYED).

## 2. Next authorization gate

**Production dry run of migration 021 (read-only).** These come first, in order:

| # | Action | Owner | Reference |
|---|--------|-------|-----------|
| 1 | Add **required reviewers** to `hr-production`. It currently has **none**. | Owner | Verification plan § Owner instructions A |
| 2 | Review and authorize merging **[PR #20](https://github.com/CityFriends/ai-bd-team/pull/20)** (Supabase root CA). Without it the dry run fails at TLS, safely. | Owner | Verification plan § Dry-run blocker |
| 3 | Add the `HR_PRODUCTION_DATABASE_URL` **environment** secret | Owner | § Owner instructions B |
| 4 | Run `scripts/021-migration-state.sql` and expect `PRE_021` | Owner | § Owner instructions C |
| 5 | Authorize and dispatch the dry run from `main` | Owner | § Owner instructions D |

Then: migration 021 execution (separate authorization), then migration 022 (separate authorization), then coverage extraction by group (separate authorization per group).

## 3. Work prepared on the branch (not deployed)

| Workstream | Deliverable | Tests |
|------------|-------------|-------|
| GAP-01 | 2-entry targeted synonym fix in `src/hr/llm/keyword-extractor.ts` | 11 regression tests; 38/38 pages route correctly |
| RISK-02 | `stagePageVersion` in `src/hr/notion/sync-engine.ts`: single bulk upsert, all errors checked, count verified before the hash advances, repairs partial versions | 11 tests |
| RISK-01 | `src/hr/knowledge/coverage-approval.ts` preflight and tripwire; migration 022 + rollback | 13 tests; 022 verified on local Postgres (4/4) |
| C8X-107BK | Coverage pipeline: `scripts/coverage-pipeline.ts` (resolve, extract, review, approve) | 7 tests |
| DEF-001 | Fail-closed `app_mention` guard, branch `dev/def-001-app-mention-fail-closed` @ `7872865` | 8 tests |
| Workflow TLS | PR #20 (draft) | actionlint; step simulated |

**DEF-001 deploy prerequisite:** set `SLACK_CHANNEL_ID` on `ai-bd-team` in the same change. Without it, the fail-closed guard ignores every @mention in every channel.

## 4. Issue register

| ID | Status | Next action |
|----|--------|-------------|
| SEC-001 | Scripts remediated; key exposure confirmed; **rotation pending authorization** | § 5 rotation plan |
| INC-001 | Contained. Confidentiality assessment **OPEN** | Retrieve LLM provider usage logs for around 2026-12-01 (BD logs keep only about 25 hours) |
| DEF-001 | Fix prepared | Authorize merge and deploy together with `SLACK_CHANNEL_ID` |
| DEF-002 | Open: `message` handler has no channel isolation for bot mentions and active-thread replies | Scope the fix after DEF-001 |
| GAP-01 | Fixed in code, not deployed | Deploys with the next authorized HR release |
| RISK-01 | Mitigated (application); 022 prepared | Authorize 022 after 021 |
| RISK-02 | Mitigated (application); DB staging RPC is future work | Keep sync off; extract only through the leased pipeline |
| FIND-01 | `main` has no branch protection or rulesets | Owner decision |
| FIND-02 | `hr-production` has no required reviewers | Owner action (gate item 1) |
| FIND-03 | Workflow has no root CA for `verify-full` | PR #20 |
| FIND-04 | BD persistence inactive since 2026-04-10 (BD defect, not HR) | Separate BD investigation |

## 5. SEC-001 rotation plan (prepared, NOT executed)

**Credential:** HR Supabase `vzrlnshdxrupukzhfllf`, legacy JWT `service_role` (issued 2026-10-22, expires 2036-10-22), fingerprint `sha256:45efb44a6d36`. **It is the live key in Railway `fftc-hr` → `HR_SUPABASE_SERVICE_KEY`.**

**Exposure:** 7 local scripts (now remediated); 7 unreachable local git blobs (never pushed); 6 local Claude Code transcripts; displayed twice in a 2026-12-07 session, so it was sent to the model API. Not in git history, GitHub, PRs, shell history, or CI.

**Consumers:**

| Consumer | Uses this key | Impact of revocation |
|----------|---------------|----------------------|
| Railway `fftc-hr` (`HR_SUPABASE_SERVICE_KEY`) | **Yes** | HR app admin and DB operations fail until updated |
| Railway `ai-bd-team` | No (has BD Supabase only) | None |
| GitHub Actions secrets | No (`RAILWAY_TOKEN` only) | None |
| Retrieval (`HR_READER_DATABASE_URL`, `hr_reader` role) | No (Postgres password) | None |
| Local operator scripts | Yes, through env vars after remediation | Update local env |
| HR anon key / Supabase Auth | Not used by HR code | — |

**Procedure.** It needs authorization and a maintenance window. `fftc-hr` must be redeployed to pick up the new key, which is itself a deployment needing authorization.
1. Supabase → project `vzrlnshdxrupukzhfllf` → **Settings → API Keys** → create a new **secret key** (`sb_secret_…`). Don't rotate the JWT secret: that invalidates every legacy key at once with no overlap.
2. In a staging check, confirm `@supabase/supabase-js` ^2.47 works with the `sb_secret_` key against the HR project. A local read-only call is enough.
3. Railway `fftc-hr` → update `HR_SUPABASE_SERVICE_KEY` to the new key. That triggers a rebuild and redeploy, which needs authorization; autodeploy from git stays disabled.
4. Verify: `fftc-hr` healthy (`/health`), one pilot DM question answered, and HR logs free of auth errors.
5. Supabase → **API Keys** → **disable the legacy JWT-based API keys** (anon and service_role). The HR code uses neither anon nor Supabase Auth.
6. Verify the old key is rejected with a single request that expects 401. Record the result, never the key.
7. Optional cleanup after rotation: purge the 7 unreachable blobs (`git reflog expire --expire-unreachable=now --all && git gc --prune=now`). This also deletes 145 unreachable commits, so check them for lost work first.

**Recovery:** if step 4 fails, set `HR_SUPABASE_SERVICE_KEY` back to the previous value (still valid until step 5), which triggers a redeploy, and investigate. After step 5, recovery means re-enabling the legacy keys in the same dashboard screen. Do not do this unless the outage outweighs the exposure.

## 6. Constraints (unchanged)

No production migration, application deployment, content approval, synchronization, employee access expansion, or BD application change without the applicable authorization. `HR_NOTION_SYNC_ENABLED=false` and `HR_APPROVAL_ACTIONS_ENABLED=false` on `fftc-hr` (verified 2026-12-07).

## 7. Decisions recorded

| Decision | Record |
|----------|--------|
| Migration SQL pinned to approved SHA; dispatch from `main` only | `DESIGN_DECISIONS.md` § 16 |
| 38-page coverage mandatory; one group per page | § 17 |
| Page version staging must be complete before the hash advances (RISK-02) | § 18 |
| Coverage approvals go through the RISK-01 guard; 022 preserves future approvals | § 19 |

## 8. Key files

| Purpose | Path |
|---------|------|
| Production migration workflow | `.github/workflows/hr-production-migration.yml` (on `main`) |
| Migration state query | `scripts/021-migration-state.sql` |
| Migration 022 + rollback + test | `src/hr/migrations/022_preserve_future_approvals.sql`, `scripts/022-rollback.sql`, `scripts/022-database-test.sql`, `scripts/022-local-db-verification.sh` |
| Coverage manifest / pipeline / approval guard | `src/hr/knowledge/coverage-manifest.ts`, `coverage-pipeline.ts`, `coverage-approval.ts` |
| Coverage CLI | `scripts/coverage-pipeline.ts` |
| Acceptance | `scripts/coverage-publication-status.sql`, `scripts/coverage-acceptance-live.ts` |
| Verification plan | `docs/C8X-107BT-A-QA3-Database-Verification-Plan.md` |
| Coverage manifest (doc) | `docs/HR-MVP-Coverage-Manifest.md` |
