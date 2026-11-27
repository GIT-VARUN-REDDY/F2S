/**
 * Static snapshots of the public routes, so crawlers and link-preview bots get real HTML
 * (headline, copy, title, meta tags, JSON-LD) without having to run any JavaScript.
 *
 *   npm run build:seo -w @twyne/web
 *
 * How it works: serve `dist/` locally, open each public route in headless Chromium with the
 * API answering "not signed in", wait until the page has rendered, and write the resulting
 * HTML to `dist/<route>/index.html`. The SPA bundle is kept in the snapshot, so real visitors
 * still get the full app: it simply takes over from the static markup.
 *
 * Host the result with "try the file, then the folder's index.html, then /index.html"
 * (see deploy/nginx.web.conf).
 */
import { createServer } from 'node:http';
import { readFile, writeFile, mkdir, stat } from 'node:fs/promises';
import { dirname, extname, join, normalize, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { chromium } from 'playwright';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const dist = process.env.DIST_DIR ? resolve(process.env.DIST_DIR) : join(root, 'dist');

/**
 * Keep in sync with PUBLIC_ROUTES in vite.config.ts.
 * The last entry renders the not-found page into 404.html, which the web server returns with a real 404 status
 * (so unknown URLs are never indexed as soft 404s).
 */
const PAGES = [
  { route: '/', out: 'index.html' },
  { route: '/signup', out: 'signup/index.html' },
  { route: '/safety', out: 'safety/index.html' },
  { route: '/privacy', out: 'privacy/index.html' },
  { route: '/terms', out: 'terms/index.html' },
  { route: '/this-page-does-not-exist', out: '404.html' },
];

const TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript',
  '.css': 'text/css',
  '.json': 'application/json',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.webmanifest': 'application/manifest+json',
  '.txt': 'text/plain',
  '.xml': 'application/xml',
  '.map': 'application/json',
};

async function fileFor(urlPath) {
  const clean = normalize(decodeURIComponent(urlPath.split('?')[0])).replace(/^(\.\.[/\\])+/, '');
  const candidate = join(dist, clean);
  try {
    const s = await stat(candidate);
    if (s.isFile()) return candidate;
  } catch {
    /* fall through to the SPA shell */
  }
  return join(dist, 'index.html'); // original shell, not a previous snapshot
}

// The shell must stay pristine while snapshots are being written next to it.
const shell = await readFile(join(dist, 'index.html'), 'utf8');

const server = createServer(async (req, res) => {
  try {
    const file = await fileFor(req.url ?? '/');
    const body = file.endsWith('index.html') && !req.url.includes('.') ? shell : await readFile(file);
    res.writeHead(200, { 'content-type': TYPES[extname(file)] ?? 'application/octet-stream' });
    res.end(body);
  } catch (err) {
    res.writeHead(500).end(String(err));
  }
});
await new Promise((ok) => server.listen(0, '127.0.0.1', ok));
const origin = `http://127.0.0.1:${server.address().port}`;

const browser = await chromium.launch();
let failed = 0;

try {
  for (const { route, out: outFile } of PAGES) {
    const page = await browser.newPage({ viewport: { width: 1280, height: 900 } });
    // Never reach the real API or the font CDN while snapshotting.
    await page.route('**/api/**', (r) =>
      r.fulfill({ status: 401, contentType: 'application/json', body: JSON.stringify({ error: { code: 'UNAUTHENTICATED', message: 'Sign in to continue' } }) }),
    );
    await page.route(/fonts\.(googleapis|gstatic)\.com/, (r) => r.abort());

    await page.goto(origin + route, { waitUntil: 'load' });
    try {
      await page.waitForSelector('main h1', { timeout: 15_000 });
      // CTAs stay hidden until the session check answers; wait for them so the snapshot is final.
      await page.waitForFunction(() => !document.querySelector('.is-pending'), null, { timeout: 8_000 });
    } catch {
      console.error(`✗ ${route}: the page did not finish rendering`);
      failed++;
      await page.close();
      continue;
    }
    await page.waitForTimeout(250);

    const html = await page.evaluate(() => {
      // Drop anything that only makes sense in a live tab.
      document.querySelectorAll('.toasts, .bursts, .dock').forEach((n) => n.remove());
      return '<!doctype html>\n' + document.documentElement.outerHTML;
    });

    const title = await page.title();
    const h1s = await page.locator('h1').count();
    const out = join(dist, outFile);
    await mkdir(dirname(out), { recursive: true });
    await writeFile(out, html);
    console.log(`✓ ${route.padEnd(26)} → ${out.replace(dist, 'dist')}  (${(html.length / 1024).toFixed(1)} KB, "${title}", ${h1s} h1)`);
    if (h1s !== 1) {
      console.error(`  ! expected exactly one <h1> on ${route}, found ${h1s}`);
      failed++;
    }
    await page.close();
  }
} finally {
  await browser.close();
  server.close();
}

if (failed) {
  console.error(`\n${failed} route(s) need attention.`);
  process.exit(1);
}
