#!/usr/bin/env bash
# Local, throwaway-database verification for migration 022 (RISK-01).
# Mirrors .github/workflows/hr-database-verification.yml setup, then:
#   1. 001-021 applied → 022-database-test.sql must FAIL (proves the defect)
#   2. 022 applied (--single-transaction) → test must PASS
#   3. 022 rollback applied → test must FAIL again (rollback restores 021)
#   4. 022 re-applied → test must PASS (idempotent)
# Never touches any non-local database. Usage: scripts/022-local-db-verification.sh <workdir>
set -euo pipefail

WORK="${1:?usage: $0 <empty work dir>}"
PORT="${PGPORT_TEST:-55432}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DATA="$WORK/pgdata"

mkdir -p "$WORK"
initdb -D "$DATA" -U postgres --auth=trust >/dev/null
pg_ctl -D "$DATA" -o "-p $PORT -k $WORK" -l "$WORK/pg.log" -w start >/dev/null
trap 'pg_ctl -D "$DATA" -m fast stop >/dev/null 2>&1 || true' EXIT

createdb -h "$WORK" -p "$PORT" -U postgres hr_test
DB="postgresql://postgres@localhost:$PORT/hr_test?host=$WORK"
q() { psql "$DB" -v ON_ERROR_STOP=1 -q "$@"; }

q -c "CREATE EXTENSION IF NOT EXISTS pgcrypto; CREATE EXTENSION IF NOT EXISTS pg_trgm;"
q <<'EOF'
DO $$ BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname='service_role') THEN CREATE ROLE service_role NOLOGIN; END IF;
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname='authenticator') THEN CREATE ROLE authenticator NOLOGIN; END IF;
END $$;
GRANT ALL ON SCHEMA public TO service_role; GRANT ALL ON SCHEMA public TO authenticated; GRANT USAGE ON SCHEMA public TO anon;
EOF

for m in "$ROOT"/supabase/hr-migrations/0*.sql; do q -f "$m" >/dev/null; done
for m in 015_date_aware_approvals_idempotent 016_fix_chunks_unique_constraint 017_keyword_search \
         017a_search_relevance_fix 017b_title_boost_fix 017c_first_term_boost 018_retrieval_deduplication \
         019_search_tables_rls 020_publication_tables_rls; do
  q -f "$ROOT/src/hr/migrations/$m.sql" >/dev/null
done

q <<'EOF'
INSERT INTO hr_notion_connections (id, connection_name, scope, env_var_name, is_active)
VALUES ('11111111-1111-1111-1111-111111111111','Test Connection','employee','HR_TEST_TOKEN',true) ON CONFLICT (id) DO NOTHING;
INSERT INTO hr_approved_roots (id, connection_id, notion_page_id, title, access_classification, approved_by, is_active)
VALUES ('22222222-2222-2222-2222-222222222222','11111111-1111-1111-1111-111111111111','test-root-page','Test Root','employee_safe','UTEST12345',true) ON CONFLICT (id) DO NOTHING;
INSERT INTO hr_bootstrap_admins (slack_user_id) VALUES ('UTEST12345') ON CONFLICT (slack_user_id) DO NOTHING;
EOF

echo "021 checksum: $(shasum -a 256 "$ROOT/src/hr/migrations/021_ai_retrieval_version_integrity.sql" | cut -c1-64)"
q --single-transaction -f "$ROOT/src/hr/migrations/021_ai_retrieval_version_integrity.sql" >/dev/null 2>&1

run_test() { { psql "$DB" -v ON_ERROR_STOP=1 -q -f "$ROOT/scripts/022-database-test.sql" 2>&1 || true; } | grep -oE "(PASS|FAIL)[^\"]*" | head -1 || true; }
expect() { # expect PASS|FAIL label
  local got; got="$(run_test)"
  if [[ "$got" == $1* ]]; then echo "✓ $2: $got"; else echo "✗ $2: expected $1, got: $got"; exit 1; fi
}

expect FAIL "1. after 021 only (defect present)"
q --single-transaction -f "$ROOT/src/hr/migrations/022_preserve_future_approvals.sql" >/dev/null
expect PASS "2. after 022"
q --single-transaction -f "$ROOT/scripts/022-rollback.sql" >/dev/null
expect FAIL "3. after 022 rollback"
q --single-transaction -f "$ROOT/src/hr/migrations/022_preserve_future_approvals.sql" >/dev/null
expect PASS "4. after 022 re-apply"
q -At -c "SELECT 'state: ' || CASE WHEN prosrc LIKE '%valid_from <= hr_policy_date()%' THEN '022 APPLIED' ELSE '021' END FROM pg_proc WHERE proname='hr_approve_knowledge_page';"
echo "ALL 022 LOCAL DATABASE CHECKS PASSED"
