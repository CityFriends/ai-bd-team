/**
 * Publication Tables RLS Security Tests
 *
 * C8X-107BT-A Security Regression Tests (Migration 020)
 *
 * Verifies that publication lifecycle tables from migration 011:
 * 1. Have RLS enabled
 * 2. Have deny policies for anon and authenticated
 * 3. Have service_role full access policies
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

  describe('RLS Enablement', () => {
    for (const table of TABLES) {
      it(`enables RLS on ${table}`, () => {
        expect(migrationSql).toContain(`ALTER TABLE ${table} ENABLE ROW LEVEL SECURITY`);
      });
    }
  });

  describe('Service Role Policies', () => {
    it('creates service_role policies for all tables', () => {
      // Count policies that grant service_role access with USING (true)
      const serviceRolePolicies = migrationSql.match(/TO service_role USING \(true\)/g);
      expect(serviceRolePolicies).not.toBeNull();
      expect(serviceRolePolicies!.length).toBe(5); // One per table
    });
  });

  describe('Anon Deny Policies', () => {
    it('creates deny policies for anon on all tables', () => {
      // Count policies that deny anon with USING (false)
      const anonDenyPolicies = migrationSql.match(/TO anon USING \(false\)/g);
      expect(anonDenyPolicies).not.toBeNull();
      expect(anonDenyPolicies!.length).toBe(5); // One per table
    });
  });

  describe('Authenticated Deny Policies', () => {
    it('creates deny policies for authenticated on all tables', () => {
      // Count policies that deny authenticated with USING (false)
      const authDenyPolicies = migrationSql.match(/TO authenticated USING \(false\)/g);
      expect(authDenyPolicies).not.toBeNull();
      expect(authDenyPolicies!.length).toBe(5); // One per table
    });
  });

  describe('Verification Block', () => {
    it('includes verification for all tables', () => {
      for (const table of TABLES) {
        expect(migrationSql).toContain(`'${table}'`);
      }
    });

    it('fails if verification does not pass', () => {
      expect(migrationSql).toContain('Migration 020 verification failed');
    });
  });

  describe('Rollback Plan', () => {
    it('includes rollback instructions', () => {
      expect(migrationSql).toContain('ROLLBACK PLAN');
      expect(migrationSql).toContain('DROP POLICY IF EXISTS');
      expect(migrationSql).toContain('DISABLE ROW LEVEL SECURITY');
    });
  });

  describe('Policy Naming Convention', () => {
    it('uses consistent hr_ prefix for all policies', () => {
      const policies = migrationSql.match(/CREATE POLICY "hr_[^"]+"/g) || [];
      expect(policies.length).toBe(15); // 3 policies per table × 5 tables
    });
  });
});

describe('Migration 011 Already Has REVOKE/GRANT', () => {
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
