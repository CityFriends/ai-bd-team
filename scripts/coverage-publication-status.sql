-- HR MVP Full Knowledge Coverage — per-page publication status (C8X-107BK)
--
-- Read-only. One row per manifest page (38). Source of page list:
-- src/hr/knowledge/coverage-manifest.ts. Keep in sync.
--
-- Acceptance condition per page (status = 'ACCEPTED'):
--   - exactly one hr_knowledge_pages row with this title
--   - an effective approval (not revoked, valid_from <= today, valid_until null or > today)
--     whose approved_content_hash = the page's current content_hash
--   - at least one chunk stored at that approved hash
--
-- future_approvals > 0 marks pages where batch approval is PROHIBITED (RISK-01):
-- hr_approve_knowledge_page would revoke the scheduled future version.

BEGIN READ ONLY;

WITH manifest(grp, title) AS (VALUES
  ('BATCH_A','Time & Attendance Policy'), ('BATCH_A','Company Policy Template'),
  ('BATCH_A','Federal Holidays'), ('BATCH_A','Getting Paid'), ('BATCH_A','Timekeeping in Unanet'),
  ('BATCH_A','Bereavement Leave'), ('BATCH_A','Voting Leave'), ('BATCH_A','Jury Duty'),
  ('BATCH_A','Sick Leave'), ('BATCH_A','General HR Requests'), ('BATCH_A','Social Media Policy'),
  ('BATCH_A','Device Password Policy'), ('BATCH_A','Cybersecurity Policy'), ('BATCH_A','Sick Leave Abuse'),
  ('BATCH_A','Travel Emergencies Guidelines'), ('BATCH_A','Equal Opportunity Statement'),
  ('BATCH_A','Emergency Communication Plan'),
  ('BATCH_B','Career Tracks & Levels'), ('BATCH_B','Temporary Furlough Guidelines'), ('BATCH_B','Offboarding'),
  ('BATCH_B','Additional Insurances'), ('BATCH_B','Friends Code Of Conduct'), ('BATCH_B','Mandatory Training'),
  ('BATCH_B','Onboarding Buddy Hub'), ('BATCH_B','Remote Work Policy'), ('BATCH_B','Expense Policy'),
  ('BATCH_B','Incident and Response Policy'), ('BATCH_B','Rippling HR'),
  ('BATCH_C','Military Duty'), ('BATCH_C','Unpaid Leave'),
  ('INDIVIDUAL','Hiring at Friends'), ('INDIVIDUAL','Parental Leave'), ('INDIVIDUAL','Healthcare Benefits'),
  ('INDIVIDUAL','Travel Policy'), ('INDIVIDUAL','Compensation Bands & Step Increases'),
  ('SENSITIVE_REVIEW','Sexual Harassment Prevention Policy'), ('SENSITIVE_REVIEW','Performance Tracking'),
  ('SENSITIVE_REVIEW','Termination of Employment Policy')
),
pages AS (
  SELECT m.grp, m.title, p.id, p.content_hash, p.access_classification,
         count(p.id) OVER (PARTITION BY m.title) AS page_rows
  FROM manifest m
  LEFT JOIN hr_knowledge_pages p ON p.title = m.title
),
status AS (
  SELECT
    pg.grp, pg.title, pg.page_rows, pg.access_classification,
    left(pg.content_hash, 16) AS current_hash,
    EXISTS (
      SELECT 1 FROM hr_page_approvals a
      WHERE a.knowledge_page_id = pg.id AND a.revoked_at IS NULL
        AND a.approved_content_hash = pg.content_hash
        AND (a.valid_from IS NULL OR a.valid_from <= CURRENT_DATE)
        AND (a.valid_until IS NULL OR a.valid_until > CURRENT_DATE)
    ) AS current_hash_approved,
    (SELECT count(*) FROM hr_page_approvals a
      WHERE a.knowledge_page_id = pg.id AND a.revoked_at IS NULL
        AND a.valid_from > CURRENT_DATE) AS future_approvals,
    (SELECT count(*) FROM hr_knowledge_chunks c
      WHERE c.page_id = pg.id AND c.page_content_hash = pg.content_hash) AS chunks_at_current_hash
  FROM pages pg
)
SELECT
  grp, title, page_rows, access_classification, current_hash,
  current_hash_approved, chunks_at_current_hash, future_approvals,
  CASE
    WHEN page_rows = 0 THEN 'MISSING_PAGE'
    WHEN page_rows > 1 THEN 'DUPLICATE_TITLE'
    WHEN current_hash_approved AND chunks_at_current_hash > 0 THEN 'ACCEPTED'
    WHEN chunks_at_current_hash = 0 THEN 'NOT_EXTRACTED'
    ELSE 'AWAITING_APPROVAL'
  END AS status
FROM status
ORDER BY array_position(ARRAY['BATCH_A','BATCH_B','BATCH_C','INDIVIDUAL','SENSITIVE_REVIEW'], grp), title;

COMMIT;
