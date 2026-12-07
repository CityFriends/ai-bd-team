/**
 * DEF-001 regression tests: fail-closed app_mention channel and bot filtering.
 */
import { describe, it, expect } from 'vitest';
import { readFileSync } from 'fs';
import { dirname, join } from 'path';
import { fileURLToPath } from 'url';
import { shouldProcessMention } from '../mention-guard.js';

const BD_CHANNEL = 'C0BDCHANNEL';
const HR_CHANNEL = 'C0HRLEADERS';

describe('DEF-001 shouldProcessMention', () => {
  it('app_mention with missing SLACK_CHANNEL_ID → rejected (fail-closed)', () => {
    expect(shouldProcessMention({ channel: BD_CHANNEL }, '')).toEqual({
      ok: false,
      reason: 'channel_not_configured',
    });
    expect(shouldProcessMention({ channel: BD_CHANNEL }, undefined)).toEqual({
      ok: false,
      reason: 'channel_not_configured',
    });
  });

  it('app_mention in wrong channel → rejected', () => {
    expect(shouldProcessMention({ channel: HR_CHANNEL }, BD_CHANNEL)).toEqual({
      ok: false,
      reason: 'wrong_channel',
    });
  });

  it('app_mention from bot (has bot_id) → rejected', () => {
    expect(shouldProcessMention({ channel: BD_CHANNEL, bot_id: 'B123' }, BD_CHANNEL)).toEqual({
      ok: false,
      reason: 'bot_message',
    });
  });

  it('app_mention from integration (subtype=bot_message) → rejected', () => {
    expect(
      shouldProcessMention({ channel: BD_CHANNEL, subtype: 'bot_message' }, BD_CHANNEL)
    ).toEqual({ ok: false, reason: 'bot_message' });
  });

  it('app_mention in correct channel from human → processed', () => {
    expect(shouldProcessMention({ channel: BD_CHANNEL }, BD_CHANNEL)).toEqual({ ok: true });
  });

  it('Notion-style integration mention in HR channel → rejected', () => {
    const r = shouldProcessMention(
      { channel: HR_CHANNEL, bot_id: 'BNOTION', subtype: 'bot_message' },
      BD_CHANNEL
    );
    expect(r.ok).toBe(false);
  });
});

describe('DEF-001 handler wiring', () => {
  const src = readFileSync(join(dirname(fileURLToPath(import.meta.url)), '../agent.ts'), 'utf8');
  const start = src.indexOf("this.app.event('app_mention'");
  const handler = src.slice(start, src.indexOf("this.app.event('message'", start));

  it('app_mention handler calls shouldProcessMention with this.channelId', () => {
    expect(handler).toContain('shouldProcessMention(msg, this.channelId)');
  });

  it('guard runs before dedupe and before parseIncomingMessage/handleMessage', () => {
    const guardAt = handler.indexOf('shouldProcessMention(');
    expect(guardAt).toBeGreaterThan(-1);
    expect(guardAt).toBeLessThan(handler.indexOf('processedMessages.add'));
    expect(guardAt).toBeLessThan(handler.indexOf('parseIncomingMessage'));
    expect(guardAt).toBeLessThan(handler.indexOf('handleMessage'));
  });
});
