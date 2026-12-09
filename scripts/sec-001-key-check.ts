/**
 * SEC-001 key check: a single read-only request with the key in
 * HR_SUPABASE_SERVICE_KEY against HR_SUPABASE_URL.
 *
 * Never prints the key. It prints only the key type (legacy JWT or sb_secret)
 * and a 12-character SHA-256 fingerprint, which matches the fingerprints
 * recorded in docs/HR-ROADMAP.md.
 *
 *   npx tsx scripts/sec-001-key-check.ts --expect accept   # replacement key
 *   npx tsx scripts/sec-001-key-check.ts --expect reject   # exposed key after revocation
 *
 * Supply the key without echoing it or saving it to shell history, e.g.:
 *   read -rs HR_SUPABASE_SERVICE_KEY && export HR_SUPABASE_SERVICE_KEY
 * or copy the key in the dashboard and add --clipboard (macOS pbpaste; the
 * key is never echoed, and whitespace/newlines from copying are trimmed).
 * Read-only: one HEAD count on hr_knowledge_pages. No writes.
 */
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { createClient } from '@supabase/supabase-js';

const EXPECTED_PROJECT_REF = 'vzrlnshdxrupukzhfllf';

function fail(msg: string): never {
  console.error(`FAIL: ${msg}`);
  process.exit(1);
}

const expectArg = process.argv[process.argv.indexOf('--expect') + 1];
if (expectArg !== 'accept' && expectArg !== 'reject') fail('usage: --expect accept|reject');

const url = process.env.HR_SUPABASE_URL ?? '';
const fromClipboard = process.argv.includes('--clipboard');
const key = (
  fromClipboard
    ? execFileSync('pbpaste', { encoding: 'utf8' })
    : (process.env.HR_SUPABASE_SERVICE_KEY ?? '')
).trim();
if (!url) fail('HR_SUPABASE_URL must be set');
if (!key) fail(fromClipboard ? 'clipboard is empty' : 'HR_SUPABASE_SERVICE_KEY is empty');
if (new URL(url).hostname !== `${EXPECTED_PROJECT_REF}.supabase.co`) {
  fail(`HR_SUPABASE_URL is not the HR project (${EXPECTED_PROJECT_REF})`);
}

const kind = key.startsWith('sb_secret_')
  ? 'sb_secret'
  : key.startsWith('eyJ')
    ? 'legacy-JWT'
    : 'unknown';
const fp = createHash('sha256').update(key).digest('hex').slice(0, 12);
console.log(`key type: ${kind}  fingerprint: sha256:${fp}`);
if (kind === 'unknown') {
  fail(
    `unrecognized key format (length ${key.length}; expected a key starting with eyJ or sb_secret_)`
  );
}

const client = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
const { count, error, status } = await client
  .from('hr_knowledge_pages')
  .select('id', { count: 'exact', head: true });

const accepted = !error && status === 200;
console.log(accepted ? `accepted (HTTP ${status}, pages=${count})` : `rejected (HTTP ${status})`);

if (expectArg === 'accept' && !accepted) fail('expected the key to be accepted');
if (expectArg === 'reject' && accepted) fail('expected the key to be rejected');
console.log(`PASS: key ${expectArg}ed as expected`);
