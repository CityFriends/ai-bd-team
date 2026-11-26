# C8X-107BQ Keyword Search Deployment

**Status:** Ready for deployment
**Migration:** 017_keyword_search.sql

---

## Pre-Deployment Checklist

- [ ] Migration 015 (date-aware approvals) applied
- [ ] Migration 016 (chunks unique constraint) applied
- [ ] Batch A publication complete (14 pages)
- [ ] Healthcare Benefits published
- [ ] Unit tests passing (`npm test -- keyword-search`)

---

## Deployment Steps

### Step 1: Apply Migration 017

```bash
# Dry-run (read migration SQL)
cat src/hr/migrations/017_keyword_search.sql

# Apply migration via Supabase SQL Editor or psql
# Option A: Supabase Dashboard → SQL Editor → Paste and run
# Option B: Direct psql connection
psql "$HR_DATABASE_URL" -f src/hr/migrations/017_keyword_search.sql
```

**Expected output:**
```
NOTICE:  Added content_tsv column to hr_knowledge_chunks
NOTICE:  Added title_tsv column to hr_knowledge_pages
NOTICE:  content_tsv column:    OK
NOTICE:  title_tsv column:      OK
NOTICE:  Content GIN index:     OK
NOTICE:  Title GIN index:       OK
NOTICE:  hr_search_knowledge:   OK
```

### Step 2: Verify Migration

```bash
railway run -s fftc-hr -- npx tsx scripts/test-keyword-search.ts
```

**Expected output:**
```
✓ ALL TESTS PASSED
```

### Step 3: Deploy Application Changes

```bash
# Build TypeScript
npm run build

# Deploy to Railway (or your platform)
railway up
```

### Step 4: Test in Slack Pilot Channel

Send these test messages to the pilot channel:

1. `search: PTO policy`
2. `search: healthcare benefits`
3. `search: federal holidays`
4. `search: sick leave`
5. `search: "parental leave"`
6. `search: timekeeping`

**Expected:** Each should return 1-5 relevant results with Notion links.

---

## Rollback Instructions

### Full Rollback (Remove All Search Infrastructure)

```sql
-- ═══════════════════════════════════════════════════════════════════════════
-- ROLLBACK MIGRATION 017
-- ═══════════════════════════════════════════════════════════════════════════

-- Step 1: Drop functions
DROP FUNCTION IF EXISTS hr_search_knowledge(text, text, integer);
DROP FUNCTION IF EXISTS hr_search_analytics_summary(integer);
DROP FUNCTION IF EXISTS hr_check_search_rate_limit(text, integer, integer);
DROP FUNCTION IF EXISTS hr_safe_tsquery(text);

-- Step 2: Drop indexes
DROP INDEX IF EXISTS idx_hr_chunks_content_tsv;
DROP INDEX IF EXISTS idx_hr_pages_title_tsv;
DROP INDEX IF EXISTS idx_hr_search_analytics_time;
DROP INDEX IF EXISTS idx_hr_search_analytics_user;

-- Step 3: Drop tables
DROP TABLE IF EXISTS hr_search_rate_limits;
DROP TABLE IF EXISTS hr_search_analytics;

-- Step 4: Drop tsvector columns
ALTER TABLE hr_knowledge_chunks DROP COLUMN IF EXISTS content_tsv;
ALTER TABLE hr_knowledge_pages DROP COLUMN IF EXISTS title_tsv;

-- Step 5: Verify rollback
SELECT
  NOT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_name = 'hr_knowledge_chunks' AND column_name = 'content_tsv') as chunks_cleaned,
  NOT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_name = 'hr_knowledge_pages' AND column_name = 'title_tsv') as pages_cleaned,
  NOT EXISTS(SELECT 1 FROM information_schema.routines WHERE routine_name = 'hr_search_knowledge') as function_removed;
```

### Partial Rollback (Disable Search Without Data Loss)

```sql
-- Revoke execute permission (disables search without deleting data)
REVOKE EXECUTE ON FUNCTION hr_search_knowledge(text, text, integer) FROM hr_reader;
```

To re-enable:
```sql
GRANT EXECUTE ON FUNCTION hr_search_knowledge(text, text, integer) TO hr_reader;
```

---

## Monitoring

### Check Search Analytics

```sql
-- Last 7 days summary
SELECT * FROM hr_search_analytics_summary(7);

-- Zero-result queries (content gaps)
SELECT
  COUNT(*) as zero_result_searches,
  COUNT(DISTINCT user_id) as affected_users
FROM hr_search_analytics
WHERE result_count = 0
  AND searched_at >= NOW() - INTERVAL '7 days';

-- Search volume by hour
SELECT
  date_trunc('hour', searched_at) as hour,
  COUNT(*) as searches,
  AVG(latency_ms)::integer as avg_latency_ms
FROM hr_search_analytics
WHERE searched_at >= NOW() - INTERVAL '24 hours'
GROUP BY 1
ORDER BY 1;
```

### Check Rate Limiting

```sql
-- Users currently rate-limited
SELECT user_id, request_count, window_start
FROM hr_search_rate_limits
WHERE request_count >= 10
  AND window_start >= NOW() - INTERVAL '1 minute';
```

---

## Files Created/Modified

| File | Purpose |
|------|---------|
| `src/hr/migrations/017_keyword_search.sql` | Database migration |
| `src/hr/search/keyword-search.ts` | Search module |
| `src/hr/search/index.ts` | Module exports |
| `src/hr/slack/dm-handler.ts` | Slack handler integration (modified) |
| `src/hr/__tests__/keyword-search.test.ts` | Unit tests |
| `scripts/test-keyword-search.ts` | Integration tests |
| `docs/C8X-107BQ-Deployment.md` | This document |

---

## Security Notes

1. **SECURITY DEFINER** functions use fixed `search_path = public, pg_temp`
2. **Execute grants** restricted to `hr_reader` role only
3. **Rate limiting** enforced at database level (10/minute/user)
4. **Query sanitization** via `hr_safe_tsquery` function
5. **Privacy**: Raw queries not stored; only SHA-256 hash for analytics

---

## Known Limitations

1. English stemming only (configurable in migration)
2. Maximum 20 results per query
3. 500 character query limit
4. No fuzzy matching (exact word stems required)
5. No search suggestions/autocomplete (future enhancement)

---

## Support

If search returns unexpected results:
1. Check `hr_search_analytics` for query details
2. Verify page has active approval (`hr_page_approvals`)
3. Check root is active and employee_safe (`hr_approved_roots`)
4. Verify chunks have `content_tsv` populated

```sql
-- Debug specific page
SELECT
  p.title,
  p.sync_status,
  p.is_excluded,
  ar.is_active as root_active,
  ar.access_classification,
  a.valid_from,
  a.valid_until,
  a.revoked_at
FROM hr_knowledge_pages p
JOIN hr_approved_roots ar ON ar.id = p.approved_root_id
LEFT JOIN hr_page_approvals a ON a.knowledge_page_id = p.id AND a.revoked_at IS NULL
WHERE p.title ILIKE '%<page_name>%';
```
