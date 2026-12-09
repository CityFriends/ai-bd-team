/**
 * DEF-002 regression tests: fail-closed channel isolation for the `message` handler.
 */
import { describe, it, expect } from 'vitest';
import { readFileSync } from 'fs';
import { dirname, join } from 'path';
import { fileURLToPath } from 'url';
import { shouldProcessChannelMessage } from '../mention-guard.js';

const BD_CHANNEL = 'C0BDCHANNEL';
const HR_CHANNEL = 'C0HRLEADERS';
const DM_CHANNEL = 'D0DIRECTMSG';
const SELF = 'U0SELFBOT';
const OTHER_AGENT = 'U0OTHERAGENT';
const HUMAN = 'U0HUMAN';
const opts = { selfUserId: SELF, knownAgentUserIds: [SELF, OTHER_AGENT] };

describe('DEF-002 shouldProcessChannelMessage', () => {
  it('missing SLACK_CHANNEL_ID → rejected (fail-closed)', () => {
    for (const cfg of ['', undefined]) {
      expect(shouldProcessChannelMessage({ channel: BD_CHANNEL, user: HUMAN }, cfg, opts)).toEqual({
        ok: false,
        reason: 'channel_not_configured',
      });
    }
  });

  it('human message in HR channel → rejected', () => {
    expect(
      shouldProcessChannelMessage({ channel: HR_CHANNEL, user: HUMAN }, BD_CHANNEL, opts)
    ).toEqual({ ok: false, reason: 'wrong_channel' });
  });

  it('message with no channel → rejected', () => {
    expect(shouldProcessChannelMessage({ user: HUMAN }, BD_CHANNEL, opts)).toEqual({
      ok: false,
      reason: 'wrong_channel',
    });
  });

  it('bot cross-talk @mention of this agent in HR channel → rejected', () => {
    expect(
      shouldProcessChannelMessage(
        { channel: HR_CHANNEL, user: OTHER_AGENT, bot_id: 'BOTHER' },
        BD_CHANNEL,
        opts
      )
    ).toEqual({ ok: false, reason: 'wrong_channel' });
  });

  it('active-thread reply in HR channel → rejected (thread replies carry parent channel)', () => {
    const event = { channel: HR_CHANNEL, user: HUMAN, thread_ts: '1700000000.000100' };
    expect(shouldProcessChannelMessage(event, BD_CHANNEL, opts)).toEqual({
      ok: false,
      reason: 'wrong_channel',
    });
  });

  it('DM to the BD bot → rejected', () => {
    expect(
      shouldProcessChannelMessage({ channel: DM_CHANNEL, user: HUMAN }, BD_CHANNEL, opts)
    ).toEqual({ ok: false, reason: 'wrong_channel' });
  });

  it('human message in allowed BD channel → processed', () => {
    expect(
      shouldProcessChannelMessage({ channel: BD_CHANNEL, user: HUMAN }, BD_CHANNEL, opts)
    ).toEqual({ ok: true });
    expect(
      shouldProcessChannelMessage(
        { channel: BD_CHANNEL, user: HUMAN, subtype: 'file_share' },
        BD_CHANNEL,
        opts
      )
    ).toEqual({ ok: true });
  });

  it('known BD agent bot message in allowed channel → processed (cross-talk preserved)', () => {
    expect(
      shouldProcessChannelMessage(
        { channel: BD_CHANNEL, user: OTHER_AGENT, bot_id: 'BOTHER' },
        BD_CHANNEL,
        opts
      )
    ).toEqual({ ok: true });
  });

  it('own message → rejected (self-loop)', () => {
    expect(
      shouldProcessChannelMessage(
        { channel: BD_CHANNEL, user: SELF, bot_id: 'BSELF' },
        BD_CHANNEL,
        opts
      )
    ).toEqual({ ok: false, reason: 'self_message' });
  });

  it('third-party integration bot (Notion-style) in allowed channel → rejected', () => {
    expect(
      shouldProcessChannelMessage(
        { channel: BD_CHANNEL, bot_id: 'BNOTION', subtype: 'bot_message' },
        BD_CHANNEL,
        opts
      )
    ).toEqual({ ok: false, reason: 'unknown_bot' });
    expect(
      shouldProcessChannelMessage(
        { channel: BD_CHANNEL, user: 'U0NOTIONAPP', bot_id: 'BNOTION' },
        BD_CHANNEL,
        opts
      )
    ).toEqual({ ok: false, reason: 'unknown_bot' });
  });

  it('non-post subtypes (edits, deletes, joins) → rejected', () => {
    for (const subtype of ['message_changed', 'message_deleted', 'channel_join']) {
      expect(
        shouldProcessChannelMessage({ channel: BD_CHANNEL, user: HUMAN, subtype }, BD_CHANNEL, opts)
      ).toEqual({ ok: false, reason: 'ignored_subtype' });
    }
  });
});

describe('DEF-002 handler wiring', () => {
  const src = readFileSync(join(dirname(fileURLToPath(import.meta.url)), '../agent.ts'), 'utf8');
  const start = src.indexOf("this.app.event('message'");
  const handler = src.slice(start, src.indexOf('private async parseIncomingMessage', start));

  it('message handler calls shouldProcessChannelMessage with this.channelId', () => {
    expect(start).toBeGreaterThan(-1);
    expect(handler).toContain('shouldProcessChannelMessage(msg, this.channelId');
    expect(handler).toContain('selfUserId: this.slackUserId');
    expect(handler).toContain('knownAgentUserIds: Object.keys(AGENT_SLACK_IDS)');
  });

  it('guard runs before logging, dedupe, active-thread check, and handleMessage', () => {
    const guardAt = handler.indexOf('shouldProcessChannelMessage(');
    expect(guardAt).toBeGreaterThan(-1);
    for (const marker of [
      '[DEBUG]',
      'processedMessages.has',
      'activeThreads.has',
      'isTeamTrigger =',
      'processedMessages.add',
      'parseIncomingMessage',
      'handleMessage',
    ]) {
      const at = handler.indexOf(marker);
      expect(at, marker).toBeGreaterThan(-1);
      expect(guardAt, marker).toBeLessThan(at);
    }
  });

  it('guard rejection returns before any processing', () => {
    const guardBlock = handler.slice(handler.indexOf('if (!guard.ok)'));
    const ret = guardBlock.indexOf('return;');
    expect(ret).toBeGreaterThan(-1);
    expect(ret).toBeLessThan(guardBlock.indexOf('processedMessages'));
  });
});
