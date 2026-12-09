#!/usr/bin/env bash
# SEC-001: report whether legacy JWT API keys (anon, service_role) are enabled for
# project vzrlnshdxrupukzhfllf, via the Supabase Management API (read-only GET).
# Uses the Supabase CLI login already stored in the macOS keychain, or
# SUPABASE_ACCESS_TOKEN if set. Prints only the status; never prints a token or key.
# No exposed credential is handled. Run by the owner: bash scripts/sec-001-legacy-status.sh
set -euo pipefail
REF=vzrlnshdxrupukzhfllf
T="${SUPABASE_ACCESS_TOKEN:-}"
if [ -z "$T" ]; then
  T=$(security find-generic-password -s "Supabase CLI" -w 2>/dev/null || true)
  case "$T" in go-keyring-base64:*) T=$(printf '%s' "${T#go-keyring-base64:}" | base64 -d);; esac
fi
[ -n "$T" ] || { echo "FAIL: no Supabase CLI login (run: supabase login)"; exit 1; }
BODY=$(curl -s --max-time 20 -w '\n%{http_code}' -H "Authorization: Bearer $T" \
  "https://api.supabase.com/v1/projects/$REF/api-keys/legacy")
unset T
CODE=$(printf '%s' "$BODY" | tail -n1)
JSON=$(printf '%s' "$BODY" | sed '$d')
ENABLED=$(printf '%s' "$JSON" | python3 -c 'import json,sys
try: print(str(json.load(sys.stdin).get("enabled")).lower())
except Exception: print("unknown")')
echo "project: $REF  HTTP: $CODE  legacy_api_keys_enabled: $ENABLED"
if [ "$CODE" = "200" ] && [ "$ENABLED" = "false" ]; then echo "PASS: legacy JWT API keys are disabled"; exit 0; fi
echo "FAIL: expected HTTP 200 with enabled=false"; exit 1
