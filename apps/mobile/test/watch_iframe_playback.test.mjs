// Runs without Flutter: node --test test/watch_iframe_playback.test.mjs
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import vm from 'node:vm';

const source = readFileSync(new URL('../lib/features/pair/watch_tab.dart', import.meta.url), 'utf8');
const iframe = source.match(/<script>\n([\s\S]+?)<\/script>/)[1]
  .replaceAll('$' + '{jsonEncode(id)}', '"abcdefghijk"')
  .replaceAll('$' + '{jsonEncode(origin)}', '"https://app.pairzee"');

function fixture() {
  const states = { PLAYING: 1, PAUSED: 2, BUFFERING: 3, UNSTARTED: -1, CUED: 5, ENDED: 0 };
  let state = states.PAUSED;
  let position = 0;
  let hooks;
  let plays = 0;
  const messages = [];
  const player = {
    getDuration: () => 100,
    getCurrentTime: () => position,
    getPlayerState: () => state,
    seekTo: (next) => { position = next; state = states.BUFFERING; },
    playVideo: () => { plays++; },
    pauseVideo: () => { state = states.PAUSED; },
  };
  const ctx = vm.createContext({
    YT: { PlayerState: states, Player: function (_, options) { hooks = options.events; return player; } },
    PairzeeWatch: { postMessage: (value) => messages.push(JSON.parse(value).type) },
  });
  vm.runInContext(iframe + '\nonYouTubeIframeAPIReady()', ctx);
  hooks.onReady();
  return {
    sync: (playing, target) => ctx.syncPlayer(playing, target),
    hide: () => ctx.pauseLocalPlayer(),
    event: (name) => { state = states[name]; hooks.onStateChange({ data: state }); },
    get plays() { return plays; },
    messages,
  };
}

test('reopening a playing room seeks and requests playback even during seek buffering', () => {
  const f = fixture();
  f.sync(true, 10);
  assert.equal(f.plays, 1);
  f.event('PLAYING');
  f.hide();
  f.event('PAUSED');
  f.sync(true, 20);
  assert.equal(f.plays, 2);
  assert.equal(f.messages.at(-1), 'idle');
});

test('a paused room does not autoplay; a late playing callback cannot resume it', () => {
  const f = fixture();
  f.hide();
  f.sync(false, 20);
  f.event('PLAYING');
  assert.equal(f.plays, 0);
  assert.ok(!f.messages.includes('playing'));
});

test('an unexpected pause is reported locally and heartbeats do not restart it', () => {
  const f = fixture();
  f.sync(true, 10);
  f.event('PLAYING');
  f.event('PAUSED');
  f.sync(true, 17);
  assert.equal(f.messages.at(-1), 'autoplayBlocked');
  assert.equal(f.plays, 1);
  f.sync(false, 17);
  f.sync(true, 17);
  assert.equal(f.plays, 2);
});
