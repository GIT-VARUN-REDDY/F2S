// Run after building: node apps/web/scripts/test-invite.mjs
// Use CHROMIUM_PATH for a system Chromium instead of Playwright's bundled binary.
import assert from 'node:assert/strict';
import { chromium } from 'playwright';
import { preview } from 'vite';

const previewServer = await preview({
  root: new URL('..', import.meta.url).pathname,
  preview: { host: '127.0.0.1', port: 0 },
});
const { port } = previewServer.httpServer.address();
const origin = `http://127.0.0.1:${port}`;
const sample = 'QPX7C3M4';
// Compare to the home CTA so the test works with either a VITE_APK_URL
// deployment override or the baked-in release URL.
let browser;
try {
  browser = await chromium.launch({ executablePath: process.env.CHROMIUM_PATH });
  const mobile = await browser.newContext({
    viewport: { width: 360, height: 800 },
    isMobile: true,
    hasTouch: true,
    reducedMotion: 'reduce',
    permissions: ['clipboard-read', 'clipboard-write'],
  });
  const errors = [];
  const requests = [];
  await mobile.route('**/*', (route) => {
    const url = route.request().url();
    requests.push(url);
    return url.startsWith(origin) ? route.continue() : route.abort();
  });
  const page = await mobile.newPage();
  page.on('pageerror', (error) => errors.push(error));
  const heading = page.locator('main h1');
  const code = page.getByLabel('Your invite code');
  const download = page.getByRole('link', { name: 'Download Android beta (.apk)', exact: true });

  await page.goto(origin);
  const homeDownload = page.getByRole('link', { name: 'Android beta', exact: true });
  const homeUrl = await homeDownload.getAttribute('href');
  assert.ok(homeUrl);

  const res = await page.goto(`${origin}/invite#${sample}`);
  assert.equal(res.status(), 200);
  assert.ok(!(await res.text()).includes(sample), 'code must never appear in server HTML');
  await heading.waitFor();
  assert.equal(await code.inputValue(), sample);
  assert.equal(await download.getAttribute('href'), homeUrl);
  assert.match(await download.getAttribute('rel'), /\bnoreferrer\b/);
  assert.equal(await page.locator('link[rel="canonical"]').getAttribute('href').then((url) => new URL(url).pathname), '/invite');
  assert.match(await page.locator('meta[name="robots"]').getAttribute('content'), /\bnoindex\b/);
  assert.ok(!(await page.locator('head').innerHTML()).includes(sample));
  assert.equal(await page.locator('main form').count(), 0);
  for (const width of [320, 360, 390]) {
    await page.setViewportSize({ width, height: 800 });
    const layout = await page.evaluate(() => {
      const card = document.querySelector('.android-invite__card').getBoundingClientRect();
      return {
        width: innerWidth,
        scrollWidth: document.documentElement.scrollWidth,
        left: card.left,
        right: card.right,
        top: card.top,
        navbarBottom: document.querySelector('.nav__inner').getBoundingClientRect().bottom,
      };
    });
    assert.ok(layout.scrollWidth <= layout.width && layout.left >= 0 && layout.right <= layout.width && layout.top >= layout.navbarBottom,
      `invite page must fit ${width}px: ${JSON.stringify(layout)}`);
  }
  if (process.env.INVITE_SCREENSHOT) await page.screenshot({ path: process.env.INVITE_SCREENSHOT });

  const copy = page.getByRole('button', { name: 'Copy code' });
  await copy.click();
  await page.getByText('Invite code copied.').waitFor();
  assert.equal(await page.evaluate(() => navigator.clipboard.readText()), sample);

  await page.evaluate(() => Object.defineProperty(navigator, 'clipboard', { value: {
    writeText: () => Promise.reject(new DOMException('Blocked', 'NotAllowedError')),
  } }));
  await copy.click();
  await page.getByText(/Automatic copy unavailable/).waitFor();
  assert.deepEqual(await code.evaluate((input) => [
    input === document.activeElement, input.selectionStart, input.selectionEnd,
  ]), [true, 0, sample.length]);

  await page.evaluate(() => { window.location.hash = 'AX2'; });
  await code.waitFor({ state: 'detached' });
  await page.getByRole('heading', { name: 'Download Pairzee for Android' }).waitFor();
  assert.equal(await download.getAttribute('href'), homeUrl);

  await page.evaluate(() => { window.location.hash = 'O0I12ABZ'; });
  await page.getByRole('heading', { name: 'Download Pairzee for Android' }).waitFor();
  assert.equal(await code.count(), 0);
  // A code in the query must not be interpreted or rendered.
  await page.goto(`${origin}/invite?code=QPX7C3N5#abcd2345`);
  assert.equal(await code.count(), 0);
  await page.getByRole('heading', { name: 'Download Pairzee for Android' }).waitFor();
  await page.goto(`${origin}/signin`);
  await page.getByRole('heading', { name: 'Pairzee is now Android only' }).waitFor();
  assert.equal(await page.locator('main form').count(), 0);

  assert.ok(requests.every((url) => !url.includes(sample) && !new URL(url).pathname.startsWith('/api/')));
  assert.deepEqual(errors, []);
  console.log('Invite smoke passed: Android-only routing, 320–390 px, valid/invalid fragment, copy/denial, no code in requests or page metadata.');
} finally {
  try {
    await browser?.close();
  } finally {
    await new Promise((resolve) => previewServer.httpServer.close(resolve));
  }
}
