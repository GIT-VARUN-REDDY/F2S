/**
 * Generates the raster brand assets that can't live as SVG:
 *   apps/web/public/og.png              1200×630  social share card
 *   apps/web/public/icon-192.png        192×192   PWA icon
 *   apps/web/public/icon-512.png        512×512   PWA icon (also used as maskable)
 *   apps/web/public/apple-touch-icon.png 180×180  iOS home-screen icon
 *
 * Run once (and again after a brand change):  node scripts/make-assets.mjs
 * Uses the Chromium that Playwright already provides; no other dependency.
 * Install "Bricolage Grotesque" locally if you want the exact brand display face; otherwise Inter Display is used.
 */
import { chromium } from 'playwright';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const out = (f) => resolve(root, 'apps/web/public', f);

const FONT = `'Bricolage Grotesque','Inter Display','Inter',system-ui,sans-serif`;
const TIDE = '#46e3d2';
const EMBER = '#ff7e95';
const VIOLET = '#9a86ff';
const INK = '#090818';

/** The two-thread mark, drawn on a 64-unit grid. `pad` leaves room for maskable safe zones. */
const mark = (size, { rounded = true, bg = '#0b0a1e', scale = 1 } = {}) => `
<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 64 64">
  <defs>
    <linearGradient id="a" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${TIDE}"/><stop offset="1" stop-color="${VIOLET}"/></linearGradient>
    <linearGradient id="b" x1="1" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${EMBER}"/><stop offset="1" stop-color="${VIOLET}"/></linearGradient>
  </defs>
  <rect width="64" height="64" rx="${rounded ? 18 : 0}" fill="${bg}"/>
  <g transform="translate(32 32) scale(${scale}) translate(-32 -32)">
    <path d="M10 44c12 0 10-24 22-24s10 24 22 24" fill="none" stroke="url(#a)" stroke-width="7" stroke-linecap="round"/>
    <path d="M10 20c12 0 10 24 22 24s10-24 22-24" fill="none" stroke="url(#b)" stroke-width="7" stroke-linecap="round" opacity=".92"/>
  </g>
</svg>`;

const iconPage = (size, opts) => `<!doctype html><meta charset="utf-8"><style>html,body{margin:0;background:transparent}svg{display:block}</style>${mark(size, opts)}`;

const ogPage = `<!doctype html><meta charset="utf-8">
<style>
  *{box-sizing:border-box}
  html,body{margin:0}
  body{width:1200px;height:630px;position:relative;overflow:hidden;background:${INK};font-family:${FONT};color:#f6f4ff}
  .glow{position:absolute;border-radius:50%;filter:blur(90px);opacity:.55}
  .g1{width:640px;height:640px;left:-160px;top:-220px;background:${TIDE};opacity:.32}
  .g2{width:700px;height:700px;right:-220px;bottom:-300px;background:${EMBER};opacity:.34}
  .g3{width:560px;height:560px;left:420px;top:120px;background:${VIOLET};opacity:.28}
  .threads{position:absolute;right:-30px;top:60px;width:640px;height:510px;-webkit-mask-image:linear-gradient(90deg,transparent 0,#000 26%);mask-image:linear-gradient(90deg,transparent 0,#000 26%)}
  .card{position:absolute;left:72px;top:72px;right:72px;bottom:72px;border-radius:44px;border:1.5px solid rgba(255,255,255,.16);background:linear-gradient(135deg,rgba(255,255,255,.1),rgba(255,255,255,.03));box-shadow:inset 0 1px 0 rgba(255,255,255,.18)}
  .brand{position:absolute;left:120px;top:112px;display:flex;align-items:center;gap:18px;font-weight:700;font-size:38px;letter-spacing:-.01em}
  .brand svg{width:60px;height:60px}
  h1{position:absolute;left:120px;top:222px;margin:0;width:560px;font-size:92px;line-height:1;letter-spacing:-.035em;font-weight:800}
  p{position:absolute;left:120px;bottom:104px;margin:0;width:520px;font-size:30px;line-height:1.35;color:rgba(246,244,255,.78);font-weight:500}
</style>
<div class="glow g1"></div><div class="glow g2"></div><div class="glow g3"></div>
<svg class="threads" viewBox="0 0 640 510" fill="none" stroke-linecap="round">
  <defs>
    <linearGradient id="ta" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="${TIDE}"/><stop offset="1" stop-color="${VIOLET}"/></linearGradient>
    <linearGradient id="tb" x1="1" y1="0" x2="0" y2="0"><stop offset="0" stop-color="${EMBER}"/><stop offset="1" stop-color="${VIOLET}"/></linearGradient>
  </defs>
  <path d="M20 330C150 330 170 110 320 110S490 330 620 330" stroke="url(#ta)" stroke-width="46"/>
  <path d="M20 110C150 110 170 330 320 330S490 110 620 110" stroke="url(#tb)" stroke-width="46" opacity=".94"/>
</svg>
<div class="card"></div>
<div class="brand">${mark(60).replace('<svg ', '<svg ')}<span>F2S · Find2Some</span></div>
<h1>Meet your pair.</h1>
<p>Play, browse, chat and call together in a private space for two.</p>`;

const browser = await chromium.launch();
async function snap(html, { w, h, file, transparent = false }) {
  const page = await browser.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: 1 });
  await page.setContent(html, { waitUntil: 'load' });
  await page.evaluate(() => document.fonts.ready);
  await page.screenshot({ path: out(file), omitBackground: transparent, clip: { x: 0, y: 0, width: w, height: h } });
  await page.close();
  console.log('wrote', file);
}

await snap(ogPage, { w: 1200, h: 630, file: 'og.png' });
await snap(iconPage(192, { rounded: true }), { w: 192, h: 192, file: 'icon-192.png', transparent: true });
// 512 doubles as the maskable icon, so keep the mark inside the 80% safe zone and fill edge to edge.
await snap(iconPage(512, { rounded: false, scale: 0.78 }), { w: 512, h: 512, file: 'icon-512.png' });
// iOS applies its own rounded mask, so ship a full-bleed square.
await snap(iconPage(180, { rounded: false, scale: 0.86 }), { w: 180, h: 180, file: 'apple-touch-icon.png' });

await browser.close();
