# Healthcare Benefits Remediation Report

**C8X-107BK Phase 1**
**Generated:** 2026-11-17

---

## Extraction Comparison

| Metric | Shallow (Current) | Deep (Proposed) | Difference |
|--------|-------------------|-----------------|------------|
| Characters | 2,305 | 10,879 | +8,574 (+372%) |
| Chunks | 2 | ~8 | +6 |
| Total blocks | 54 | 199 | +145 |
| Nested blocks | 0 | 145 | +145 |
| Content hash | `cbf62e3022ad...` | `cc1205b2b3ae...` | Changed |

---

## Newly Included Sections

### 1. Quick Links (Lines 3-7)
- Enroll, change coverage, or report a life event → Rippling
- Find an in-network doctor → BCBS of Illinois
- Dental claims and ID card → Guardian Anytime
- Find an eye doctor → VSP
- Help with a bill or finding care → Rightway

### 2. At a Glance Table (Lines 10-15)
- Medical carrier: Blue Cross Blue Shield of Illinois
- Dental & vision: Guardian (vision through VSP)
- Plan year: December 1, 2026 – November 30, 2027
- Group numbers: PM3589, PM3671, PM3679
- Company name on file: FRIENDS FROM THE CITY LLC

### 3. Enrollment & Eligibility (Lines 17-21)
- Coverage starts: 1st of the month after hire
- Coverage ends: Last day of the month employment ends
- Open enrollment: First week of September
- Where to enroll: Rippling → Benefits

### 4. Domestic Partnership Section (Lines 27-114)
Complete requirements including:
- Eligibility criteria
- Required documentation
- State-by-state recognition
- Tax considerations
- FAQs about FSA/HSA eligibility
- Penalties for misrepresentation

### 5. What the Company Pays (Lines 116-122)
| Coverage | Individual Contributors | Management |
|----------|------------------------|------------|
| Medical: you | 80% | 90% |
| Medical: dependent | 70% | 70% |
| Dental & vision: you | 90% | 100% |
| Dental & vision: dependent | 80% | 80% |

### 6. Medical Plan Comparison Table (Lines 125-137)
Full comparison of Blue PPO Gold 102, Gold 107, and Platinum 136:
- Deductibles: $600 - $2,600 individual
- Out-of-pocket max: $1,750 - $6,500 individual
- Copays: $25-$75 for various visit types
- Prescription costs: $5-$60

### 7. Qualifying Life Events (Lines 146-157)
Complete list of QLEs that allow mid-year changes

### 8. FSA Information (Lines 159-164)
- Health FSA limit: $3,300
- Dependent Care FSA: $5,000
- Rollover: $660

### 9. Rightway Service (Lines 165-174)
- Free navigation service description
- Hours: M-F 5am-8pm PT, Weekends 6am-2pm PT
- Setup instructions in Rippling

---

## Sensitivity Analysis

| Check | Result | Notes |
|-------|--------|-------|
| SSN/Tax ID | Not found | Safe |
| Personal names | Not found | Safe |
| Phone numbers | Not found | Safe |
| Individual salaries | Not found | Dollar amounts are plan maximums, not salaries |
| Group policy numbers | Found | PM3589, PM3671, PM3679 - Public on insurance cards |

**Conclusion:** Content is employee-safe. No sensitive personal information detected.

---

## Retrieval Test

**Question:** "What healthcare benefits are currently available, and where can I find the official policy?"

### Current Answer Quality (Shallow Extraction)
- Mentions BCBS, Guardian, PPO, deductible, copay
- Missing: specific plan options, costs, enrollment dates, company contribution rates

### Improved Answer Quality (Deep Extraction)
Can now answer with:
- Three specific BCBS PPO options (Gold 102, 107, Platinum 136)
- Exact deductible ranges ($600-$2,600)
- Company contribution percentages (80-90%)
- Enrollment through Rippling
- Coverage start date (1st of month after hire)
- Plan year dates (Dec 1 - Nov 30)

### Sample Answer with Deep Extraction
> "Friends From The City offers three BCBS PPO medical plans: Gold 102, Gold 107, and Platinum 136, with individual deductibles ranging from $600 to $2,600. The company pays 80-90% of your medical premium (90% for management). Dental and vision coverage is through Guardian/VSP at 90-100% company-paid. Coverage starts the 1st of the month after your hire date. Open enrollment is the first week of September. Enroll through Rippling → Benefits.
>
> Source: [Healthcare Benefits](notion://...)"

---

## Prepared Replacement

**New Content Hash:** `cc1205b2b3aebc62371afbdacca1370de3d80919b041f8a80d4d3fae8a10d10b`

**Chunk Structure (estimated):**
- Chunk 0: Overview, quick links, at a glance (~1,500 chars)
- Chunk 1: Enrollment & eligibility, who you can cover (~1,500 chars)
- Chunk 2: Domestic partnership requirements part 1 (~1,500 chars)
- Chunk 3: Domestic partnership requirements part 2 (~1,500 chars)
- Chunk 4: Company contributions, medical plans table (~1,500 chars)
- Chunk 5: Plan details, dental & vision (~1,500 chars)
- Chunk 6: Qualifying life events, FSA (~1,000 chars)
- Chunk 7: Rightway service (~700 chars)

---

## Authorization Required

To approve Healthcare Benefits remediation, the following will be executed:

1. Insert new chunks with `page_content_hash = cc1205b2b3ae...`
2. Create new approval linking to new hash
3. Set current approval `valid_until` to end date
4. New approval `valid_from` = next day

**Current approval will remain intact until explicit authorization.**
