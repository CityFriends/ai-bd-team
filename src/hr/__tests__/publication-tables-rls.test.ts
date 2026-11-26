/**
 * Publication Tables RLS Security Tests
 *
 * C8X-107BT-A Security Regression Tests (Migration 020)
 *
 * Verifies that migration 020 for publication lifecycle tables:
 * 1. Revokes privileges from PUBLIC, anon, authenticated, hr_reader
 * 2. Grants access only to service_role
 * 3. Enables RLS with deny policies
 * 4. Is idempotent and safely repeatable
 */

import { describe, it, expect } from 'vitest';
import * as fs from 'fs';
import * as path from 'path';

const MIGRATION_PATH = path.join(
  import.meta.dirname,
  '..',
  'migrations',
  '020_publication_tables_rls.sql'
);

const TABLES = [
  'hr_compensation_batches',
  'hr_compensation_batch_entries',
  'hr_publication_queue',
  'hr_notification_outbox',
  'hr_sync_leases',
];

describe('Migration 020: Publication Tables RLS', () => {
  const migrationSql = fs.readFileSync(MIGRATION_PATH, 'utf-8');

  describe('Preflight Verification', () => {
    it('checks that all 5 target tables exist', () => {
      expect(migrationSql).toContain('PREFLIGHT');
      for (const table of TABLES) {
        expect(migrationSql).toContain(`'${table}'`);
      }
    });
  });

  describe('Privilege Revocation', () => {
    for (const table of TABLES) {
      it(`revokes from PUBLIC on ${table}`, () => {
        expect(migrationSql).toContain(`REVOKE ALL ON TABLE public.${table} FROM PUBLIC`);
      });

      it(`revokes from anon on ${table}`, () => {
        expect(migrationSql).toContain(`REVOKE ALL ON TABLE public.${table} FROM anon`);
      });

      it(`revokes from authenticated on ${table}`, () => {
        expect(migrationSql).toContain(`REVOKE ALL ON TABLE public.${table} FROM authenticated`);
      });

      it(`revokes from hr_reader on ${table}`, () => {
        expect(migrationSql).toContain(`REVOKE ALL ON TABLE public.${table} FROM hr_reader`);
      });
    }
  });

  describe('Service Role Access', () => {
    for (const table of TABLES) {
      it(`grants service_role access to ${table}`, () => {
        expect(migrationSql).toContain(`GRANT ALL ON TABLE public.${table} TO service_role`);
      });
    }
  });

  describe('RLS Enablement', () => {
    for (const table of TABLES) {
      it(`enables RLS on ${table}`, () => {
        expect(migrationSql).toContain(`ALTER TABLE public.${table} ENABLE ROW LEVEL SECURITY`);
      });
    }
  });

  describe('RLS Policies', () => {
    it('creates service_role policies for all tables', () => {
      // Count policies that grant service_role access with USING (true)
      const serviceRolePolicies = migrationSql.match(/TO service_role USING \(true\)/g);
      expect(serviceRolePolicies).not.toBeNull();
      expect(serviceRolePolicies!.length).toBe(5); // One per table
    });

    it('creates deny policies for anon on all tables', () => {
      // Count policies that deny anon with USING (false)
      const anonDenyPolicies = migrationSql.match(/TO anon USING \(false\)/g);
      expect(anonDenyPolicies).not.toBeNull();
      expect(anonDenyPolicies!.length).toBe(5); // One per table
    });

    it('creates deny policies for authenticated on all tables', () => {
      // Count policies that deny authenticated with USING (false)
      const authDenyPolicies = migrationSql.match(/TO authenticated USING \(false\)/g);
      expect(authDenyPolicies).not.toBeNull();
      expect(authDenyPolicies!.length).toBe(5); // One per table
    });

    it('makes policies idempotent with DROP IF EXISTS', () => {
      const dropStatements = migrationSql.match(/DROP POLICY IF EXISTS/g) || [];
      expect(dropStatements.length).toBeGreaterThanOrEqual(15); // 3 policies × 5 tables
    });
  });

  describe('Verification Block', () => {
    it('verifies RLS is enabled on all tables', () => {
      expect(migrationSql).toContain('relrowsecurity');
    });

    it('verifies privilege revocation with has_table_privilege', () => {
      expect(migrationSql).toContain('has_table_privilege');
    });

    it('fails if verification does not pass', () => {
      expect(migrationSql).toContain('Migration 020 verification FAILED');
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

  describe('Policy Naming Convention', () => {
    it('uses consistent hr_ prefix for all policies', () => {
      const policies = migrationSql.match(/CREATE POLICY "hr_[^"]+"/g) || [];
      expect(policies.length).toBe(15); // 3 policies per table × 5 tables
    });
  });

  describe('Schema Qualification', () => {
    it('uses public schema for all table references', () => {
      for (const table of TABLES) {
        expect(migrationSql).toContain(`public.${table}`);
      }
    });
  });
});

describe('Migration 011 Existing Protections', () => {
  it('migration 011 revokes from anon and authenticated', () => {
    const migration011Path = path.join(
      import.meta.dirname,
      '..',
      '..',
      '..',
      'supabase',
      'hr-migrations',
      '011_hr_publication_lifecycle.sql'
    );
    const migration011 = fs.readFileSync(migration011Path, 'utf-8');

    // Verify REVOKE statements exist
    expect(migration011).toContain('REVOKE ALL ON TABLE public.hr_publication_queue FROM anon');
    expect(migration011).toContain('REVOKE ALL ON TABLE public.hr_compensation_batches FROM anon');
    expect(migration011).toContain(
      'REVOKE ALL ON TABLE public.hr_compensation_batch_entries FROM anon'
    );
    expect(migration011).toContain('REVOKE ALL ON TABLE public.hr_sync_leases FROM anon');
    expect(migration011).toContain('REVOKE ALL ON TABLE public.hr_notification_outbox FROM anon');
  });

  it('RLS in migration 020 is defense-in-depth, not primary protection', () => {
    // This test documents that REVOKE/GRANT is the primary protection
    // RLS adds defense-in-depth
    const migrationSql = fs.readFileSync(MIGRATION_PATH, 'utf-8');
    expect(migrationSql).toContain('defense-in-depth');
  });
});

describe('Compensation Tables Coverage', () => {
  it('migration 020 covers hr_compensation_batches', () => {
    const migrationSql = fs.readFileSync(MIGRATION_PATH, 'utf-8');
    expect(migrationSql).toContain('hr_compensation_batches');
    expect(migrationSql).toContain('REVOKE ALL ON TABLE public.hr_compensation_batches');
    expect(migrationSql).toContain(
      'ALTER TABLE public.hr_compensation_batches ENABLE ROW LEVEL SECURITY'
    );
  });

  it('migration 020 covers hr_compensation_batch_entries', () => {
    const migrationSql = fs.readFileSync(MIGRATION_PATH, 'utf-8');
    expect(migrationSql).toContain('hr_compensation_batch_entries');
    expect(migrationSql).toContain('REVOKE ALL ON TABLE public.hr_compensation_batch_entries');
    expect(migrationSql).toContain(
      'ALTER TABLE public.hr_compensation_batch_entries ENABLE ROW LEVEL SECURITY'
    );
  });
});
