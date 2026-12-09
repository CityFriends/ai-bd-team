/**
 * HR MVP Full Knowledge Coverage pipeline CLI (C8X-107BK)
 *
 *   resolve --group G                       read-only page resolution
 *   extract --group G [--execute]           dry-run by default (Notion read + plan)
 *   review  --group G --out packet.json     read-only review packet + manifest digest
 *   approve --packet packet.json --reviewer <admin> --digest <sha>
 *           --mode batch|individual [--page "<title>"] [--execute]
 *
 * Authorization gates (all required for writes; each is per group):
 *   extract --execute: HR_COVERAGE_EXTRACT_AUTHORIZED=C8X-107BK:<G>
 *                      HR_COVERAGE_MIGRATION_021_STATE=APPLIED
 *                      (from scripts/021-migration-state.sql)
 *   approve --execute: HR_COVERAGE_APPROVAL_AUTHORIZED=C8X-107BK:<G>
 *                      --digest must equal the packet's manifest digest
 *
 * Credentials come from the environment only: HR_SUPABASE_URL,
 * HR_SUPABASE_SERVICE_KEY, HR_NOTION_EMP. Nothing is hardcoded (SEC-001).
 * Never enables sync/approval switches or employee access.
 */
import { readFileSync, writeFileSync } from 'fs';
import { createClient } from '@supabase/supabase-js';
import { GROUP_ORDER, type ProcessingGroup } from '../src/hr/knowledge/coverage-manifest.js';
import {
  buildReviewPacket,
  extractGroup,
  planApprovalUnits,
  resolveGroup,
  type ReviewPacket,
} from '../src/hr/knowledge/coverage-pipeline.js';
import { approveCoveragePages } from '../src/hr/knowledge/coverage-approval.js';
import { createBatchManifest } from '../src/hr/notion/batch-manifest.js';

function arg(name: string): string | undefined {
  const i = process.argv.indexOf(name);
  return i >= 0 ? process.argv[i + 1] : undefined;
}
const has = (f: string) => process.argv.includes(f);
function need(name: string): string {
  const v = process.env[name];
  if (!v) fail(`Missing environment variable ${name}`);
  return v as string;
}
function fail(msg: string): never {
  console.error(`REFUSED: ${msg}`);
  process.exit(2);
}
function group(): ProcessingGroup {
  const g = arg('--group') as ProcessingGroup;
  if (!GROUP_ORDER.includes(g)) fail(`--group must be one of ${GROUP_ORDER.join(', ')}`);
  return g;
}

const db = () => createClient(need('HR_SUPABASE_URL'), need('HR_SUPABASE_SERVICE_KEY'));

async function main(): Promise<void> {
  const cmd = process.argv[2];

  if (cmd === 'resolve') {
    const { pages, issues } = await resolveGroup(db(), group());
    for (const p of pages)
      console.log(
        `OK     ${p.manifest.title}  ${p.knowledgePageId}  hash=${p.currentHash?.slice(0, 16)}`
      );
    for (const i of issues) console.log(`ISSUE  ${i.title}  ${i.issue}`);
    process.exit(issues.length ? 1 : 0);
  }

  if (cmd === 'extract') {
    const g = group();
    const execute = has('--execute');
    if (execute) {
      if (process.env.HR_COVERAGE_EXTRACT_AUTHORIZED !== `C8X-107BK:${g}`)
        fail(`set HR_COVERAGE_EXTRACT_AUTHORIZED=C8X-107BK:${g} after owner authorization`);
      if (process.env.HR_COVERAGE_MIGRATION_021_STATE !== 'APPLIED')
        fail('migration 021 must be APPLIED (run scripts/021-migration-state.sql)');
    }
    const client = db();
    const { pages, issues } = await resolveGroup(client, g);
    if (issues.length) fail(`unresolved pages: ${JSON.stringify(issues)}`);
    const report = await extractGroup(client, pages, need('HR_NOTION_EMP'), { dryRun: !execute });
    console.log(`${execute ? 'EXECUTE' : 'DRY RUN'} ${g}`);
    for (const r of report) {
      console.log(
        `${r.error ? 'FAIL ' : r.changed ? 'CHG  ' : 'SAME '} ${r.title}  chars=${r.charCount} chunks=${r.chunkCount} ` +
          `${r.previousHash?.slice(0, 12)}→${r.newHash.slice(0, 12)} depth=${r.maxDepthVisited ?? '?'}` +
          `${r.nonTextBlocks && Object.keys(r.nonTextBlocks).length ? ` NON-TEXT(check in Notion)=${JSON.stringify(r.nonTextBlocks)}` : ''}` +
          `${r.staged ? ` staged=${r.staged.status}` : ''}${r.error ? ` error=${r.error}` : ''}`
      );
    }
    process.exit(report.some((r) => r.error) ? 1 : 0);
  }

  if (cmd === 'review') {
    const g = group();
    const out = arg('--out') ?? fail('--out <file> required');
    const client = db();
    const { pages, issues } = await resolveGroup(client, g);
    if (issues.length) fail(`unresolved pages: ${JSON.stringify(issues)}`);
    const { data: today, error } = await client.rpc('hr_policy_date');
    if (error || typeof today !== 'string') fail('hr_policy_date unavailable');
    const packet = await buildReviewPacket(client, g, pages, today.slice(0, 10));
    writeFileSync(out, JSON.stringify(packet, null, 2));
    const units = planApprovalUnits(packet);
    console.log(`Review packet: ${out}`);
    console.log(`Manifest digest (reviewer attests to this): ${packet.manifest.manifestDigest}`);
    console.log(`Batch-eligible: ${units.batch.map((p) => p.title).join(', ') || '(none)'}`);
    console.log(
      `Individual: ${units.individual.map((p) => `${p.title}${p.futureApprovals ? ' [FUTURE APPROVAL]' : ''}`).join(', ') || '(none)'}`
    );
    for (const p of packet.pages.filter((x) => x.sensitiveTerms.length))
      console.log(`  ⚑ ${p.title}: ${p.sensitiveTerms.join(', ')}`);
    return;
  }

  if (cmd === 'approve') {
    const packet = JSON.parse(
      readFileSync(arg('--packet') ?? fail('--packet required'), 'utf8')
    ) as ReviewPacket;
    const reviewer = arg('--reviewer') ?? fail('--reviewer required');
    const mode = arg('--mode') as 'batch' | 'individual';
    if (mode !== 'batch' && mode !== 'individual') fail('--mode batch|individual required');
    if (arg('--digest') !== packet.manifest.manifestDigest)
      fail('--digest does not match the reviewed packet');

    const units = planApprovalUnits(packet);
    const selected =
      mode === 'batch'
        ? units.batch
        : units.individual.filter(
            (p) => p.title === (arg('--page') ?? fail('--page required for individual mode'))
          );
    if (selected.length === 0) fail('no pages selected for this mode');

    // Approval unit manifest: subset of the reviewed packet, hashes unchanged
    const unitManifest = createBatchManifest(
      selected.map((p) => ({
        knowledgePageId: p.knowledgePageId,
        notionPageId: p.notionPageId,
        title: p.title,
        contentHash: p.contentHash,
      }))
    );

    if (!has('--execute')) {
      console.log(`DRY RUN: would approve (${mode}): ${selected.map((p) => p.title).join(', ')}`);
      return;
    }
    if (process.env.HR_COVERAGE_APPROVAL_AUTHORIZED !== `C8X-107BK:${packet.group}`)
      fail(
        `set HR_COVERAGE_APPROVAL_AUTHORIZED=C8X-107BK:${packet.group} after owner authorization`
      );

    const r = await approveCoveragePages(db(), reviewer, unitManifest, selected, mode);
    if (r.issues.length) {
      for (const i of r.issues) console.log(`BLOCKED ${i.title} ${i.code}: ${i.detail}`);
      process.exit(1);
    }
    console.log(
      `Approved ${r.approved}/${selected.length}. Future approvals ${r.futureApprovalsBefore} → ${r.futureApprovalsAfter}`
    );
    console.log(
      'Next: scripts/coverage-publication-status.sql, then scripts/coverage-acceptance-live.ts'
    );
    return;
  }

  fail('usage: resolve | extract | review | approve (see header)');
}

main().catch((err) => {
  console.error('Pipeline error:', err instanceof Error ? err.message : err);
  process.exit(1);
});
