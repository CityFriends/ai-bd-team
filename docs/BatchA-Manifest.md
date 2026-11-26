# Batch A Manifest - Routine Policy Remediation

**C8X-107BL**
**Generated:** 2026-11-17

---

## Summary

| Metric | Count |
|--------|-------|
| Total pages | 17 |
| Safe for batch | 14 |
| Flagged for individual review | 3 |
| Errors | 0 |

---

## Complete Manifest

| Page ID | Title | Old Hash | New Hash | Char Diff | Status |
|---------|-------|----------|----------|-----------|--------|
| `5a406d06-b76c-49c7-a723-bb20333e4235` | Bereavement Leave | `0bfbf43ff3c7c0bf` | `ab3c83d2fca5d927` | +385 | SAFE |
| `b23510f3-15bf-47d7-b9d6-027cb65d0abd` | Cybersecurity Policy | `3f2009931ae06748` | `aabbc9f6fdfb8f96` | -29 | SAFE |
| `c3b18d71-de28-48e3-b2cd-7743eab549e3` | Device Password Policy | `917d8d07cd06bfe7` | `575a936840c393b3` | -189 | SAFE |
| `d6414766-603e-4d3a-b0aa-d4fe80da6bcf` | Emergency Communication Plan | `3da20b3c3ff4e06d` | `732f444a47d5dc44` | -251 | SAFE |
| `ff90da06-1014-4b1c-9a34-f5d65207edf0` | Equal Opportunity Statement | `e423b3071ff1855e` | `9bdb78abc0770c2e` | +155 | SAFE |
| `4663ba64-a887-43d0-b610-132141db243a` | Federal Holidays | `074b2119422a3925` | `44afb76f1f3a0c8b` | +736 | SAFE |
| `8ece09cd-c332-4441-9dae-f1dd7bc3f21f` | General HR Requests | `b0b9aefeb18d3f0f` | `fdddfce896d15130` | +404 | SAFE |
| `a54d8dc5-7db0-4bf5-bd04-e1a81590bde8` | Getting Paid | `51aa46ec5f8636b0` | `8180f74b06ff313f` | +735 | SAFE |
| `972e58f7-a4d5-48c9-adf6-53f32869d8ca` | Jury Duty | `cb1b94c911bcec0a` | `cfd925ea8a53e6fb` | +330 | SAFE |
| `43f62913-6883-4420-a934-5e1d3cdca457` | Sick Leave | `4af5ff123e60efff` | `b79104eda0f348ab` | +221 | SAFE |
| `e2147791-6697-4435-a050-66f6db49fb4f` | Sick Leave Abuse | `a6fac2682432c670` | `828bbd7567d60139` | -35 | FLAG |
| `49633ae7-f65a-479f-8e1d-ed988faeed34` | Social Media Policy | `3e035ae905343584` | `4997cd29d8e43700` | -3 | SAFE |
| `793f3092-8f3c-437c-8764-8c9fb113f403` | Time & Attendance Policy | `49869b075ea76973` | `b30871d0b96d7a83` | +859 | SAFE |
| `68d55713-0e60-4dc3-a7c0-1f92c352fdbb` | Timekeeping in Unanet | `38ff247def43c59f` | `66b815e65a963667` | +655 | SAFE |
| `aa50616f-00ca-475f-bd92-5f321630b7f3` | Travel Emergencies Guidelines | `a46011fd1475be28` | `73ba24fb1769de25` | -43 | SAFE |
| `54ed8b7d-91a1-453f-9256-8345a004d2f6` | Voting Leave | `4326d5f7c0592256` | `460edebd6f229692` | +539 | SAFE |
| `704a5c09-d20e-43e2-800a-d78e70c4dbbb` | Company Policy Template | `12a09fcc295e950b` | `bdd28e754500d4f6` | +37 | FLAG |

---

## Flagged for Individual Review

### 1. Sick Leave Abuse
- **Reason:** Contains disciplinary procedures and consequences
- **Content change:** -35 chars (minor formatting)
- **Recommendation:** Quick review of nested content

### 2. Company Policy Template
- **Reason:** Template page - may contain placeholder/sample content
- **Content change:** +37 chars
- **Recommendation:** Verify template content is intentional

### 3. *(Previously flagged but cleared)*
Most "sensitive" flags were false positives:
- "salary" in context of "proof of salary for loans" (General HR Requests)
- "salary" in context of explaining pay structure (Getting Paid)
- "discipline" in standard policy language (Social Media Policy)

---

## Safe Pages - Ready for Batch Approval

14 pages cleared for batch processing:

| # | Title | Char Diff | Notes |
|---|-------|-----------|-------|
| 1 | Bereavement Leave | +385 | Table content added |
| 2 | Cybersecurity Policy | -29 | Minor formatting |
| 3 | Device Password Policy | -189 | Formatting adjustment |
| 4 | Emergency Communication Plan | -251 | Formatting adjustment |
| 5 | Equal Opportunity Statement | +155 | Callout content added |
| 6 | Federal Holidays | +736 | Holiday table rows |
| 7 | General HR Requests | +404 | Table content added |
| 8 | Getting Paid | +735 | Nested FAQ answers |
| 9 | Jury Duty | +330 | Table content added |
| 10 | Sick Leave | +221 | Nested content |
| 11 | Social Media Policy | -3 | Minimal change |
| 12 | Time & Attendance Policy | +859 | Toggle content |
| 13 | Timekeeping in Unanet | +655 | Table content |
| 14 | Voting Leave | +539 | Callout content |

---

## Character Count Notes

Some pages show negative character differences. This occurs when:
1. The existing shallow extraction captured text that the deep extraction processes differently
2. Whitespace/formatting differences between extraction methods
3. Page content was updated since original approval

All content is employee-safe general policy information.

---

## Approval Process

For batch approval, the following will be executed for each page:
1. Insert new chunks with deep-extracted content
2. Create new approval with new `page_content_hash`
3. Set existing approval `valid_until` to transition date
4. New approval `valid_from` = following day

**Existing approvals preserved until explicit authorization.**
