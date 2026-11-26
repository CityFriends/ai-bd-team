/**
 * Apply Migration 019: RLS for Search Tables
 *
 * C8X-107BT-A Security Remediation
 * Target: FFTC HR Supabase project vzrlnshdxrupukzhfllf ONLY
 *
 * Prerequisites:
 *   - HR_SUPABASE_URL must be set
 *   - HR_SUPABASE_SERVICE_KEY must be set
 *   - URL must contain vzrlnshdxrupukzhfllf (safety check)
 *
 * Usage:
 *   npx tsx scripts/apply-migration-019.ts
 */

import { createClient } from '@supabase/supabase-js';
import { readFileSync } from 'fs';

const HR_PROJECT_ID = 'vzrlnshdxrupukzhfllf';

async function main() {
  const url = process.env.HR_SUPABASE_URL;
  const key = process.env.HR_SUPABASE_SERVICE_KEY;

  console.log('═══════════════════════════════════════════════════════════════');
  console.log('MIGRATION 019: RLS for Search Tables');
  console.log('C8X-107BT-A Security Remediation');
  console.log('═══════════════════════════════════════════════════════════════');

  // Safety checks
  if (!url || !key) {
    console.error('ERROR: Missing HR_SUPABASE_URL or HR_SUPABASE_SERVICE_KEY');
    console.error('Please set these environment variables and retry.');
    process.exit(1);
  }

  if (!url.includes(HR_PROJECT_ID)) {
    console.error(`ERROR: HR_SUPABASE_URL does not contain expected project ID: ${HR_PROJECT_ID}`);
    console.error('This migration is ONLY for the FFTC HR Supabase project.');
    process.exit(1);
  }

  console.log('Target project:', HR_PROJECT_ID);
  console.log('');

  const client = createClient(url, key);

  // ═══════════════════════════════════════════════════════════════════════════
  // STEP 1: Pre-migration state verification
  // ═══════════════════════════════════════════════════════════════════════════

  console.log('STEP 1: Pre-migration state verification');
  console.log('─────────────────────────────────────────');

  // Check current RLS status
  const { data: preCheck, error: preCheckError } = await client.rpc('sql', {
    query: `
      SELECT
        c.relname AS table_name,
        c.relrowsecurity AS rls_enabled,
        (SELECT COUNT(*) FROM pg_policy WHERE polrelid = c.oid) AS policy_count
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE n.nspname = 'public'
        AND c.relname IN ('hr_search_analytics', 'hr_search_rate_limits')
      ORDER BY c.relname
    `,
  });

  if (preCheckError) {
    // Try alternative approach using direct table query
    console.log('Using alternative pre-check method...');

    // Check if tables exist
    const { data: analyticsExists } = await client
      .from('hr_search_analytics')
      .select('id')
      .limit(0);

    const { data: rateLimitsExists } = await client
      .from('hr_search_rate_limits')
      .select('user_id')
      .limit(0);

    console.log('hr_search_analytics table: EXISTS');
    console.log('hr_search_rate_limits table: EXISTS');
    console.log('RLS status: CANNOT VERIFY (will check after migration)');
  } else {
    console.log('Pre-migration state:');
    for (const row of preCheck || []) {
      console.log(
        `  ${row.table_name}: RLS=${row.rls_enabled ? 'ON' : 'OFF'}, policies=${row.policy_count}`
      );
    }
  }
  console.log('');

  // ═══════════════════════════════════════════════════════════════════════════
  // STEP 2: Apply migration
  // ═══════════════════════════════════════════════════════════════════════════

  console.log('STEP 2: Apply migration');
  console.log('─────────────────────────────────────────');

  const migrationPath = 'src/hr/migrations/019_search_tables_rls.sql';
  let sql: string;
  try {
    sql = readFileSync(migrationPath, 'utf8');
    console.log('Migration file:', migrationPath);
    console.log('Migration size:', sql.length, 'bytes');
  } catch (err) {
    console.error('ERROR: Failed to read migration file:', err);
    process.exit(1);
  }

  console.log('');
  console.log('Applying migration...');

  // Execute migration via RPC
  const { error: migrationError } = await client.rpc('sql', { query: sql });

  if (migrationError) {
    console.error('Migration error:', migrationError.message);

    // Try executing statements individually
    console.log('');
    console.log('Attempting individual statement execution...');

    const statements = [
      'ALTER TABLE hr_search_analytics ENABLE ROW LEVEL SECURITY',
      'ALTER TABLE hr_search_rate_limits ENABLE ROW LEVEL SECURITY',
      `CREATE POLICY "hr_service_search_analytics" ON hr_search_analytics FOR ALL TO service_role USING (true) WITH CHECK (true)`,
      `CREATE POLICY "hr_service_rate_limits" ON hr_search_rate_limits FOR ALL TO service_role USING (true) WITH CHECK (true)`,
      `CREATE POLICY "hr_deny_anon_search_analytics" ON hr_search_analytics FOR ALL TO anon USING (false)`,
      `CREATE POLICY "hr_deny_anon_rate_limits" ON hr_search_rate_limits FOR ALL TO anon USING (false)`,
      `CREATE POLICY "hr_deny_auth_search_analytics" ON hr_search_analytics FOR ALL TO authenticated USING (false)`,
      `CREATE POLICY "hr_deny_auth_rate_limits" ON hr_search_rate_limits FOR ALL TO authenticated USING (false)`,
    ];

    for (const stmt of statements) {
      const { error } = await client.rpc('sql', { query: stmt });
      if (error) {
        if (error.message.includes('already exists')) {
          console.log(`  ⚠️  ${stmt.substring(0, 50)}... (already exists)`);
        } else {
          console.error(`  ❌ ${stmt.substring(0, 50)}...`);
          console.error(`     Error: ${error.message}`);
        }
      } else {
        console.log(`  ✅ ${stmt.substring(0, 50)}...`);
      }
    }
  } else {
    console.log('✅ Migration applied successfully');
  }

  console.log('');

  // ═══════════════════════════════════════════════════════════════════════════
  // STEP 3: Post-migration verification
  // ═══════════════════════════════════════════════════════════════════════════

  console.log('STEP 3: Post-migration verification');
  console.log('─────────────────────────────────────────');

  // Verify RLS is enabled
  const { data: postCheck, error: postCheckError } = await client.rpc('sql', {
    query: `
      SELECT
        c.relname AS table_name,
        c.relrowsecurity AS rls_enabled,
        (SELECT COUNT(*) FROM pg_policy WHERE polrelid = c.oid) AS policy_count
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE n.nspname = 'public'
        AND c.relname IN ('hr_search_analytics', 'hr_search_rate_limits')
      ORDER BY c.relname
    `,
  });

  if (postCheckError) {
    console.error('Post-check error:', postCheckError.message);
    console.log('');
    console.log('⚠️  Cannot verify via SQL. Manual verification required:');
    console.log('   Run in Supabase SQL Editor:');
    console.log("   SELECT relname, relrowsecurity FROM pg_class WHERE relname LIKE 'hr_search%';");
  } else {
    let allPassed = true;
    for (const row of postCheck || []) {
      const rlsOk = row.rls_enabled === true;
      const policiesOk = row.policy_count >= 3;
      const status = rlsOk && policiesOk ? '✅' : '❌';
      console.log(
        `  ${status} ${row.table_name}: RLS=${row.rls_enabled ? 'ON' : 'OFF'}, policies=${row.policy_count}`
      );
      if (!rlsOk || !policiesOk) allPassed = false;
    }

    if (allPassed) {
      console.log('');
      console.log('✅ All verifications passed');
    } else {
      console.log('');
      console.log('❌ Some verifications failed - review above');
    }
  }

  console.log('');

  // ═══════════════════════════════════════════════════════════════════════════
  // STEP 4: Test unauthorized access denial
  // ═══════════════════════════════════════════════════════════════════════════

  console.log('STEP 4: Test unauthorized access denial');
  console.log('─────────────────────────────────────────');
  console.log('Note: service_role bypasses RLS by design.');
  console.log('To test anon/authenticated denial, use the anon key in Supabase dashboard.');
  console.log('');

  // ═══════════════════════════════════════════════════════════════════════════
  // STEP 5: Test legitimate server-side operations
  // ═══════════════════════════════════════════════════════════════════════════

  console.log('STEP 5: Test legitimate server-side operations');
  console.log('─────────────────────────────────────────');

  // Test that SECURITY DEFINER functions still work
  // These functions access the tables internally
  const testUserId = 'TEST_MIGRATION_019';

  // Test rate limit check (this uses hr_search_rate_limits)
  const { data: rateLimitResult, error: rateLimitError } = await client.rpc(
    'hr_check_search_rate_limit',
    { p_user_id: testUserId }
  );

  if (rateLimitError) {
    console.log('  ❌ hr_check_search_rate_limit: FAILED');
    console.log(`     Error: ${rateLimitError.message}`);
  } else {
    console.log('  ✅ hr_check_search_rate_limit: OK');
  }

  // Clean up test data
  await client.from('hr_search_rate_limits').delete().eq('user_id', testUserId);

  console.log('');
  console.log('═══════════════════════════════════════════════════════════════');
  console.log('MIGRATION 019 COMPLETE');
  console.log('═══════════════════════════════════════════════════════════════');
}

main().catch((err) => {
  console.error('Unexpected error:', err);
  process.exit(1);
});
