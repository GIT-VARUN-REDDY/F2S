import assert from 'node:assert/strict';
import { test } from 'node:test';
import { EMOJI_BURSTS, emojiSchema } from '../src/index';

test('pair sparks accept defaults and one custom emoji sequence', () => {
  for (const emoji of [...EMOJI_BURSTS, '🫶🏻', '👩🏽‍💻', '🇮🇳', '7️⃣', '🏳️‍🌈', '🐼']) {
    assert.deepEqual(emojiSchema.parse({ emoji }), { emoji });
  }
});

test('pair sparks reject arbitrary text, mixed emoji, and broken sequences', () => {
  for (const emoji of ['word', 'a❤️', '😂🔥', '7', '🏻', '🔥🏻', '🇮',
    '👩‍', '🐼\n', '<b>', ' 🐼 ', '🐼'.repeat(40), null]) {
    assert.equal(emojiSchema.safeParse({ emoji }).success, false, String(emoji));
  }
});
