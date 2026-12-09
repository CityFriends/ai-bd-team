-- SEC-001 step 0: read-only check for database objects that embed a legacy Supabase API key.
-- Run in the Supabase SQL editor for project vzrlnshdxrupukzhfllf.
-- Returns COUNTS ONLY: no key, secret or command text is displayed.
-- Pass condition: every legacy_jwt_* / service_role_* count is 0 or NULL (absent schema).
-- Extension and http_triggers_total rows are informational: if http_triggers_total > 0, the owner
-- opens Database -> Webhooks and confirms none sends the legacy key in a header.
-- A legacy key is a JWT ("eyJhbGci..."); 'service_role' catches key-by-name references.

BEGIN READ ONLY;

-- Dynamic counts via query_to_xml so optional schemas (cron, vault) don't fail when absent.
WITH dyn AS (
  SELECT name, CASE WHEN to_regclass(rel) IS NULL THEN NULL
    ELSE ((xpath('/row/c/text()', query_to_xml(q, false, true, '')))[1])::text::bigint END AS value
  FROM (VALUES
    ('legacy_jwt_in_cron_jobs',   'cron.job',               $q$SELECT count(*) AS c FROM cron.job WHERE command ILIKE '%eyJhbGci%'$q$),
    ('service_role_in_cron_jobs', 'cron.job',               $q$SELECT count(*) AS c FROM cron.job WHERE command ILIKE '%service_role%'$q$),
    ('legacy_jwt_in_vault',       'vault.decrypted_secrets', $q$SELECT count(*) AS c FROM vault.decrypted_secrets WHERE decrypted_secret LIKE 'eyJhbGci%'$q$)
  ) v(name, rel, q)
)
SELECT check_name, value FROM (
  SELECT 'ext_pg_cron_installed' AS check_name, count(*) AS value FROM pg_extension WHERE extname = 'pg_cron'
  UNION ALL SELECT 'ext_pg_net_installed', count(*) FROM pg_extension WHERE extname = 'pg_net'
  UNION ALL SELECT 'ext_http_installed', count(*) FROM pg_extension WHERE extname = 'http'
  UNION ALL SELECT 'http_triggers_total', count(*) FROM pg_trigger
    WHERE NOT tgisinternal AND (pg_get_triggerdef(oid) ILIKE '%http_request%' OR pg_get_triggerdef(oid) ILIKE '%net.http%')
  UNION ALL SELECT 'legacy_jwt_in_triggers', count(*) FROM pg_trigger
    WHERE NOT tgisinternal AND pg_get_triggerdef(oid) ILIKE '%eyJhbGci%'
  UNION ALL SELECT 'legacy_jwt_in_functions', count(*) FROM pg_proc p JOIN pg_namespace ns ON ns.oid = p.pronamespace
    WHERE ns.nspname NOT IN ('pg_catalog', 'information_schema') AND p.prosrc ILIKE '%eyJhbGci%'
  UNION ALL SELECT 'service_role_key_in_functions', count(*) FROM pg_proc p JOIN pg_namespace ns ON ns.oid = p.pronamespace
    WHERE ns.nspname NOT IN ('pg_catalog', 'information_schema') AND p.prosrc ILIKE '%service_role_key%'
  UNION ALL SELECT 'legacy_jwt_in_db_role_settings', count(*) FROM pg_db_role_setting s, unnest(s.setconfig) c
    WHERE c ILIKE '%eyJhbGci%'
  UNION ALL SELECT name, value FROM dyn
) r
ORDER BY check_name;
-- NULL value = that schema is not present (nothing to check).

ROLLBACK;
