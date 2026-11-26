/**
 * Search Tables RLS Security Tests
 *
 * C8X-107BT-A Security Regression Tests
 *
 * Verifies that migration 019 for hr_search_analytics and hr_search_rate_limits:
 * 1. Revokes privileges from PUBLIC, anon, authenticated, hr_reader
 * 2. Grants access only to service_role
 * 3. Enables RLS with deny policies
 * 4. Verifies SECURITY DEFINER function security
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

  describe('Preflight Verification', () => {
    it('checks that target tables exist before proceeding', () => {
      expect(migrationSql).toContain('PREFLIGHT');
      expect(migrationSql).toContain("'hr_search_analytics'");
      expect(migrationSql).toContain("'hr_search_rate_limits'");
    });
  });

  describe('Privilege Revocation', () => {
    it('revokes from PUBLIC on hr_search_analytics', () => {
      expect(migrationSql).toContain('REVOKE ALL ON TABLE public.hr_search_analytics FROM PUBLIC');
    });

    it('revokes from anon on hr_search_analytics', () => {
      expect(migrationSql).toContain('REVOKE ALL ON TABLE public.hr_search_analytics FROM anon');
    });

    it('revokes from authenticated on hr_search_analytics', () => {
      expect(migrationSql).toContain(
        'REVOKE ALL ON TABLE public.hr_search_analytics FROM authenticated'
      );
    });

    it('revokes from hr_reader on hr_search_analytics', () => {
      expect(migrationSql).toContain(
        'REVOKE ALL ON TABLE public.hr_search_analytics FROM hr_reader'
      );
    });

    it('revokes from PUBLIC on hr_search_rate_limits', () => {
      expect(migrationSql).toContain(
        'REVOKE ALL ON TABLE public.hr_search_rate_limits FROM PUBLIC'
      );
    });

    it('revokes from anon on hr_search_rate_limits', () => {
      expect(migrationSql).toContain('REVOKE ALL ON TABLE public.hr_search_rate_limits FROM anon');
    });
  });

  describe('Service Role Access', () => {
    it('grants service_role access to hr_search_analytics', () => {
      expect(migrationSql).toContain(
        'GRANT ALL ON TABLE public.hr_search_analytics TO service_role'
      );
    });

    it('grants service_role access to hr_search_rate_limits', () => {
      expect(migrationSql).toContain(
        'GRANT ALL ON TABLE public.hr_search_rate_limits TO service_role'
      );
    });
  });

  describe('RLS Enablement', () => {
    it('enables RLS on hr_search_analytics', () => {
      expect(migrationSql).toContain(
        'ALTER TABLE public.hr_search_analytics ENABLE ROW LEVEL SECURITY'
      );
    });

    it('enables RLS on hr_search_rate_limits', () => {
      expect(migrationSql).toContain(
        'ALTER TABLE public.hr_search_rate_limits ENABLE ROW LEVEL SECURITY'
      );
    });
  });

  describe('RLS Policies', () => {
    it('creates service_role policy for hr_search_analytics', () => {
      expect(migrationSql).toMatch(
        /CREATE POLICY.*hr_service_search_analytics.*ON public\.hr_search_analytics/s
      );
    });

    it('creates deny policy for anon on hr_search_analytics', () => {
      expect(migrationSql).toMatch(
        /CREATE POLICY.*hr_deny_anon_search_analytics.*ON public\.hr_search_analytics/s
      );
    });

    it('creates deny policy for authenticated on hr_search_analytics', () => {
      expect(migrationSql).toMatch(
        /CREATE POLICY.*hr_deny_auth_search_analytics.*ON public\.hr_search_analytics/s
      );
    });

    it('makes policies idempotent with DROP IF EXISTS', () => {
      expect(migrationSql).toContain('DROP POLICY IF EXISTS');
    });
  });

  describe('SECURITY DEFINER Function Audit', () => {
    it('audits hr_search_knowledge function security', () => {
      expect(migrationSql).toContain('hr_search_knowledge');
      expect(migrationSql).toContain('SECURITY DEFINER FUNCTION AUDIT');
    });

    it('audits hr_check_search_rate_limit function security', () => {
      expect(migrationSql).toContain('hr_check_search_rate_limit');
    });

    it('audits hr_search_analytics_summary function security', () => {
      expect(migrationSql).toContain('hr_search_analytics_summary');
    });

    it('checks for search_path configuration', () => {
      expect(migrationSql).toContain('search_path');
    });
  });

  describe('Verification Block', () => {
    it('verifies RLS is enabled', () => {
      expect(migrationSql).toContain('relrowsecurity');
    });

    it('verifies privilege revocation with has_table_privilege', () => {
      expect(migrationSql).toContain('has_table_privilege');
    });

    it('fails if verification does not pass', () => {
      expect(migrationSql).toContain('Migration 019 verification FAILED');
    });
  });

  describe('Rollback Plan', () => {
    it('includes rollback instructions', () => {
      expect(migrationSql).toContain('ROLLBACK PLAN');
      expect(migrationSql).toContain('DROP POLICY IF EXISTS');
      expect(migrationSql).toContain('DISABLE ROW LEVEL SECURITY');
    });

    it('notes that REVOKE is preserved on rollback', () => {
      expect(migrationSql).toContain('Rollback keeps REVOKE in place');
    });
  });

  describe('Schema Qualification', () => {
    it('uses public schema for all table references', () => {
      // Count public.hr_search references to ensure schema qualification
      const publicRefs = migrationSql.match(/public\.hr_search/g) || [];
      expect(publicRefs.length).toBeGreaterThan(10);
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
