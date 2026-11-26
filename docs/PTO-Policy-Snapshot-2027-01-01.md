# PTO Policy Snapshot — Effective January 1, 2027

**Content Hash (SHA-256):** `bb1897b43e9fa1779e7e2d10a72eae50cb47f0b2d9739b30f416978d2646321d`

**Extracted:** 2026-11-17
**Method:** Deep recursive Notion extraction (includes nested toggles, tables, FAQ answers)
**Statistics:** 2,501 characters, 31 lines, 34 blocks (12 nested)

---

## Complete Policy Text

```
  1 | This policy takes effect January 1, 2027.
  2 | Until then, the current policy applies: you can roll over up to 144 hours into the next year, unused hours above 144 do not carry over, and you can take up to 30 days of PTO at one time if you have it accrued.
  3 | How PTO Works
  4 | You accrue six hours per pay period, which totals 12 hours per month (18 days annually)
  5 | You begin accruing PTO on your hire date
  6 | Your PTO balance is capped at 288 hours (36 days). Once you reach the cap, you stop accruing until you use some PTO and your balance drops below it. Unused PTO never expires.
  7 | You can take up to 10 consecutive business days of PTO at one time. Longer absences need supervisor approval and at least 30 days' notice.
  8 | The minimum amount of PTO you can schedule is four hours
  9 | Give at least one week notice before taking PTO
 10 | Your supervisor approves PTO requests
 11 | The consecutive-day limit applies to PTO only. It doesn't apply to protected leave such as parental leave, disability, state-paid family leave, or jury duty, which follow their own policies.
 12 | How to Request PTO
 13 | Submit a leave request in Unanet at least one week ahead, and add the hours to your timesheet once it's approved. Step-by-step instructions: Timekeeping in Unanet
 14 | Situational PTO Examples
 15 | The rule: absences under four hours don't require PTO. Absences of four hours or more do.
 16 | Situation | Leave classification
 17 | "I have a dentist/doctor's appointment" | If under four hours, no leave is required
 18 | "I need to take/pick up my kids from school" | No PTO required
 19 | "I want to work a half day" | PTO is required
 20 | "I'd like to take my birthday off" | Take PTO
 21 | "I'm going on a trip" | Take PTO
 22 | "I don't have any more Sick Leave hours" | Take PTO
 23 | PTO FAQs
 24 | Will my unused PTO carry over to the following year?
 25 | A. Yes. Unused PTO carries over and never expires. Your balance is capped at 288 hours; once you reach the cap, you stop accruing until you use some. While we encourage you to take time off to refresh, we won't penalize you for showing up to work. 🤗
 26 | As a new employee, will my PTO be prorated?
 27 | A. You start accruing 6 hours per pay period from your first day, so your first-year total depends on your start date.
 28 | Can I take more than two weeks off at once?
 29 | A. Possibly. Absences longer than 10 consecutive business days need your supervisor's approval and at least 30 days' notice.
 30 | If I leave the company, will I be paid for unused PTO?
 31 | A. Yes. You'll be paid for all accrued, unused PTO. There's no payout for unused sick hours or holidays.
```

---

## Policy Requirements Verification

| Requirement | Status | Evidence |
|-------------|--------|----------|
| Effective date January 1, 2027 | ✓ FOUND | Line 1: "This policy takes effect January 1, 2027." |
| One week notice requirement | ✓ FOUND | Line 9: "Give at least one week notice before taking PTO" |
| Transition clause | ✓ FOUND | Line 2: "Until then, the current policy applies..." |
| OLD two weeks notice | ✓ ABSENT | Not found (correctly removed) |

---

## Content Structure

The policy includes:

1. **Header & Transition** (Lines 1-2)
   - Effective date announcement
   - Transition clause explaining current policy until Jan 1, 2027

2. **How PTO Works** (Lines 3-11)
   - Accrual rate: 6 hours/pay period (18 days/year)
   - Balance cap: 288 hours (36 days)
   - Consecutive limit: 10 business days
   - Minimum scheduling: 4 hours
   - Notice requirement: **1 week** (changed from 2 weeks)

3. **How to Request PTO** (Lines 12-13)
   - Submit via Unanet
   - Link to Timekeeping in Unanet guide

4. **Situational Examples** (Lines 14-22)
   - Table with 7 scenarios
   - 4-hour threshold rule

5. **FAQ Section** (Lines 23-31)
   - 4 Q&A pairs covering:
     - Carryover (yes, never expires)
     - New employee proration
     - Extended absences (10+ days)
     - Separation payout

---

## Staging Information

**Current Production State:**
- Approval ID: `aedd138b-c00b-4940-915c-28ec11fa626f`
- Hash: `95134666fecfe00bf4b2dcf1de9f18c4828bc5fa6dc54d21ce0834615816a6dc`
- Valid from: November 5, 2026
- Valid until: NULL (indefinite)

**Future Version (to be staged):**
- Hash: `bb1897b43e9fa1779e7e2d10a72eae50cb47f0b2d9739b30f416978d2646321d`
- Valid from: January 1, 2027
- Current version valid_until will be set to: December 31, 2026

---

## Authorization

To stage this policy, run:

```bash
railway run -s fftc-hr -- npx tsx scripts/stage-future-pto-v2.ts --execute
```

**Prerequisites (all verified ✓):**
- Hash matches authorized value
- Statistics: 2501 chars, 31 lines
- All policy requirements satisfied
- Current approval exists and is valid
- No conflicting future approval exists
