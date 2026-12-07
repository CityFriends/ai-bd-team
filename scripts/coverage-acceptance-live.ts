/**
 * HR MVP Full Knowledge Coverage — Live Page-by-Page Retrieval Acceptance
 *
 * Runs every acceptance question in COVERAGE_MANIFEST through the production
 * retrieval path (retrieveForUser → hr_reader pool → hr_retrieve_knowledge_v3)
 * and checks that the expected page is the top citation.
 *
 * SAFETY
 *   - Requires explicit authorization: HR_ACCEPTANCE_LIVE_AUTHORIZED=C8X-107BK
 *   - Uses only the least-privilege hr_reader pool (no service key)
 *   - No content, approval, or sync mutation. Note: hr_retrieve_knowledge_v3
 *     writes hr_audit_events rows when personalized pages are returned (by
 *     design, audit-before-return). The 38 coverage pages are expected to be
 *     employee_safe, in which case no audit rows are written.
 *   - Sequential queries (one RPC batch at a time)
 *   - Must NOT run during sync or approval activity (RISK-02)
 *
 * USAGE
 *   HR_ACCEPTANCE_LIVE_AUTHORIZED=C8X-107BK \
 *   HR_READER_DATABASE_URL=... \
 *   HR_IDENTITY_SIGNING_SECRET=... \
 *   HR_ACCEPTANCE_SLACK_USER_ID=<pilot user Slack ID> \
 *   npx tsx scripts/coverage-acceptance-live.ts [--group BATCH_A] [--json out.json]
 *
 * Exit code 0 only if every non-gap question passes.
 */
import { writeFileSync } from 'fs';
import { createHRReaderPool } from '../src/hr/database/hr-client.js';
import { retrieveForUser } from '../src/hr/notion/retrieval.js';
import {
  COVERAGE_MANIFEST,
  GROUP_ORDER,
  type ProcessingGroup,
} from '../src/hr/knowledge/coverage-manifest.js';

const AUTH_TOKEN = 'C8X-107BK';

function arg(name: string): string | undefined {
  const i = process.argv.indexOf(name);
  return i >= 0 ? process.argv[i + 1] : undefined;
}

function requireEnv(name: string): string {
  const v = process.env[name];
  if (!v) {
    console.error(`Missing required environment variable: ${name}`);
    process.exit(2);
  }
  return v;
}

interface CaseResult {
  group: ProcessingGroup;
  title: string;
  question: string;
  knownGap: boolean;
  pass: boolean;
  top3: string[];
  error: string | null;
}

async function main(): Promise<void> {
  if (process.env.HR_ACCEPTANCE_LIVE_AUTHORIZED !== AUTH_TOKEN) {
    console.error(
      `Refusing to run: set HR_ACCEPTANCE_LIVE_AUTHORIZED=${AUTH_TOKEN} after project owner authorization.`
    );
    process.exit(2);
  }

  const readerUrl = requireEnv('HR_READER_DATABASE_URL');
  const signingSecret = requireEnv('HR_IDENTITY_SIGNING_SECRET');
  const slackUserId = requireEnv('HR_ACCEPTANCE_SLACK_USER_ID');
  const groupFilter = arg('--group') as ProcessingGroup | undefined;
  const jsonOut = arg('--json');

  if (groupFilter && !GROUP_ORDER.includes(groupFilter)) {
    console.error(`Unknown group: ${groupFilter}. Valid: ${GROUP_ORDER.join(', ')}`);
    process.exit(2);
  }

  // retrieveForUser is gated on HR_AI_ENABLED; scope it to this process only.
  process.env.HR_AI_ENABLED = 'true';

  const pool = createHRReaderPool(readerUrl);
  const results: CaseResult[] = [];

  try {
    for (const group of GROUP_ORDER) {
      if (groupFilter && group !== groupFilter) continue;
      console.log(`\n── ${group} ──`);
      for (const page of COVERAGE_MANIFEST.filter((p) => p.group === group)) {
        for (const question of page.acceptanceQuestions) {
          const r = await retrieveForUser(pool, signingSecret, question, slackUserId);
          const titles: string[] = [];
          for (const c of r.chunks) {
            if (!titles.includes(c.citation.title)) titles.push(c.citation.title);
            if (titles.length === 3) break;
          }
          const pass = r.error === null && titles[0] === page.title;
          results.push({
            group,
            title: page.title,
            question,
            knownGap: Boolean(page.knownGap),
            pass,
            top3: titles,
            error: r.error,
          });
          const mark = pass ? 'PASS' : page.knownGap ? 'GAP ' : 'FAIL';
          console.log(
            `  ${mark}  ${page.title}  ←  "${question}"  top3=${JSON.stringify(titles)}${r.error ? ` error=${r.error}` : ''}`
          );
        }
      }
    }
  } finally {
    await pool.end();
  }

  const failures = results.filter((r) => !r.pass && !r.knownGap);
  const gaps = results.filter((r) => !r.pass && r.knownGap);
  console.log(
    `\nSUMMARY: ${results.length} questions, ${results.filter((r) => r.pass).length} pass, ${failures.length} fail, ${gaps.length} known gap`
  );

  if (jsonOut) {
    writeFileSync(jsonOut, JSON.stringify({ runAt: new Date().toISOString(), results }, null, 2));
    console.log(`Results written to ${jsonOut}`);
  }

  process.exit(failures.length === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error('Acceptance run failed:', err instanceof Error ? err.message : err);
  process.exit(1);
});
