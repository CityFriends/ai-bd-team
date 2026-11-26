/**
 * HR Database Security Inspection — READ ONLY
 *
 * C8X-107BT-A Security Audit
 * Target: FFTC HR Supabase project vzrlnshdxrupukzhfllf
 *
 * Inspects:
 *   - RLS status on all hr_* tables
 *   - Grants for anon, authenticated, service_role, hr_reader
 *   - Existing RLS policies
 *   - Actual read/write exposure for each role
 *
 * This script performs NO modifications — read-only inspection.
 */

import pg from 'pg';

const { Pool } = pg;

// FFTC HR Supabase project
const HR_PROJECT_ID = 'vzrlnshdxrupukzhfllf';

interface TableSecurityInfo {
  tableName: string;
  rlsEnabled: boolean;
  rlsForced: boolean;
  grants: {
    role: string;
    privileges: string[];
  }[];
  policies: {
    policyName: string;
    permissive: string;
    roles: string[];
    cmd: string;
    qual: string | null;
    withCheck: string | null;
  }[];
}

interface SecurityReport {
  projectId: string;
  inspectedAt: string;
  tables: TableSecurityInfo[];
  exposureRisks: string[];
  recommendations: string[];
}

async function inspectHRSecurity(): Promise<SecurityReport> {
  // Use service role connection for metadata inspection
  const connectionUrl = process.env.HR_SUPABASE_DATABASE_URL;
  if (!connectionUrl) {
    throw new Error('HR_SUPABASE_DATABASE_URL not set');
  }

  // Verify we're connecting to the correct project
  if (!connectionUrl.includes(HR_PROJECT_ID)) {
    throw new Error(`Connection URL does not match HR project ${HR_PROJECT_ID}`);
  }

  const pool = new Pool({
    connectionString: connectionUrl,
    ssl: { rejectUnauthorized: true },
  });

  const report: SecurityReport = {
    projectId: HR_PROJECT_ID,
    inspectedAt: new Date().toISOString(),
    tables: [],
    exposureRisks: [],
    recommendations: [],
  };

  try {
    // 1. Get all hr_* tables with RLS status
    const tablesResult = await pool.query(`
      SELECT
        c.relname AS table_name,
        c.relrowsecurity AS rls_enabled,
        c.relforcerowsecurity AS rls_forced
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE n.nspname = 'public'
        AND c.relkind = 'r'
        AND c.relname LIKE 'hr_%'
      ORDER BY c.relname
    `);

    console.log(`\n${'═'.repeat(70)}`);
    console.log('HR DATABASE SECURITY INSPECTION');
    console.log(`Project: ${HR_PROJECT_ID}`);
    console.log(`Inspected: ${report.inspectedAt}`);
    console.log(`${'═'.repeat(70)}\n`);

    console.log(`Found ${tablesResult.rows.length} HR tables\n`);

    for (const table of tablesResult.rows) {
      const tableName = table.table_name;
      const rlsEnabled = table.rls_enabled;
      const rlsForced = table.rls_forced;

      // 2. Get grants for this table
      const grantsResult = await pool.query(
        `
        SELECT
          grantee,
          array_agg(privilege_type ORDER BY privilege_type) AS privileges
        FROM information_schema.table_privileges
        WHERE table_schema = 'public'
          AND table_name = $1
          AND grantee IN ('anon', 'authenticated', 'service_role', 'hr_reader', 'hr_shadow_reader')
        GROUP BY grantee
        ORDER BY grantee
      `,
        [tableName]
      );

      // 3. Get RLS policies for this table
      const policiesResult = await pool.query(
        `
        SELECT
          pol.polname AS policy_name,
          CASE pol.polpermissive WHEN true THEN 'PERMISSIVE' ELSE 'RESTRICTIVE' END AS permissive,
          ARRAY(
            SELECT rolname FROM pg_roles WHERE oid = ANY(pol.polroles)
          ) AS roles,
          CASE pol.polcmd
            WHEN 'r' THEN 'SELECT'
            WHEN 'a' THEN 'INSERT'
            WHEN 'w' THEN 'UPDATE'
            WHEN 'd' THEN 'DELETE'
            WHEN '*' THEN 'ALL'
          END AS cmd,
          pg_get_expr(pol.polqual, pol.polrelid) AS qual,
          pg_get_expr(pol.polwithcheck, pol.polrelid) AS with_check
        FROM pg_policy pol
        JOIN pg_class c ON c.oid = pol.polrelid
        JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE n.nspname = 'public'
          AND c.relname = $1
        ORDER BY pol.polname
      `,
        [tableName]
      );

      const tableInfo: TableSecurityInfo = {
        tableName,
        rlsEnabled,
        rlsForced,
        grants: grantsResult.rows.map((r) => ({
          role: r.grantee,
          privileges: r.privileges,
        })),
        policies: policiesResult.rows.map((r) => ({
          policyName: r.policy_name,
          permissive: r.permissive,
          roles: r.roles,
          cmd: r.cmd,
          qual: r.qual,
          withCheck: r.with_check,
        })),
      };

      report.tables.push(tableInfo);

      // Print table details
      const rlsStatus = rlsEnabled ? '✅ RLS ON' : '❌ RLS OFF';
      const forcedStatus = rlsForced ? ' (FORCED)' : '';
      console.log(`┌─ ${tableName} ${rlsStatus}${forcedStatus}`);

      if (tableInfo.grants.length > 0) {
        console.log('│  Grants:');
        for (const grant of tableInfo.grants) {
          console.log(`│    ${grant.role}: ${grant.privileges.join(', ')}`);
        }
      } else {
        console.log('│  Grants: (none)');
      }

      if (tableInfo.policies.length > 0) {
        console.log('│  Policies:');
        for (const policy of tableInfo.policies) {
          const rolesStr = policy.roles.length > 0 ? policy.roles.join(', ') : 'PUBLIC';
          console.log(`│    ${policy.policyName}: ${policy.cmd} for ${rolesStr}`);
        }
      } else if (rlsEnabled) {
        console.log('│  Policies: (none — all access denied!)');
      }

      // Identify exposure risks
      if (!rlsEnabled) {
        const hasAnonGrants = tableInfo.grants.some(
          (g) => g.role === 'anon' && g.privileges.length > 0
        );
        const hasAuthGrants = tableInfo.grants.some(
          (g) => g.role === 'authenticated' && g.privileges.length > 0
        );

        if (hasAnonGrants) {
          const risk = `${tableName}: RLS disabled + anon has grants → PUBLICLY ACCESSIBLE`;
          report.exposureRisks.push(risk);
          console.log(`│  ⚠️  RISK: ${risk}`);
        }
        if (hasAuthGrants) {
          const risk = `${tableName}: RLS disabled + authenticated has grants → ACCESSIBLE TO ANY LOGGED-IN USER`;
          report.exposureRisks.push(risk);
          console.log(`│  ⚠️  RISK: ${risk}`);
        }
      }

      console.log('└' + '─'.repeat(60));
      console.log('');
    }

    // Summary
    console.log(`${'═'.repeat(70)}`);
    console.log('SECURITY SUMMARY');
    console.log(`${'═'.repeat(70)}`);

    const tablesWithoutRLS = report.tables.filter((t) => !t.rlsEnabled);
    const tablesWithRLS = report.tables.filter((t) => t.rlsEnabled);

    console.log(`\nTables with RLS: ${tablesWithRLS.length}`);
    console.log(`Tables WITHOUT RLS: ${tablesWithoutRLS.length}`);

    if (tablesWithoutRLS.length > 0) {
      console.log('\n❌ Tables missing RLS:');
      for (const t of tablesWithoutRLS) {
        console.log(`   - ${t.tableName}`);
      }
    }

    if (report.exposureRisks.length > 0) {
      console.log('\n⚠️  EXPOSURE RISKS:');
      for (const risk of report.exposureRisks) {
        console.log(`   - ${risk}`);
      }
    } else {
      console.log('\n✅ No critical exposure risks detected');
    }

    // Generate recommendations
    for (const t of tablesWithoutRLS) {
      report.recommendations.push(
        `Enable RLS on ${t.tableName}: ALTER TABLE ${t.tableName} ENABLE ROW LEVEL SECURITY;`
      );
      report.recommendations.push(
        `Add service_role policy for ${t.tableName} to allow application access`
      );
      report.recommendations.push(
        `Add deny policies for anon/authenticated on ${t.tableName} if not needed`
      );
    }

    if (report.recommendations.length > 0) {
      console.log('\n📋 RECOMMENDATIONS:');
      for (const rec of report.recommendations) {
        console.log(`   - ${rec}`);
      }
    }

    console.log(`\n${'═'.repeat(70)}\n`);

    return report;
  } finally {
    await pool.end();
  }
}

// Run inspection
inspectHRSecurity()
  .then((report) => {
    console.log('\nInspection complete. Report generated.');
    if (report.exposureRisks.length > 0) {
      process.exit(1); // Exit with error if risks found
    }
  })
  .catch((err) => {
    console.error('Inspection failed:', err.message);
    process.exit(1);
  });
