/**
 * Search Tables RLS Security Tests
 *
 * C8X-107BT-A Security Regression Tests
 *
 * Verifies that hr_search_analytics and hr_search_rate_limits tables:
 * 1. Have RLS enabled
 * 2. Have deny policies for anon and authenticated
 * 3. SECURITY DEFINER functions still work correctly
 *
 * These tests verify the migration SQL structure. Live database tests
 * require the HR_SUPABASE_* environment variables.
 */

import { describe, it, expect } from 'vitest';
import * as fs from 'fs';
import * as path from 'path';

const MIGRATION_PATH = path.join(
  import.meta.dirname,
  '..',
  'migrations',
  '019_search_tables_rls.sql'
);

describe('Migration 019: Search Tables RLS', () => {
  const migrationSql = fs.readFileSync(MIGRATION_PATH, 'utf-8');

  describe('RLS Enablement', () => {
    it('enables RLS on hr_search_analytics', () => {
      expect(migrationSql).toContain('ALTER TABLE hr_search_analytics ENABLE ROW LEVEL SECURITY');
    });

    it('enables RLS on hr_search_rate_limits', () => {
      expect(migrationSql).toContain('ALTER TABLE hr_search_rate_limits ENABLE ROW LEVEL SECURITY');
    });
  });

  describe('Service Role Policies', () => {
    it('creates service_role policy for hr_search_analytics', () => {
      expect(migrationSql).toMatch(
        /CREATE POLICY.*hr_service_search_analytics.*ON hr_search_analytics/s
      );
      expect(migrationSql).toMatch(/hr_service_search_analytics.*TO service_role.*USING \(true\)/s);
    });

    it('creates service_role policy for hr_search_rate_limits', () => {
      expect(migrationSql).toMatch(
        /CREATE POLICY.*hr_service_rate_limits.*ON hr_search_rate_limits/s
      );
      expect(migrationSql).toMatch(/hr_service_rate_limits.*TO service_role.*USING \(true\)/s);
    });
  });

  describe('Anon Deny Policies', () => {
    it('creates deny policy for anon on hr_search_analytics', () => {
      expect(migrationSql).toMatch(
        /CREATE POLICY.*hr_deny_anon_search_analytics.*ON hr_search_analytics/s
      );
      expect(migrationSql).toMatch(/hr_deny_anon_search_analytics.*TO anon.*USING \(false\)/s);
    });

    it('creates deny policy for anon on hr_search_rate_limits', () => {
      expect(migrationSql).toMatch(
        /CREATE POLICY.*hr_deny_anon_rate_limits.*ON hr_search_rate_limits/s
      );
      expect(migrationSql).toMatch(/hr_deny_anon_rate_limits.*TO anon.*USING \(false\)/s);
    });
  });

  describe('Authenticated Deny Policies', () => {
    it('creates deny policy for authenticated on hr_search_analytics', () => {
      expect(migrationSql).toMatch(
        /CREATE POLICY.*hr_deny_auth_search_analytics.*ON hr_search_analytics/s
      );
      expect(migrationSql).toMatch(
        /hr_deny_auth_search_analytics.*TO authenticated.*USING \(false\)/s
      );
    });

    it('creates deny policy for authenticated on hr_search_rate_limits', () => {
      expect(migrationSql).toMatch(
        /CREATE POLICY.*hr_deny_auth_rate_limits.*ON hr_search_rate_limits/s
      );
      expect(migrationSql).toMatch(/hr_deny_auth_rate_limits.*TO authenticated.*USING \(false\)/s);
    });
  });

  describe('Verification Block', () => {
    it('includes verification that checks RLS is enabled', () => {
      expect(migrationSql).toContain('relrowsecurity');
      expect(migrationSql).toContain("'hr_search_analytics'");
      expect(migrationSql).toContain("'hr_search_rate_limits'");
    });

    it('fails if RLS not enabled', () => {
      expect(migrationSql).toContain('RLS not enabled');
    });

    it('fails if policies missing', () => {
      expect(migrationSql).toContain('Expected 3 policies per table');
    });
  });

  describe('Rollback Plan', () => {
    it('includes rollback instructions', () => {
      expect(migrationSql).toContain('ROLLBACK PLAN');
      expect(migrationSql).toContain('DROP POLICY IF EXISTS');
      expect(migrationSql).toContain('DISABLE ROW LEVEL SECURITY');
    });
  });

  describe('Security Model Consistency', () => {
    it('follows the same pattern as 003_hr_security.sql', () => {
      // Pattern: service_role USING (true), anon USING (false), authenticated USING (false)
      const serviceRolePolicies = migrationSql.match(/TO service_role USING \(true\)/g) || [];
      const anonDenyPolicies = migrationSql.match(/TO anon USING \(false\)/g) || [];
      const authDenyPolicies = migrationSql.match(/TO authenticated USING \(false\)/g) || [];

      expect(serviceRolePolicies.length).toBe(2); // One per table
      expect(anonDenyPolicies.length).toBe(2); // One per table
      expect(authDenyPolicies.length).toBe(2); // One per table
    });
  });
});

describe('Search Tables Security Architecture', () => {
  it('search tables are accessed only via SECURITY DEFINER functions', () => {
    // These tables should not be directly accessed by application code
    // They are accessed via:
    // - hr_search_knowledge() for search + analytics
    // - hr_check_search_rate_limit() for rate limiting
    // - hr_search_analytics_summary() for admin reporting

    const migration017 = fs.readFileSync(
      path.join(import.meta.dirname, '..', 'migrations', '017_keyword_search.sql'),
      'utf-8'
    );

    // Verify SECURITY DEFINER is used
    expect(migration017).toContain('SECURITY DEFINER');

    // Verify functions access the tables internally
    expect(migration017).toContain('INSERT INTO hr_search_analytics');
    expect(migration017).toContain('FROM hr_search_rate_limits');
    expect(migration017).toContain('INSERT INTO hr_search_rate_limits');
    expect(migration017).toContain('UPDATE hr_search_rate_limits');
  });

  it('no direct grants to hr_reader on search tables', () => {
    const migration017 = fs.readFileSync(
      path.join(import.meta.dirname, '..', 'migrations', '017_keyword_search.sql'),
      'utf-8'
    );

    // Verify hr_reader does NOT get direct table access
    // (it accesses via SECURITY DEFINER functions)
    expect(migration017).not.toMatch(/GRANT.*ON hr_search_analytics TO hr_reader/);
    expect(migration017).not.toMatch(/GRANT.*ON hr_search_rate_limits TO hr_reader/);
  });
});
