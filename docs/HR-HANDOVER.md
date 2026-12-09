# HR Knowledge System — Project Handover

**Updated:** 2026-12-09 22:30 UTC (SEC-001 verification FAILED; extraction completeness fail-closed; owner source review recorded)
**Launch target:** 2026-12-15 (employee rollout). Full 38-page knowledge coverage is mandatory MVP scope.
**Working branch:** `dev/c8x-107bt-a-qa3-version-preservation`
**Authoritative roadmap:** [`docs/HR-ROADMAP.md`](HR-ROADMAP.md) § Current Execution Status

---

## 1. State (2026-12-09 23:11 UTC): READY FOR DRY RUN

| Item | Status |
|------|--------|
| Migration 021 | **PRE_021** (23:11 UTC). **Ready for the read-only dry run.** |
| Pre-021 baseline | Approvals 90/41/1/15/33; 41 pages active; 57 approved versions; 114/114 approved chunks. Approvals digest `096a9b558bba273ae80382cf49434376`; approved-chunks digest `5087103808cc2dc3498f73e1585c528e`. The same query after 021 must match exactly. |
| Backup | 2026-12-09 13:13 UTC (PITR status not reported) |
| `hr-production` | Secret `HR_PRODUCTION_DATABASE_URL` present (env-scoped); required reviewer CityFriends; no admin bypass; `main` only |
| Switches | Both `false` (23:11 UTC) |
| SEC-001 | REMEDIATED — FINAL REVOCATION VERIFICATION PENDING. Management API check returned HTTP 401 (inconclusive). Non-blocking. |
| Release candidate | `6cf52b8` + `b479829` + `0a622ea`. Ready; not merged or deployed. |

## 2. Next owner actions (after dry run attempt 1 failed on the DB password)

1. **Get a working password.** Use the current database password if you know it.
   - Otherwise: Supabase → project `vzrlnshdxrupukzhfllf` → Project Settings → Database → **Reset database password**. Use a long **letters-and-digits-only** password so it needs no URL encoding.
   - A reset affects only the `postgres` user. `fftc-hr` uses the API key and the `hr_reader`/shadow roles; BD is a different project.
2. **Build the URI.** Supabase → **Connect** → **Session pooler**. Copy the URI and replace `[YOUR-PASSWORD]` **including the brackets**.
   - Expected format: `postgresql://postgres.vzrlnshdxrupukzhfllf:<password>@aws-1-us-west-2.pooler.supabase.com:5432/postgres`, with nothing after `/postgres`.
3. **Pre-check locally** so no failed run is wasted. The URI is never echoed:
   ```
   curl -so /tmp/sb-ca.crt https://supabase-downloads.s3-ap-southeast-1.amazonaws.com/prod/ssl/prod-ca-2021.crt
   read -rs DBURL && PGSSLROOTCERT=/tmp/sb-ca.crt psql "$DBURL?sslmode=verify-full" -Atc "select current_user, ssl from pg_stat_ssl where pid=pg_backend_pid()"; unset DBURL
   ```
   Expected output: `postgres|t`.
4. GitHub → Settings → Environments → `hr-production` → `HR_PRODUCTION_DATABASE_URL` → **Update** with the same URI.
5. Re-dispatch: Actions → HR Production Migration 021 → Run workflow → `main`, `dry_run` ✓. Approve the gate only for `f449ba2`. Send Claude the run ID.

### Postgres password reset: dependency check (2026-12-09 23:17 UTC, read-only)

| Source | Uses the `postgres` user password? |
|--------|-------------------------------------|
| Railway `fftc-hr` | No. `HR_READER_DATABASE_URL` uses `hr_reader`; `HR_SHADOW_READER_DATABASE_URL` uses `hr_shadow_reader`; the API uses the `sb_secret` key. |
| Railway `ai-bd-team` | No HR database URL |
| Railway `caring-beauty` (qori: 3 services × 2 envs, 16–51 vars each) | No reference to the HR project |
| GitHub | Only `hr-production`/`HR_PRODUCTION_DATABASE_URL`, the secret being fixed. Repo secret: `RAILWAY_TOKEN` only. |
| Live sessions (`pg_stat_activity`) | `postgres`: 1 session, the `pg_net` background worker. It is internal and does not authenticate with a password. Other sessions: `authenticator` (PostgREST), `pgbouncer` and `supabase_admin` (cron, exporter) are Supabase-managed roles, not affected. `hr_shadow_reader` is this check. |
| Local `.env` / shell env | No HR postgres-user URL |
| Repo code | None. `scripts/verify-hr-reader.ts` contains placeholder fixture URLs only. Two untracked local scripts (`retire-inaccessible-roots.ts` reads `HR_DATABASE_URL`; `inspect-hr-rls-security.ts` reads `HR_SUPABASE_DATABASE_URL`) take a URL from the environment at run time. Neither is set anywhere. |
| Not visible to Claude | Owner-side tools such as DB GUI clients, password managers or saved connections. The owner confirms. |

Conclusion: no application or service depends on the current `postgres` password. A reset affects only manual owner connections.

## 3. Release candidate

The release is commit `6cf52b8`, `src/` tree `1f64908d`. It contains 021 (approved), 022 + rollback, RISK-02 `stagePageVersion`, the RISK-01 approval guard, the coverage pipeline and the GAP-01 fix. Evidence: the DB CI run, 1,309 passing HR tests, and the same 5 non-HR full-suite failures as `main`. The roadmap § Release Candidate has the full table.

## 4. Issue register

| ID | Status | Next action |
|----|--------|-------------|
| SEC-001 | Live `fftc-hr` key = exposed key (fp `45efb44a6d36`, legacy JWT), confirmed 2026-12-09 | § 5 |
| INC-001 | Contained. Confidentiality assessment **OPEN** | LLM provider usage logs for around 2026-12-01 |
| DEF-001 / DEF-002 | Fixes prepared on BD branches. Separate BD security workstream. | § 7 |
| GAP-01 / RISK-01 / RISK-02 | In release candidate | Gate 5 |
| FIND-01 / FIND-02 | ✓ Configured | § 6 |
| FIND-03 | ✓ PR #20 merged | — |
| FIND-04 | BD persistence inactive since 2026-04-10 | Separate BD investigation |
| FIND-05 | ✓ 26/12 (`b479829`) | — |
| DEF-003 | BD slash/reaction/button isolation gaps | § 7 |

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

**Implications of disabling legacy keys:** it disables **both** the legacy `anon` and the legacy `service_role` key for project `vzrlnshdxrupukzhfllf`.
- HR code uses neither of them after step 3, and HR uses no Supabase Auth or browser client.
- The BD project is a different Supabase project and is unaffected.
- The Supabase dashboard and the Postgres role passwords (`hr_reader`, shadow reader, migration DB URL) are unaffected.
- Anything that step 0 or the dashboard reveals as using the legacy keys must move to the new key first.

**Approved production version:** the redeploy must run `f0818c4`. That is the current `fftc-hr` deployment, and its app code is identical to `main` `f449ba2`. Claude checks the new deployment's commit in step 4. If Railway built a different commit, Claude checks that its app code is identical to `f0818c4` (only workflow or doc files may differ). If the app code differs, revert immediately with Railway → Rollback to `bea1f741`.

**Deployment constraint:** a Railway variable change redeploys `fftc-hr`. `main` app code equals the deployed `f0818c4`, so the redeploy cannot ship unreviewed HR changes whichever commit Railway builds. Keep it that way: no HR app merge before rotation.

**Procedure.** Never paste the key into chat, a terminal argument, a file or a commit.

0. **Pre-checks** (owner, read-only, in the SQL editor): run **`scripts/sec-001-dependency-check.sql`**. It is a single `BEGIN READ ONLY … ROLLBACK` query that returns counts only. It covers pg_cron, triggers and webhooks, function bodies, role settings and Vault, and was tested locally to catch a planted key. Every `legacy_jwt_*` / `service_role_*` row must be 0 or NULL. If `http_triggers_total` is above 0, check Database → Webhooks headers. The essentials, for reference:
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

**Completion steps (2026-12-09). Done at 22:28–22:38 UTC except the owner reject test in step 6:**

1. Supabase → confirm the URL shows project **`vzrlnshdxrupukzhfllf`** → Project Settings → **API Keys** → **Secret keys**. Confirm a new secret key exists. If it doesn't, create one (`fftc-hr-2026-12`).
2. Validate it locally. The key is never echoed:
   ```
   export HR_SUPABASE_URL=https://vzrlnshdxrupukzhfllf.supabase.co
   read -rs HR_SUPABASE_SERVICE_KEY && export HR_SUPABASE_SERVICE_KEY
   npx tsx scripts/sec-001-key-check.ts --expect accept     # expect: key type sb_secret … PASS
   unset HR_SUPABASE_SERVICE_KEY
   ```
3. Railway → project → service **`fftc-hr`** → **Variables** → `HR_SUPABASE_SERVICE_KEY` → paste the new key → save.
   - Railway stages the change. A banner shows **"Apply 1 change"** / **Deploy**. Confirm that it lists **only** this variable, then click **Deploy**.
   - Wait until the new deployment is **Active**.
   - If no banner appeared, the value was not changed.
4. Tell Claude. Claude verifies:
   - the variable is type `sb_secret` and its fingerprint is not `45efb44a6d36`;
   - the new deployment is SUCCESS on commit `f0818c4`;
   - `/health` returns 200;
   - logs show no auth errors;
   - the live key is accepted (`railway run … --expect accept`).
5. Only after step 4 passes: Supabase → API Keys → **Legacy API keys** → **Disable JWT-based API keys** → confirm.
6. Confirm revocation:
   - **Owner (definitive):** using the exposed key from the Legacy tab or your old local env, run `npx tsx scripts/sec-001-key-check.ts --expect reject`. Expected: `rejected` … `PASS`.
   - The credential-free probe proved **inconclusive**: the forged key returns the same 401 before and after the disable. The owner test is the definitive check.
   - **Claude:** `fftc-hr` `/health` returns 200 again, and the live key is still accepted.

**Recovery:**

| Failure point | Recovery |
|---------------|----------|
| Step 2 fails | Delete the new secret key and create another. Nothing is deployed. |
| Step 4 fails (before revocation) | Set `HR_SUPABASE_SERVICE_KEY` back to the legacy `service_role` value, still shown under Legacy API keys, and redeploy. This needs the same authorization. The old key remains exposed, so retry promptly. |
| Problem after step 5 | Prefer fixing forward with a new secret key. Re-enabling legacy keys is a single toggle in the same screen, and also restores the exposed key. Use it only if an outage outweighs the exposure. |
| New key exposed | Delete it in API Keys. Each secret key can be revoked individually. |

## 6. FIND-01 repository protection (CONFIGURED 2026-12-09)

Applied and verified through the API. Details, evidence and residual risk are in roadmap § FIND-01 Configuration.

- Ruleset `protect-main`: PR required, no force push, no deletion, no bypass actors.
- Actions token: read-only; Actions cannot approve PRs.
- `hr-production`: required reviewer CityFriends; admin bypass off; `main` only.

Rollback snapshots of the previous settings were taken before the change.

**Approved workflow revision:** `main` `f449ba2`, workflow blob `6df22da`. Approve an `hr-production` run only if its commit is `f449ba2`, or if the workflow file is unchanged since `f449ba2`.

**Governance rule:** Claude never approves or rejects `hr-production` deployments. Recommended: give agent sessions a fine-grained token with no Environments, Deployments, Actions or Administration write access.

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

Rejections log the reason only, never message text.

**DEF-003 (recorded 2026-12-09, open):** slash commands, reaction listeners and button actions have no channel isolation (`src/live/slash-commands.ts`, `feedback-listener.ts`, `button-handlers.ts`). No BD change is authorized. These branches are not merged or deployed as part of the HR release.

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
| SEC-001 key check / dependency SQL (read-only) | `scripts/sec-001-key-check.ts`, `scripts/sec-001-dependency-check.sql` |
| Owner approval queue | `docs/HR-Owner-Approval-Queue.md` |
| Verification plan | `docs/C8X-107BT-A-QA3-Database-Verification-Plan.md` |
| Coverage manifest (doc) | `docs/HR-MVP-Coverage-Manifest.md` |
