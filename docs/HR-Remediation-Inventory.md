# HR Knowledge Extraction Remediation Inventory

**C8X-107BK**
**Generated:** 2026-11-17

---

## Summary

| Status | Count | Missing Content |
|--------|-------|-----------------|
| Already Fixed | 1 | PTO (1,167 chars) |
| Remaining | 38 | 98,325 chars |
| **Total Affected** | **39** | **99,492 chars** |

---

## Tier 1: Critical (>5,000 chars missing)

Individual approval required for each page.

| Page | Missing | Sensitivity | Priority |
|------|---------|-------------|----------|
| Hiring at Friends | +26,243 | SENSITIVE (hiring process) | HIGH |
| Parental Leave | +11,447 | Contains eligibility rules | HIGH |
| Healthcare Benefits | +8,774 | Benefits details | HIGH - Phase 1 |
| Travel Policy | +7,189 | Expense guidelines | HIGH |

**Total:** 4 pages, 53,653 chars

---

## Tier 2: Significant (1,000-5,000 chars missing)

Batch review suggested, sensitive pages flagged.

| Page | Missing | Sensitivity |
|------|---------|-------------|
| Sexual Harassment Prevention Policy | +3,974 | SENSITIVE |
| Career Tracks & Levels | +3,931 | Routine |
| Temporary Furlough Guidelines | +3,740 | Routine |
| Offboarding | +3,146 | Routine |
| Additional Insurances | +2,757 | Routine |
| Friends Code Of Conduct | +2,746 | Routine |
| Mandatory Training | +2,493 | Routine |
| Onboarding Buddy Hub | +2,470 | Routine |
| Compensation Bands & Step Increases | +2,140 | SENSITIVE |
| Remote Work Policy | +1,750 | Routine |
| Expense Policy | +1,743 | Routine |
| Military Duty | +1,400 | Routine |
| Incident and Response Policy | +1,232 | Routine |
| Unpaid Leave | +1,215 | Routine |
| Performance Tracking | +1,131 | SENSITIVE |
| Rippling HR | +1,025 | Routine |

**Total:** 16 pages, 36,893 chars

---

## Tier 3: Minor (<1,000 chars missing)

Routine batch approval appropriate.

| Page | Missing | Sensitivity |
|------|---------|-------------|
| Time & Attendance Policy | +859 | Routine |
| Company Policy Template | +749 | Routine |
| Federal Holidays | +736 | Routine |
| Getting Paid | +735 | Routine |
| Timekeeping in Unanet | +655 | Routine |
| Bereavement Leave | +585 | Routine |
| Voting Leave | +539 | Routine |
| Jury Duty | +530 | Routine |
| Sick Leave | +421 | Routine |
| General HR Requests | +404 | Routine |
| Social Media Policy | +397 | Routine |
| Device Password Policy | +211 | Routine |
| Cybersecurity Policy | +171 | Routine |
| Sick Leave Abuse | +165 | Routine |
| Termination of Employment Policy | +161 | SENSITIVE |
| Travel Emergencies Guidelines | +157 | Routine |
| Equal Opportunity Statement | +155 | Routine |
| Emergency Communication Plan | +149 | Routine |

**Total:** 18 pages, 7,779 chars

---

## Proposed Approval Batches

### Batch A: Safe Routine Policies (First Batch)

17 pages with <1,000 chars missing, no sensitive content:

1. Time & Attendance Policy (+859)
2. Company Policy Template (+749)
3. Federal Holidays (+736)
4. Getting Paid (+735)
5. Timekeeping in Unanet (+655)
6. Bereavement Leave (+585)
7. Voting Leave (+539)
8. Jury Duty (+530)
9. Sick Leave (+421)
10. General HR Requests (+404)
11. Social Media Policy (+397)
12. Device Password Policy (+211)
13. Cybersecurity Policy (+171)
14. Sick Leave Abuse (+165)
15. Travel Emergencies Guidelines (+157)
16. Equal Opportunity Statement (+155)
17. Emergency Communication Plan (+149)

**Combined missing content:** 7,618 chars
**Recommended:** Single batch approval after spot-check review

---

### Batch B: Operational Policies

11 pages with moderate missing content, routine sensitivity:

1. Career Tracks & Levels (+3,931)
2. Temporary Furlough Guidelines (+3,740)
3. Offboarding (+3,146)
4. Additional Insurances (+2,757)
5. Friends Code Of Conduct (+2,746)
6. Mandatory Training (+2,493)
7. Onboarding Buddy Hub (+2,470)
8. Remote Work Policy (+1,750)
9. Expense Policy (+1,743)
10. Incident and Response Policy (+1,232)
11. Rippling HR (+1,025)

**Combined missing content:** 29,033 chars
**Recommended:** Batch approval with section sampling

---

### Batch C: Leave Policies

7 pages (excluding already-fixed PTO):

1. Parental Leave (+11,447) - Individual review recommended
2. Military Duty (+1,400)
3. Unpaid Leave (+1,215)
4. Bereavement Leave (+585) - Also in Batch A
5. Voting Leave (+539) - Also in Batch A
6. Jury Duty (+530) - Also in Batch A
7. Sick Leave (+421) - Also in Batch A

**Recommendation:** Parental Leave requires individual approval; others can batch

---

### Individual Approval Required

5 pages with sensitive content or high impact:

1. **Hiring at Friends** (+26,243 chars)
   - Contains interview processes, candidate evaluation
   - Full review of nested toggle content required

2. **Parental Leave** (+11,447 chars)
   - Eligibility rules, state-specific requirements
   - Benefits calculations

3. **Healthcare Benefits** (+8,774 chars)
   - **Phase 1 - Report prepared**
   - Plan details, domestic partnership requirements

4. **Travel Policy** (+7,189 chars)
   - Expense limits, approval workflows

5. **Compensation Bands & Step Increases** (+2,140 chars)
   - Salary information, promotion criteria
   - Most sensitive - individual review essential

Additional sensitive flags:
- Sexual Harassment Prevention Policy (+3,974) - Policy language critical
- Performance Tracking (+1,131) - Review process details
- Termination of Employment Policy (+161) - Legal implications

---

## Recommended Execution Order

| Phase | Scope | Pages | Est. Content |
|-------|-------|-------|--------------|
| 1 | Healthcare Benefits | 1 | 8,774 chars |
| 2 | Batch A (routine) | 17 | 7,618 chars |
| 3 | Batch B (operational) | 11 | 29,033 chars |
| 4 | Leave policies | 4 | 14,062 chars |
| 5 | Individual sensitive | 5 | 38,838 chars |

---

## Notes

- **PTO already remediated** with deep extraction and future-dated staging
- Existing approved content preserved until explicit authorization
- Each batch requires human review before publishing
- Sensitive policies flagged for individual review regardless of content size
- All content changes tracked via `page_content_hash` versioning
