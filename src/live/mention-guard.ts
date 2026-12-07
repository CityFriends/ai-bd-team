/**
 * DEF-001: fail-closed guard for Slack `app_mention` events.
 *
 * An @mention is processed only when:
 *   - SLACK_CHANNEL_ID is configured (fail-closed when missing)
 *   - the event comes from that channel
 *   - the event is not from a bot or integration (bot_id / bot_message)
 *
 * Bot-to-bot cross-talk is still handled by the `message` handler, because
 * rejected mentions are never added to the dedupe set.
 */

export type MentionRejectReason = 'channel_not_configured' | 'wrong_channel' | 'bot_message';

export interface MentionEventLike {
  channel?: string;
  bot_id?: string;
  subtype?: string;
}

export function shouldProcessMention(
  event: MentionEventLike,
  configuredChannelId: string | undefined
): { ok: true } | { ok: false; reason: MentionRejectReason } {
  if (!configuredChannelId) return { ok: false, reason: 'channel_not_configured' };
  if (event.channel !== configuredChannelId) return { ok: false, reason: 'wrong_channel' };
  if (event.bot_id || event.subtype === 'bot_message') return { ok: false, reason: 'bot_message' };
  return { ok: true };
}
