/**
 * HR Answer Pipeline — Dependency-Injected Orchestrator
 *
 * Chains: question validation → authorized retrieval → safe prompt
 * assembly → LLM generation → strict parsing → citation validation
 * → employee-safe result.
 *
 * Security contract:
 *   - Retrieval authorization is enforced by the injected retrieval
 *     function (SECURITY DEFINER RPC with signed identity tokens).
 *   - Callers cannot supply arbitrary "authorized" chunks.
 *   - The pipeline never returns unvalidated model text.
 *   - Feature gates are enforced by the LLM client.
 *   - No credentials, prompts, or policy content are logged.
 *
 * This module is independent of Slack formatting and delivery.
 */

import type { HRReaderPool } from '../database/hr-client.js';
import type { RetrievalResult } from '../notion/retrieval.js';
import type { HRLLMClientConfig } from './hr-llm-client.js';
import { createHRLLMClient } from './hr-llm-client.js';
import {
  assemblePrompt,
  finalizeAnswer,
  HR_ABSTENTION_MESSAGE,
  type HRAnswerResult,
  type AssemblePromptOptions,
} from './hr-answer-foundation.js';
import type { ConversationTurn } from '../slack/conversation-context.js';

// ── Pipeline Result ─────────────────────────────────────────

export type HRPipelineResult =
  | (HRAnswerResult & { ok: true })
  | {
      ok: false;
      code:
        | 'disabled'
        | 'retrieval_error'
        | 'no_evidence'
        | 'invalid_question'
        | 'prompt_too_large'
        | 'llm_error'
        | 'llm_parse_error'
        | 'citation_error'
        | 'unsafe_output';
      /** Safe, employee-facing fallback message. Never contains raw model output. */
      fallbackMessage: string;
    };

const FALLBACK_DISABLED = 'HR AI assistance is not currently available.';
const FALLBACK_RETRIEVAL =
  'I was unable to look up HR information right now. Please try again later or contact your HR team.';
const FALLBACK_NO_EVIDENCE = HR_ABSTENTION_MESSAGE;
const FALLBACK_QUESTION =
  "I couldn't understand that question. Please try rephrasing it in a shorter, simpler way.";
const FALLBACK_LLM =
  'I encountered an issue generating a response. Please try again later or contact your HR team.';
const FALLBACK_PARSE = FALLBACK_LLM;
const FALLBACK_CITATION = FALLBACK_LLM;
const FALLBACK_UNSAFE = FALLBACK_LLM;
const FALLBACK_PROMPT =
  'That question is too complex for me to process right now. Please try a shorter question or contact your HR team.';
const FALLBACK_AMBIGUOUS =
  "It looks like you're asking a follow-up question. To continue a previous conversation, " +
  'please reply in that thread. For a new question, try including more context ' +
  '(e.g., "Can I carry over PTO days?" instead of "Can I carry them over?").';

// ── Pipeline Dependencies ───────────────────────────────────

/**
 * Retrieval function signature matching retrieveForUser().
 * Injected to keep the pipeline testable without a real database.
 */
export type RetrievalFn = (
  readerPool: HRReaderPool,
  signingSecret: string,
  queryText: string,
  slackUserId: string
) => Promise<RetrievalResult>;

export interface HRPipelineConfig {
  /** The authorized reader pool for the HR database. */
  readerPool: HRReaderPool;
  /** HMAC signing secret for identity tokens. */
  signingSecret: string;
  /** LLM client configuration (transport + optional timeout). */
  llmConfig: HRLLMClientConfig;
  /** Retrieval function — injected for testability. */
  retrieveFn: RetrievalFn;
}

// ── Diagnostic Logging ─────────────────────────────────────

/**
 * Structured diagnostic log for pipeline failures.
 * Never logs employee message content, credentials, or policy text.
 */
function logPipelineFailure(
  correlationId: string,
  stage: 'retrieval' | 'prompt' | 'llm' | 'validation',
  code: string,
  details?: { retrievalError?: string; llmCode?: string; chunkCount?: number }
): void {
  // eslint-disable-next-line no-console
  console.error(
    `[HR Pipeline] FAILURE cid=${correlationId} stage=${stage} code=${code}` +
      (details?.retrievalError ? ` retrieval_error="${details.retrievalError}"` : '') +
      (details?.llmCode ? ` llm_code=${details.llmCode}` : '') +
      (details?.chunkCount !== undefined ? ` chunks=${details.chunkCount}` : '')
  );
}

// ── Pipeline ────────────────────────────────────────────────

/**
 * Options for pipeline execution.
 */
export interface PipelineOptions {
  /**
   * Correlation ID for diagnostic logging.
   * If not provided, failures are not logged (for backward compatibility).
   */
  correlationId?: string;
  /**
   * Prior conversation turns for follow-up context.
   * Provides context only — retrieval is always performed fresh.
   */
  conversationHistory?: ConversationTurn[];
}

// ── Ambiguous Question Detection ──────────────────────────

/**
 * Pronouns and vague references that suggest a follow-up question.
 * These words without topic context indicate the question depends on
 * prior conversation that may not be available.
 */
const AMBIGUOUS_PRONOUNS = /\b(them|they|it|that|this|those|these|the same|my|their)\b/i;

/**
 * HR topic keywords that anchor a question to a specific subject.
 * If a question contains these, it's not considered ambiguous.
 */
const TOPIC_ANCHORS =
  /\b(pto|vacation|time off|leave|sick|parental|maternity|paternity|benefits|insurance|401k|health|medical|dental|vision|remote|wfh|work from home|salary|pay|bonus|expense|travel|holiday|onboarding|performance|termination|resignation|harassment|discrimination|timekeeping|timesheet)\b/i;

/**
 * Detect if a question appears to be an ambiguous follow-up.
 *
 * A question is ambiguous if it:
 * 1. Contains pronouns/vague references (them, it, that, etc.)
 * 2. Does NOT contain topic-anchoring keywords
 * 3. Is being asked without conversation context
 *
 * Examples:
 * - "can I carry them over?" → ambiguous (no topic anchor)
 * - "can I carry over my PTO?" → NOT ambiguous (has "PTO")
 * - "does that cover dependents?" → ambiguous
 * - "does health insurance cover dependents?" → NOT ambiguous
 */
function isAmbiguousFollowUp(question: string, hasConversationContext: boolean): boolean {
  // If we have conversation context, the question isn't ambiguous
  // because we can resolve the pronouns from prior turns
  if (hasConversationContext) return false;

  // Check if the question has vague references
  const hasVagueReference = AMBIGUOUS_PRONOUNS.test(question);
  if (!hasVagueReference) return false;

  // Check if the question has topic anchors that make it self-contained
  const hasTopicAnchor = TOPIC_ANCHORS.test(question);
  if (hasTopicAnchor) return false;

  // Question has vague references without topic anchors and no context
  return true;
}

// ── Query Augmentation ─────────────────────────────────────

/**
 * HR topic keywords to extract from conversation context.
 * When a follow-up question is ambiguous (e.g., "can I carry them over?"),
 * we inject topic keywords from the prior turn to help retrieval.
 */
const TOPIC_KEYWORDS: Array<{ pattern: RegExp; keywords: string[] }> = [
  { pattern: /\b(pto|paid time off|vacation|time off|days off)\b/i, keywords: ['PTO', 'vacation'] },
  { pattern: /\b(sick|illness|medical leave)\b/i, keywords: ['sick leave', 'illness'] },
  { pattern: /\b(parental|maternity|paternity|family leave)\b/i, keywords: ['parental leave'] },
  { pattern: /\b(remote|work from home|wfh|hybrid)\b/i, keywords: ['remote work', 'WFH'] },
  { pattern: /\b(benefits|insurance|401k|dental|vision)\b/i, keywords: ['benefits', 'insurance'] },
  { pattern: /\b(travel|expense|reimburs)\b/i, keywords: ['travel', 'expense'] },
  { pattern: /\b(onboarding|new hire|orientation)\b/i, keywords: ['onboarding'] },
  { pattern: /\b(performance|review|evaluation)\b/i, keywords: ['performance', 'review'] },
  { pattern: /\b(salary|compensation|pay|bonus)\b/i, keywords: ['compensation', 'salary'] },
  { pattern: /\b(termination|resignation|separation)\b/i, keywords: ['termination', 'separation'] },
];

/**
 * Augment a question with topic keywords from conversation context.
 *
 * For follow-up questions with pronouns ("can I carry them over?"),
 * the original question may not contain enough keywords for retrieval.
 * This function extracts topic keywords from the most recent conversation
 * turn and appends them to the query for retrieval purposes only.
 *
 * The augmented query is NOT shown to the LLM — it's purely for retrieval.
 * This preserves natural language in the prompt while improving recall.
 *
 * Returns the original question if no augmentation is needed.
 */
function augmentQueryWithContext(
  question: string,
  conversationHistory?: ConversationTurn[]
): string {
  // No augmentation if no history
  if (!conversationHistory || conversationHistory.length === 0) {
    return question;
  }

  // Check if the question already has strong topic keywords
  // If so, no augmentation needed
  for (const { pattern } of TOPIC_KEYWORDS) {
    if (pattern.test(question)) {
      return question; // Question already has topic keywords
    }
  }

  // Extract topic keywords from the most recent turn
  const recentTurn = conversationHistory[conversationHistory.length - 1];
  const contextText = `${recentTurn.question} ${recentTurn.answer}`;

  const extractedKeywords: string[] = [];
  for (const { pattern, keywords } of TOPIC_KEYWORDS) {
    if (pattern.test(contextText)) {
      extractedKeywords.push(...keywords);
    }
  }

  // No augmentation if no topic keywords found in context
  if (extractedKeywords.length === 0) {
    return question;
  }

  // Deduplicate and limit keywords
  const uniqueKeywords = [...new Set(extractedKeywords)].slice(0, 3);

  // Append keywords to query for retrieval (not visible to LLM)
  return `${question} [context: ${uniqueKeywords.join(', ')}]`;
}

/**
 * Execute the full HR answer pipeline for an employee question.
 *
 * The pipeline is fail-closed at every stage:
 *   - Disabled gates → safe message, no LLM call.
 *   - Retrieval failure → safe message, no LLM call.
 *   - No evidence → safe abstention, no LLM call.
 *   - LLM failure → safe message.
 *   - Invalid model output → safe message.
 *   - Unauthorized citations → safe message.
 *
 * Never returns raw model text to the employee.
 *
 * For follow-up questions, the conversationHistory provides context to the
 * LLM to resolve pronouns and understand topic continuity. However, retrieval
 * is always performed fresh — conversation history does NOT authorize citations.
 */
export async function executeHRPipeline(
  config: HRPipelineConfig,
  question: string,
  slackUserId: string,
  options?: string | PipelineOptions
): Promise<HRPipelineResult> {
  // Handle backward compatibility: string = correlationId, object = options
  const resolvedOptions: PipelineOptions =
    typeof options === 'string' ? { correlationId: options } : options || {};
  const { correlationId, conversationHistory } = resolvedOptions;

  // 0. Query augmentation: inject topic keywords from conversation context
  //    This helps retrieval find relevant chunks for follow-up questions
  //    like "can I carry them over?" when the prior turn was about PTO.
  //    The augmented query is for retrieval ONLY — the original question
  //    is used for the LLM prompt to preserve natural language.
  const augmentedQuery = augmentQueryWithContext(question, conversationHistory);

  // 1. Authorized retrieval (feature-gated internally by retrieveForUser)
  let retrieval: RetrievalResult;
  try {
    retrieval = await config.retrieveFn(
      config.readerPool,
      config.signingSecret,
      augmentedQuery,
      slackUserId
    );
  } catch {
    if (correlationId) {
      logPipelineFailure(correlationId, 'retrieval', 'retrieval_exception');
    }
    return { ok: false, code: 'retrieval_error', fallbackMessage: FALLBACK_RETRIEVAL };
  }

  if (retrieval.error) {
    if (correlationId) {
      logPipelineFailure(correlationId, 'retrieval', 'retrieval_error', {
        retrievalError: retrieval.error.slice(0, 100), // Truncate for safety
      });
    }
    return { ok: false, code: 'retrieval_error', fallbackMessage: FALLBACK_RETRIEVAL };
  }

  // 2. Assemble prompt from validated question and authorized chunks
  const promptOptions: AssemblePromptOptions = {};
  if (conversationHistory && conversationHistory.length > 0) {
    promptOptions.conversationHistory = conversationHistory;
  }
  const promptResult = assemblePrompt(question, retrieval.chunks, promptOptions);
  if (!promptResult.ok) {
    if (correlationId) {
      logPipelineFailure(correlationId, 'prompt', promptResult.code, {
        chunkCount: retrieval.chunks.length,
      });
    }

    // For no_evidence, check if this appears to be an ambiguous follow-up
    // question that would benefit from thread context guidance
    let fallback: string;
    if (promptResult.code === 'no_evidence') {
      const hasContext = !!(conversationHistory && conversationHistory.length > 0);
      if (isAmbiguousFollowUp(question, hasContext)) {
        fallback = FALLBACK_AMBIGUOUS;
      } else {
        fallback = FALLBACK_NO_EVIDENCE;
      }
    } else if (promptResult.code === 'prompt_too_large') {
      fallback = FALLBACK_PROMPT;
    } else {
      fallback = FALLBACK_QUESTION;
    }
    return { ok: false, code: promptResult.code, fallbackMessage: fallback };
  }

  // 3. LLM generation (feature-gated by the LLM client)
  const llmClient = createHRLLMClient(config.llmConfig);
  const llmResult = await llmClient.complete(promptResult.request);

  if (!llmResult.ok) {
    if (correlationId) {
      logPipelineFailure(correlationId, 'llm', llmResult.code, {
        llmCode: llmResult.code,
        chunkCount: retrieval.chunks.length,
      });
    }
    if (llmResult.code === 'disabled') {
      return { ok: false, code: 'disabled', fallbackMessage: FALLBACK_DISABLED };
    }
    return { ok: false, code: 'llm_error', fallbackMessage: FALLBACK_LLM };
  }

  // 4. Validate and finalize the model's response
  const answerResult = finalizeAnswer(llmResult.text, promptResult.authorizedChunks);

  if (!answerResult.ok) {
    if (correlationId) {
      logPipelineFailure(correlationId, 'validation', answerResult.code, {
        chunkCount: retrieval.chunks.length,
      });
    }
    const fallback =
      answerResult.code === 'unsafe_output'
        ? FALLBACK_UNSAFE
        : answerResult.code === 'citation_error'
          ? FALLBACK_CITATION
          : FALLBACK_PARSE;
    return { ok: false, code: answerResult.code, fallbackMessage: fallback };
  }

  return answerResult;
}
