/**
 * DEF-001 / DEF-002: fail-closed channel isolation for BD Slack events.
 *
 * DEF-001 (`app_mention`): an @mention is processed only when:
 *   - SLACK_CHANNEL_ID is configured (fail-closed when missing)
 *   - the event comes from that channel
 *   - the event is not from a bot or integration (bot_id / bot_message)
 *
 * DEF-002 (`message`): every message-handler path (bot cross-talk mentions,
 * active-thread replies, team triggers, proactive replies) is processed only
 * when:
 *   - SLACK_CHANNEL_ID is configured (fail-closed when missing)
 *   - the event comes from that channel (DMs, HR and all other channels are
 *     rejected; thread replies carry the parent channel id, so active-thread
 *     replies are checked too)
 *   - the subtype is a plain user/bot post (edits, deletes, joins, etc. ignored)
 *   - it is not this bot's own message
 *   - if it is a bot message, the sender is a known BD agent (so agent
 *     cross-talk keeps working but third-party integrations are ignored)
 */

export type MentionRejectReason = 'channel_not_configured' | 'wrong_channel' | 'bot_message';

export type ChannelMessageRejectReason =
  | 'channel_not_configured'
  | 'wrong_channel'
  | 'ignored_subtype'
  | 'self_message'
  | 'unknown_bot';

export interface MentionEventLike {
  channel?: string;
  bot_id?: string;
  subtype?: string;
}

export interface ChannelMessageEventLike extends MentionEventLike {
  user?: string;
}

type ChannelCheck =
  | { ok: true }
  | { ok: false; reason: 'channel_not_configured' | 'wrong_channel' };

/** Shared fail-closed allowlist check: only the configured BD channel is allowed. */
export function isAllowedChannel(
  channel: string | undefined,
  configuredChannelId: string | undefined
): ChannelCheck {
  if (!configuredChannelId) return { ok: false, reason: 'channel_not_configured' };
  if (!channel || channel !== configuredChannelId) return { ok: false, reason: 'wrong_channel' };
  return { ok: true };
}

export function isBotEvent(event: MentionEventLike): boolean {
  return !!event.bot_id || event.subtype === 'bot_message';
}

export function shouldProcessMention(
  event: MentionEventLike,
  configuredChannelId: string | undefined
): { ok: true } | { ok: false; reason: MentionRejectReason } {
  const channel = isAllowedChannel(event.channel, configuredChannelId);
  if (!channel.ok) return channel;
  if (isBotEvent(event)) return { ok: false, reason: 'bot_message' };
  return { ok: true };
}

/** Message subtypes that represent a real post the BD agents may respond to. */
const ALLOWED_MESSAGE_SUBTYPES = new Set<string | undefined>([
  undefined,
  'bot_message',
  'file_share',
  'thread_broadcast',
]);

export function shouldProcessChannelMessage(
  event: ChannelMessageEventLike,
  configuredChannelId: string | undefined,
  opts: { selfUserId?: string | null; knownAgentUserIds: Iterable<string> }
): { ok: true } | { ok: false; reason: ChannelMessageRejectReason } {
  const channel = isAllowedChannel(event.channel, configuredChannelId);
  if (!channel.ok) return channel;
  if (!ALLOWED_MESSAGE_SUBTYPES.has(event.subtype)) return { ok: false, reason: 'ignored_subtype' };
  if (opts.selfUserId && event.user === opts.selfUserId) {
    return { ok: false, reason: 'self_message' };
  }
  if (isBotEvent(event)) {
    const known = new Set(opts.knownAgentUserIds);
    if (!event.user || !known.has(event.user)) return { ok: false, reason: 'unknown_bot' };
  }
  return { ok: true };
}
