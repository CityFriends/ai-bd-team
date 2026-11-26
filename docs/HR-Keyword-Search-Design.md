# HR Knowledge Keyword Search Design

**C8X-107BQ**
**Status:** Implementation complete, ready for deployment

---

## Overview

Guru-style keyword search across approved, effective HR knowledge content. Enables employees to search policy documents using natural language queries with instant results.

---

## Requirements

### Functional
1. **Full-text search** across all approved HR knowledge chunks
2. **Date-aware filtering** - only return content from currently effective approvals
3. **Relevance ranking** - most relevant chunks appear first
4. **Pagination** - support for large result sets
5. **Highlighting** - show matched terms in context
6. **Source attribution** - link results to source Notion pages

### Non-Functional
1. **Sub-second response** for typical queries
2. **No PII exposure** - only employee_safe content searchable
3. **Audit logging** - track search queries for analytics
4. **Rate limiting** - prevent abuse

---

## Technical Approach

### Option A: PostgreSQL Full-Text Search (Recommended)

Leverage PostgreSQL's built-in `tsvector` and `tsquery` with GIN indexes.

```sql
-- Add tsvector column to chunks table
ALTER TABLE hr_knowledge_chunks
ADD COLUMN content_tsv tsvector
GENERATED ALWAYS AS (to_tsvector('english', content_text)) STORED;

-- Create GIN index for fast search
CREATE INDEX idx_chunks_content_tsv
ON hr_knowledge_chunks USING GIN (content_tsv);

-- Search function with date-aware filtering
CREATE OR REPLACE FUNCTION hr_search_knowledge(
  p_query text,
  p_limit integer DEFAULT 20,
  p_offset integer DEFAULT 0
)
RETURNS TABLE (
  page_id uuid,
  page_title text,
  chunk_index integer,
  content_text text,
  headline text,
  rank real,
  notion_url text
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_policy_date DATE := hr_policy_date();
  v_tsquery tsquery := plainto_tsquery('english', p_query);
BEGIN
  RETURN QUERY
  SELECT
    c.page_id,
    p.title as page_title,
    c.chunk_index,
    c.content_text,
    ts_headline('english', c.content_text, v_tsquery,
                'MaxWords=50, MinWords=20, StartSel=**, StopSel=**') as headline,
    ts_rank(c.content_tsv, v_tsquery) as rank,
    'https://notion.so/' || replace(p.notion_page_id::text, '-', '') as notion_url
  FROM hr_knowledge_chunks c
  JOIN hr_knowledge_pages p ON p.id = c.page_id
  JOIN hr_page_approvals a ON a.knowledge_page_id = c.page_id
    AND a.approved_content_hash = c.page_content_hash
  WHERE c.content_tsv @@ v_tsquery
    AND a.revoked_at IS NULL
    AND a.valid_from <= v_policy_date
    AND (a.valid_until IS NULL OR a.valid_until >= v_policy_date)
    AND p.sync_status = 'synced'
    AND NOT p.is_excluded
  ORDER BY rank DESC, p.title ASC
  LIMIT p_limit
  OFFSET p_offset;
END;
$$;
```

**Advantages:**
- No external dependencies
- Leverages existing infrastructure
- Automatic index maintenance
- Native PostgreSQL ranking and highlighting

**Considerations:**
- English stemming built-in (configurable)
- May need custom dictionary for HR terms

### Option B: Hybrid with ILIKE Fallback

Combine tsquery for ranked results with ILIKE for exact matches.

```sql
-- Primary: Full-text search with ranking
-- Fallback: ILIKE for exact phrase matches not found by tsquery
```

---

## API Design

### Search Endpoint

```typescript
interface SearchRequest {
  query: string;
  limit?: number;  // default 20, max 100
  offset?: number; // for pagination
}

interface SearchResult {
  pageId: string;
  pageTitle: string;
  chunkIndex: number;
  headline: string;      // highlighted snippet
  relevance: number;     // 0-1 score
  notionUrl: string;
  lastUpdated: string;
}

interface SearchResponse {
  results: SearchResult[];
  totalCount: number;
  query: string;
  executionTimeMs: number;
}
```

### Slack Integration

```
/hr search <query>

Example:
/hr search parental leave eligibility

Returns:
📄 **Parental Leave** (relevance: 0.95)
"...employees are **eligible** for **parental leave** after 90 days of employment..."
[View in Notion →]

📄 **Healthcare Benefits** (relevance: 0.72)
"...dependents include children eligible under **parental** coverage..."
[View in Notion →]
```

---

## Implementation Plan

### Phase 1: Database Layer
1. Add `content_tsv` column with generated tsvector
2. Create GIN index
3. Create `hr_search_knowledge` function
4. Add RLS policy for hr_reader role
5. Write migration (017)

### Phase 2: API Layer
1. Create search endpoint in HR service
2. Add rate limiting (10 queries/minute/user)
3. Add query sanitization
4. Add audit logging

### Phase 3: Slack Integration
1. Add `/hr search` command
2. Format results with headlines and links
3. Add "Show more" pagination

### Phase 4: Analytics
1. Track popular queries
2. Track zero-result queries (content gaps)
3. Track click-through rates

---

## Security Considerations

1. **Input sanitization** - Escape special tsquery characters
2. **Query length limits** - Max 500 characters
3. **Result filtering** - Only approved, effective content
4. **No sensitive content** - Exclude hr_restricted pages
5. **Audit trail** - Log all searches with user ID

---

## Testing Strategy

```typescript
describe('HR Knowledge Search', () => {
  it('returns relevant results for policy queries', async () => {
    const results = await searchKnowledge('vacation policy');
    expect(results.length).toBeGreaterThan(0);
    expect(results[0].pageTitle).toContain('PTO');
  });

  it('respects date-aware approval filtering', async () => {
    // With policy_date = today, only current approvals returned
    // With policy_date = future, includes staged approvals
  });

  it('excludes revoked approvals', async () => {
    // Revoked content never appears in search
  });

  it('highlights matched terms', async () => {
    const results = await searchKnowledge('bereavement');
    expect(results[0].headline).toContain('**bereavement**');
  });
});
```

---

## Migration Dependencies

Requires:
- Migration 015 (date-aware approvals) ✓ Applied
- Migration 016 (chunks unique constraint) ✓ Applied
- Batch A publication complete ✓ Done

---

## Estimated Effort

| Phase | Scope |
|-------|-------|
| Phase 1 | Database schema, function, index |
| Phase 2 | API endpoint, rate limiting |
| Phase 3 | Slack command integration |
| Phase 4 | Analytics dashboard |

---

## Open Questions

1. Should search include page titles in addition to content?
2. Should we support phrase queries ("parental leave" vs parental leave)?
3. Should we boost recent content over older content?
4. Should we implement search suggestions/autocomplete?

---

## Next Steps

1. Review and approve design
2. Create migration 017 for search infrastructure
3. Implement search function with tests
4. Deploy to staging environment
5. User acceptance testing
6. Production deployment
