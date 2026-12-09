/**
 * HR MVP Full Knowledge Coverage Manifest (C8X-107BK)
 *
 * Machine-readable source of truth for the 38 pages identified in
 * docs/HR-Remediation-Inventory.md. Consumed by:
 *   - src/hr/__tests__/coverage-acceptance.test.ts (offline, CI)
 *   - scripts/coverage-acceptance-live.ts (read-only production acceptance)
 *   - docs/HR-MVP-Coverage-Manifest.md (human-readable copy)
 *
 * Every page belongs to exactly one processing group. Groups follow the
 * existing approval batches in the remediation inventory, with overlaps
 * resolved so that the 38 pages partition cleanly:
 *
 *   BATCH_A           17  Tier 3 routine (C8X-107BL)
 *   BATCH_B           11  Tier 2 routine operational
 *   BATCH_C            2  Tier 2 leave policies not covered elsewhere
 *   INDIVIDUAL         5  High-impact pages, individual approval
 *   SENSITIVE_REVIEW   3  Sensitive-flagged pages, individual approval
 *
 * Sensitive pages are always approved individually, regardless of size.
 *
 * This file contains no policy content. Acceptance questions are
 * representative employee questions used to verify retrieval routing.
 */

export type ProcessingGroup = 'BATCH_A' | 'BATCH_B' | 'BATCH_C' | 'INDIVIDUAL' | 'SENSITIVE_REVIEW';

export type Sensitivity = 'routine' | 'high-impact' | 'sensitive';

export type ApprovalMode = 'batch' | 'individual';

export interface CoveragePage {
  /** Notion page title exactly as stored in hr_knowledge_pages.title */
  title: string;
  /** Remediation inventory tier (1 = critical, 2 = significant, 3 = minor) */
  tier: 1 | 2 | 3;
  /** Characters missing from the current approved extraction */
  missingChars: number;
  sensitivity: Sensitivity;
  group: ProcessingGroup;
  approvalMode: ApprovalMode;
  /** Workstream identifier that owns publication of this page */
  workstream: string;
  /** hr_knowledge_pages.id where already recorded in the repository */
  knowledgePageId?: string;
  /** Representative employee questions; the page must be the top citation */
  acceptanceQuestions: string[];
  /** Review notes carried from inventory and batch manifests */
  notes?: string;
  /**
   * Known retrieval routing defect. When set, the offline acceptance test
   * asserts the defect still exists (it.fails); fixing the defect makes the
   * test fail until this field is removed.
   */
  knownGap?: string;
}

export const COVERAGE_MANIFEST: readonly CoveragePage[] = [
  // ── BATCH_A: Tier 3 routine (C8X-107BL) ──────────────────
  {
    title: 'Time & Attendance Policy',
    tier: 3,
    missingChars: 859,
    sensitivity: 'routine',
    group: 'BATCH_A',
    approvalMode: 'batch',
    workstream: 'C8X-107BL',
    knowledgePageId: '793f3092-8f3c-437c-8764-8c9fb113f403',
    acceptanceQuestions: ['What is the time and attendance policy?'],
  },
  {
    title: 'Company Policy Template',
    tier: 3,
    missingChars: 749,
    sensitivity: 'routine',
    group: 'BATCH_A',
    approvalMode: 'individual',
    workstream: 'C8X-107BL',
    knowledgePageId: '704a5c09-d20e-43e2-800a-d78e70c4dbbb',
    acceptanceQuestions: ['Where is the company policy template?'],
    notes:
      'Flagged in BatchA-Manifest: template page, verify placeholder content is intentional. Consider excluding from employee retrieval.',
  },
  {
    title: 'Federal Holidays',
    tier: 3,
    missingChars: 736,
    sensitivity: 'routine',
    group: 'BATCH_A',
    approvalMode: 'batch',
    workstream: 'C8X-107BL',
    knowledgePageId: '4663ba64-a887-43d0-b610-132141db243a',
    acceptanceQuestions: ['What are the federal holidays?'],
  },
  {
    title: 'Getting Paid',
    tier: 3,
    missingChars: 735,
    sensitivity: 'routine',
    group: 'BATCH_A',
    approvalMode: 'batch',
    workstream: 'C8X-107BL',
    knowledgePageId: 'a54d8dc5-7db0-4bf5-bd04-e1a81590bde8',
    acceptanceQuestions: ['How do I get paid?'],
  },
  {
    title: 'Timekeeping in Unanet',
    tier: 3,
    missingChars: 655,
    sensitivity: 'routine',
    group: 'BATCH_A',
    approvalMode: 'batch',
    workstream: 'C8X-107BL',
    knowledgePageId: '68d55713-0e60-4dc3-a7c0-1f92c352fdbb',
    acceptanceQuestions: ['How do I do timekeeping in Unanet?'],
  },
  {
    title: 'Bereavement Leave',
    tier: 3,
    missingChars: 585,
    sensitivity: 'routine',
    group: 'BATCH_A',
    approvalMode: 'batch',
    workstream: 'C8X-107BL',
    knowledgePageId: '5a406d06-b76c-49c7-a723-bb20333e4235',
    acceptanceQuestions: ['What is the bereavement leave policy?'],
  },
  {
    title: 'Voting Leave',
    tier: 3,
    missingChars: 539,
    sensitivity: 'routine',
    group: 'BATCH_A',
    approvalMode: 'batch',
    workstream: 'C8X-107BL',
    knowledgePageId: '54ed8b7d-91a1-453f-9256-8345a004d2f6',
    acceptanceQuestions: ['Do I get voting leave?'],
  },
  {
    title: 'Jury Duty',
    tier: 3,
    missingChars: 530,
    sensitivity: 'routine',
    group: 'BATCH_A',
    approvalMode: 'batch',
    workstream: 'C8X-107BL',
    knowledgePageId: '972e58f7-a4d5-48c9-adf6-53f32869d8ca',
    acceptanceQuestions: ['What happens if I get called for jury duty?'],
  },
  {
    title: 'Sick Leave',
    tier: 3,
    missingChars: 421,
    sensitivity: 'routine',
    group: 'BATCH_A',
    approvalMode: 'batch',
    workstream: 'C8X-107BL',
    knowledgePageId: '43f62913-6883-4420-a934-5e1d3cdca457',
    acceptanceQuestions: ['How much sick leave do I get?'],
  },
  {
    title: 'General HR Requests',
    tier: 3,
    missingChars: 404,
    sensitivity: 'routine',
    group: 'BATCH_A',
    approvalMode: 'batch',
    workstream: 'C8X-107BL',
    knowledgePageId: '8ece09cd-c332-4441-9dae-f1dd7bc3f21f',
    acceptanceQuestions: ['How do I submit general HR requests?'],
  },
  {
    title: 'Social Media Policy',
    tier: 3,
    missingChars: 397,
    sensitivity: 'routine',
    group: 'BATCH_A',
    approvalMode: 'batch',
    workstream: 'C8X-107BL',
    knowledgePageId: '49633ae7-f65a-479f-8e1d-ed988faeed34',
    acceptanceQuestions: ['What is the social media policy?'],
  },
  {
    title: 'Device Password Policy',
    tier: 3,
    missingChars: 211,
    sensitivity: 'routine',
    group: 'BATCH_A',
    approvalMode: 'batch',
    workstream: 'C8X-107BL',
    knowledgePageId: 'c3b18d71-de28-48e3-b2cd-7743eab549e3',
    acceptanceQuestions: ['What are the device password requirements?'],
  },
  {
    title: 'Cybersecurity Policy',
    tier: 3,
    missingChars: 171,
    sensitivity: 'routine',
    group: 'BATCH_A',
    approvalMode: 'batch',
    workstream: 'C8X-107BL',
    knowledgePageId: 'b23510f3-15bf-47d7-b9d6-027cb65d0abd',
    acceptanceQuestions: ['What is the cybersecurity policy?'],
  },
  {
    title: 'Sick Leave Abuse',
    tier: 3,
    missingChars: 165,
    sensitivity: 'routine',
    group: 'BATCH_A',
    approvalMode: 'individual',
    workstream: 'C8X-107BL',
    knowledgePageId: 'e2147791-6697-4435-a050-66f6db49fb4f',
    acceptanceQuestions: ['What counts as sick leave abuse?'],
    notes:
      'Flagged in BatchA-Manifest: contains disciplinary procedures. Review nested content individually.',
  },
  {
    title: 'Travel Emergencies Guidelines',
    tier: 3,
    missingChars: 157,
    sensitivity: 'routine',
    group: 'BATCH_A',
    approvalMode: 'batch',
    workstream: 'C8X-107BL',
    knowledgePageId: 'aa50616f-00ca-475f-bd92-5f321630b7f3',
    acceptanceQuestions: ['What should I do in a travel emergency?'],
  },
  {
    title: 'Equal Opportunity Statement',
    tier: 3,
    missingChars: 155,
    sensitivity: 'routine',
    group: 'BATCH_A',
    approvalMode: 'batch',
    workstream: 'C8X-107BL',
    knowledgePageId: 'ff90da06-1014-4b1c-9a34-f5d65207edf0',
    acceptanceQuestions: ['What is the equal opportunity statement?'],
  },
  {
    title: 'Emergency Communication Plan',
    tier: 3,
    missingChars: 149,
    sensitivity: 'routine',
    group: 'BATCH_A',
    approvalMode: 'batch',
    workstream: 'C8X-107BL',
    knowledgePageId: 'd6414766-603e-4d3a-b0aa-d4fe80da6bcf',
    acceptanceQuestions: ['What is the emergency communication plan?'],
  },

  // ── BATCH_B: Tier 2 routine operational ───────────────────
  {
    title: 'Career Tracks & Levels',
    tier: 2,
    missingChars: 3931,
    sensitivity: 'routine',
    group: 'BATCH_B',
    approvalMode: 'batch',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['What are the career tracks and levels?'],
  },
  {
    title: 'Temporary Furlough Guidelines',
    tier: 2,
    missingChars: 3740,
    sensitivity: 'routine',
    group: 'BATCH_B',
    approvalMode: 'batch',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['What are the temporary furlough guidelines?'],
  },
  {
    title: 'Offboarding',
    tier: 2,
    missingChars: 3146,
    sensitivity: 'routine',
    group: 'BATCH_B',
    approvalMode: 'batch',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['What is the offboarding process?'],
  },
  {
    title: 'Additional Insurances',
    tier: 2,
    missingChars: 2757,
    sensitivity: 'routine',
    group: 'BATCH_B',
    approvalMode: 'batch',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['What additional insurances are offered?'],
  },
  {
    title: 'Friends Code Of Conduct',
    tier: 2,
    missingChars: 2746,
    sensitivity: 'routine',
    group: 'BATCH_B',
    approvalMode: 'batch',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['What is the code of conduct?'],
  },
  {
    title: 'Mandatory Training',
    tier: 2,
    missingChars: 2493,
    sensitivity: 'routine',
    group: 'BATCH_B',
    approvalMode: 'batch',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['What mandatory training do I need to complete?'],
  },
  {
    title: 'Onboarding Buddy Hub',
    tier: 2,
    missingChars: 2470,
    sensitivity: 'routine',
    group: 'BATCH_B',
    approvalMode: 'batch',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['How does the onboarding buddy program work?'],
  },
  {
    title: 'Remote Work Policy',
    tier: 2,
    missingChars: 1750,
    sensitivity: 'routine',
    group: 'BATCH_B',
    approvalMode: 'batch',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['What is the remote work policy?'],
  },
  {
    title: 'Expense Policy',
    tier: 2,
    missingChars: 1743,
    sensitivity: 'routine',
    group: 'BATCH_B',
    approvalMode: 'batch',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['What is the expense policy?'],
  },
  {
    title: 'Incident and Response Policy',
    tier: 2,
    missingChars: 1232,
    sensitivity: 'routine',
    group: 'BATCH_B',
    approvalMode: 'batch',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['What is the incident response policy?'],
  },
  {
    title: 'Rippling HR',
    tier: 2,
    missingChars: 1025,
    sensitivity: 'routine',
    group: 'BATCH_B',
    approvalMode: 'batch',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['How do I use Rippling?'],
  },

  // ── BATCH_C: Leave policies not covered by Batch A or individual review ──
  // FIND-05 (owner decision 2026-12-09): both pages are approved individually
  // (eligibility rules), giving 26 batch / 12 individual across the manifest.
  {
    title: 'Military Duty',
    tier: 2,
    missingChars: 1400,
    sensitivity: 'routine',
    group: 'BATCH_C',
    approvalMode: 'individual',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['What is the military duty leave policy?'],
  },
  {
    title: 'Unpaid Leave',
    tier: 2,
    missingChars: 1215,
    sensitivity: 'routine',
    group: 'BATCH_C',
    approvalMode: 'individual',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['Can I take unpaid leave?'],
  },

  // ── INDIVIDUAL: High-impact, individual approval ──────────
  {
    title: 'Hiring at Friends',
    tier: 1,
    missingChars: 26243,
    sensitivity: 'sensitive',
    group: 'INDIVIDUAL',
    approvalMode: 'individual',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['What is the hiring process at Friends?'],
    notes:
      'Interview processes and candidate evaluation. Full review of nested toggle content required.',
  },
  {
    title: 'Parental Leave',
    tier: 1,
    missingChars: 11447,
    sensitivity: 'high-impact',
    group: 'INDIVIDUAL',
    approvalMode: 'individual',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['What is the parental leave policy?'],
    notes: 'Eligibility rules, state-specific requirements, benefit calculations.',
  },
  {
    title: 'Healthcare Benefits',
    tier: 1,
    missingChars: 8774,
    sensitivity: 'high-impact',
    group: 'INDIVIDUAL',
    approvalMode: 'individual',
    workstream: 'C8X-107BM',
    acceptanceQuestions: ['What are the healthcare benefits?'],
    notes: 'Publication report prepared (docs/C8X-107BM-Publication-Readiness.md).',
  },
  {
    title: 'Travel Policy',
    tier: 1,
    missingChars: 7189,
    sensitivity: 'high-impact',
    group: 'INDIVIDUAL',
    approvalMode: 'individual',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['What is the travel policy?'],
    notes: 'Expense limits and approval workflows.',
  },
  {
    title: 'Compensation Bands & Step Increases',
    tier: 2,
    missingChars: 2140,
    sensitivity: 'sensitive',
    group: 'INDIVIDUAL',
    approvalMode: 'individual',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['How do compensation bands and step increases work?'],
    notes: 'Most sensitive page. Salary information and promotion criteria.',
  },

  // ── SENSITIVE_REVIEW: sensitive flag, individual approval ──
  {
    title: 'Sexual Harassment Prevention Policy',
    tier: 2,
    missingChars: 3974,
    sensitivity: 'sensitive',
    group: 'SENSITIVE_REVIEW',
    approvalMode: 'individual',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['What is the sexual harassment prevention policy?'],
    notes: 'Policy language is legally significant; verify verbatim.',
  },
  {
    title: 'Performance Tracking',
    tier: 2,
    missingChars: 1131,
    sensitivity: 'sensitive',
    group: 'SENSITIVE_REVIEW',
    approvalMode: 'individual',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['How does performance tracking work?'],
    notes: 'Review process details.',
  },
  {
    title: 'Termination of Employment Policy',
    tier: 3,
    missingChars: 161,
    sensitivity: 'sensitive',
    group: 'SENSITIVE_REVIEW',
    approvalMode: 'individual',
    workstream: 'C8X-107BK',
    acceptanceQuestions: ['What is the termination of employment policy?'],
    notes: 'Legal implications. Excluded from Batch A for this reason.',
  },
];

/** Processing order: lowest risk first, sensitive pages last. */
export const GROUP_ORDER: readonly ProcessingGroup[] = [
  'BATCH_A',
  'BATCH_B',
  'BATCH_C',
  'INDIVIDUAL',
  'SENSITIVE_REVIEW',
];

export const EXPECTED_TOTALS = {
  pages: 38,
  missingChars: 98325,
  byGroup: { BATCH_A: 17, BATCH_B: 11, BATCH_C: 2, INDIVIDUAL: 5, SENSITIVE_REVIEW: 3 },
} as const;
