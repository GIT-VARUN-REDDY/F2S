import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { createServer, type Server } from 'node:http';
import type { AddressInfo } from 'node:net';
import type { Browser } from 'playwright-core';
import { BrowserSession, launchBrowser } from '../src/session';

/** Drives a real Chromium through BrowserSession: frames, mouse, keyboard, wheel, history, SSRF guard. */

const PAGE = `<!doctype html><title>demo</title><body style="margin:0">
<button id="b" style="position:absolute;left:100px;top:100px;width:200px;height:80px" onclick="this.textContent='clicked'">go</button>
<input id="i" style="position:absolute;left:100px;top:250px;width:300px;height:40px">
<div style="height:4000px"></div>`;

let server: Server;
let base = '';
let browser: Browser;
const sessions: BrowserSession[] = [];

const until = async (fn: () => boolean | Promise<boolean>, ms = 8000, label = 'condition') => {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    if (await fn()) return;
    await new Promise((r) => setTimeout(r, 40));
  }
  throw new Error(`timed out waiting for ${label}`);
};

function make(allowPrivate: boolean) {
  const seen = { frames: 0, notices: [] as string[], navs: 0 };
  const s = new BrowserSession(browser, {
    allowPrivate,
    onFrame: () => void (seen.frames += 1),
    onNav: () => void (seen.navs += 1),
    onNotice: (m) => void seen.notices.push(m),
    onClosed: () => undefined,
  });
  sessions.push(s);
  return { s, seen };
}

before(async () => {
  server = createServer((req, res) => {
    res.writeHead(200, { 'content-type': 'text/html' }).end(req.url === '/two' ? '<title>two</title><h1>two</h1>' : PAGE);
  });
  await new Promise<void>((r) => server.listen(0, '127.0.0.1', r));
  base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  browser = await launchBrowser({ noSandbox: true });
});

after(async () => {
  await Promise.all(sessions.map((s) => s.close()));
  await browser?.close();
  server?.close();
});

test('streams frames, and the controller can click, type, scroll and navigate', async () => {
  const { s, seen } = make(true);
  await s.start();
  await until(() => seen.frames > 0, 8000, 'first frame');
  assert.ok(s.lastFrame && s.lastFrame[0] === 0xff && s.lastFrame[1] === 0xd8, 'frame is a JPEG');

  await s.go(base);
  await until(async () => (await s.page.title()) === 'demo', 8000, 'page load');

  // Click the button by viewport coordinates, exactly as the remote client would.
  await s.mouse({ type: 'move', x: 150, y: 130 });
  await s.mouse({ type: 'down', x: 150, y: 130 });
  await s.mouse({ type: 'up', x: 150, y: 130 });
  await until(async () => (await s.page.textContent('#b')) === 'clicked', 4000, 'click');

  // Focus the input, type with key events, then paste-style text.
  await s.mouse({ type: 'down', x: 200, y: 270 });
  await s.mouse({ type: 'up', x: 200, y: 270 });
  for (const k of ['h', 'i']) {
    await s.key('down', k);
    await s.key('up', k);
  }
  await s.text(' there');
  await until(async () => (await s.page.inputValue('#i')) === 'hi there', 4000, 'typing');

  await s.key('down', 'Backspace');
  await s.key('up', 'Backspace');
  await until(async () => (await s.page.inputValue('#i')) === 'hi ther', 4000, 'backspace');

  await s.mouse({ type: 'wheel', x: 400, y: 400, dy: 600 });
  await until(async () => (await s.page.evaluate(() => window.scrollY)) > 100, 4000, 'wheel scroll');

  // History + nav state.
  await s.go(`${base}/two`);
  await until(async () => (await s.page.title()) === 'two', 6000, 'second page');
  await until(() => s.nav.canGoBack, 4000, 'canGoBack');
  await s.back();
  await until(async () => (await s.page.title()) === 'demo', 6000, 'back');
  await until(() => s.nav.canGoForward, 4000, 'canGoForward');
});

test('refuses private and metadata destinations, and non-http schemes', async () => {
  const { s, seen } = make(false);
  await s.start();
  await s.go(`${base}/`); // 127.0.0.1 — private
  await s.go('http://169.254.169.254/latest/meta-data/');
  await s.go('file:///etc/passwd');
  await s.go('javascript:alert(1)');
  assert.equal(seen.notices.length, 4, seen.notices.join(' | '));
  assert.equal(s.page.url(), 'about:blank', 'the page never navigated');
});

test('closing a session tears down its context', async () => {
  const { s } = make(true);
  await s.start();
  await s.close('test');
  await assert.rejects(() => s.page.title());
});
