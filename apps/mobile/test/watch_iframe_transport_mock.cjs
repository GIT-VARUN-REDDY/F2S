// Run from apps/mobile: node test/watch_iframe_transport_mock.cjs.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const dart = fs.readFileSync(path.join(__dirname, '../lib/features/pair/watch_tab.dart'), 'utf8');
const open = dart.indexOf('let player, ready=');
const close = dart.indexOf('</script>', open);
assert.ok(open >= 0 && close > open, 'Find exact embedded YouTube player script');
const script = dart.slice(open, close).replace(/\$\{jsonEncode\([^)]+\)\}/g, '"fixture"');
const states = {PLAYING: 1, PAUSED: 2, BUFFERING: 3, ENDED: 0, UNSTARTED: -1, CUED: 5};
const messages = [];
let state = states.PAUSED, position = 12, callbacks, starts = 0, pauses = 0, seeks = 0;
class MockPlayer {
  constructor(_id, options) { callbacks = options.events; }
  getDuration() { return 300; }
  getPlayerState() { return state; }
  getCurrentTime() { return position; }
  playVideo() { starts++; state = states.PLAYING; callbacks.onStateChange({data: state}); }
  pauseVideo() { pauses++; state = states.PAUSED; callbacks.onStateChange({data: state}); }
  seekTo(next) {
    seeks++;
    position = next;
    state = states.PAUSED;
    callbacks.onStateChange({data: state});
  }
}
const runtime = vm.createContext({
  YT: {Player: MockPlayer, PlayerState: states},
  PairzeeWatch: {postMessage: (json) => messages.push(JSON.parse(json).type)},
});
const run = (source) => vm.runInContext(source, runtime);
run(script);
run('onYouTubeIframeAPIReady()');
callbacks.onReady();
run('syncPlayer(true, 12)');
assert.equal(starts, 1);
assert.equal(messages.at(-1), 'playing');

run('syncPlayer(true, 25)');
assert.equal(seeks, 1);
assert.equal(messages.at(-1), 'idle', 'Drift PAUSED is not autoplay denial');
run('syncPlayer(true, 25)');
assert.equal(starts, 1, 'A heartbeat must not blindly retry play');

state = states.PLAYING;
callbacks.onStateChange({data: state});
const count = messages.length;
callbacks.onStateChange({data: states.PAUSED});
callbacks.onAutoplayBlocked();
assert.equal(messages.length, count, 'Ignore stale PAUSED/blocked while playing');

run('syncPlayer(false, 25)');
assert.equal(pauses, 1);
state = states.PLAYING;
callbacks.onStateChange({data: state});
assert.equal(pauses, 2, 'Reject delayed PLAYING after room pause');
assert.ok(!messages.includes('autoplayBlocked'));

run('syncPlayer(true, 25)');
state = states.PAUSED;
callbacks.onAutoplayBlocked();
assert.equal(messages.at(-1), 'autoplayBlocked', 'Real browser denial is surfaced');
console.log('PASS: Watch iframe transport');
