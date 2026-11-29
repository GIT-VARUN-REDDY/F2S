import { chromium, type Browser, type BrowserContext, type CDPSession, type Page } from 'playwright-core';
import { BROWSER_VIEWPORT, clamp, type MouseInput } from '@f2s/shared';
import { checkUrl, toUrl } from './guard';
import { normalizeKey } from './keys';
import { startPageHtml } from './startPage';

export interface NavState {
  url: string;
  title: string;
  loading: boolean;
  canGoBack: boolean;
  canGoForward: boolean;
}

export interface SessionOptions {
  allowPrivate?: boolean;
  jpegQuality?: number;
  onFrame: (jpeg: Buffer) => void;
  onNav: (nav: NavState) => void;
  onNotice: (message: string) => void;
  onClosed: (reason: string) => void;
}

export async function launchBrowser(opts: { noSandbox?: boolean } = {}): Promise<Browser> {
  return chromium.launch({
    headless: true,
    args: [
      ...(opts.noSandbox ? ['--no-sandbox'] : []),
      '--disable-dev-shm-usage',
      '--disable-features=Translate,MediaRouter,OptimizationHints',
      '--autoplay-policy=no-user-gesture-required',
      '--mute-audio',
      '--force-device-scale-factor=1',
    ],
  });
}

const BUTTON_MASK = { left: 1, right: 2, middle: 4 } as const;
const DOUBLE_CLICK_MS = 450;
const DOUBLE_CLICK_PX = 6;

/**
 * One isolated Chromium context streamed as JPEG frames (CDP screencast). Isolation matters: nothing —
 * cookies, history, logins — survives `close()`, so a pair's browsing never leaks into the next session.
 */
export class BrowserSession {
  readonly width = BROWSER_VIEWPORT.width;
  readonly height = BROWSER_VIEWPORT.height;
  lastFrame: Buffer | null = null;
  lastInputAt = Date.now();
  nav: NavState = { url: 'about:blank', title: '', loading: false, canGoBack: false, canGoForward: false };

  page!: Page;
  private context!: BrowserContext;
  private cdp!: CDPSession;
  private streaming = false;
  private closed = false;
  private stateTimer: NodeJS.Timeout | null = null;
  private pressed: keyof typeof BUTTON_MASK | null = null;
  private click = { at: 0, x: 0, y: 0, count: 0 };
  private hostCache = new Map<string, { ok: boolean; at: number }>();

  constructor(
    private readonly browser: Browser,
    private readonly opts: SessionOptions,
  ) {}

  async start() {
    const version = this.browser.version();
    this.context = await this.browser.newContext({
      viewport: { width: this.width, height: this.height },
      deviceScaleFactor: 1,
      acceptDownloads: false,
      serviceWorkers: 'block',
      locale: 'en-US',
      // Headless Chromium advertises itself; plenty of sites refuse it, so present as stock Chrome.
      userAgent: `Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/${version} Safari/537.36`,
    });

    // Every request — not just top-level navigations — is vetted against the SSRF guard (cached per host for 60s).
    await this.context.route('**/*', async (route) => {
      const url = route.request().url();
      if (/^(data|blob|about):/i.test(url)) return route.continue().catch(() => undefined);
      let host = '';
      try {
        host = new URL(url).host;
      } catch {
        return route.abort('blockedbyclient').catch(() => undefined);
      }
      const cached = this.hostCache.get(host);
      if (cached && Date.now() - cached.at < 60_000) {
        return (cached.ok ? route.continue() : route.abort('blockedbyclient')).catch(() => undefined);
      }
      const verdict = await checkUrl(url, { allowPrivate: this.opts.allowPrivate });
      if (this.closed) return;
      this.hostCache.set(host, { ok: verdict.ok, at: Date.now() });
      return (verdict.ok ? route.continue() : route.abort('blockedbyclient')).catch(() => undefined);
    });

    this.page = await this.context.newPage();

    // One tab only: popups are folded back into the main page. Registered *after* the main page exists,
    // otherwise the main page itself would be mistaken for a popup and closed.
    this.context.on('page', (popup) => {
      if (popup === this.page) return;
      void (async () => {
        await popup.waitForLoadState('domcontentloaded', { timeout: 5000 }).catch(() => undefined);
        const target = popup.url();
        await popup.close().catch(() => undefined);
        if (/^https?:/i.test(target)) void this.go(target);
      })();
    });
    this.page.on('dialog', (d) => void d.dismiss().catch(() => undefined));
    this.page.on('framenavigated', (f) => {
      if (f !== this.page.mainFrame()) return;
      this.nav.loading = true;
      this.queueNav();
    });
    this.page.on('load', () => {
      this.nav.loading = false;
      this.queueNav();
    });
    this.page.on('close', () => void this.close('page-closed'));
    this.page.on('crash', () => void this.close('crashed'));

    this.cdp = await this.context.newCDPSession(this.page);
    this.cdp.on('Page.screencastFrame', (frame: { data: string; sessionId: number }) => {
      const jpeg = Buffer.from(frame.data, 'base64');
      this.lastFrame = jpeg;
      this.opts.onFrame(jpeg);
      // Ack straight away so Chromium keeps producing frames; slow viewers simply miss some.
      void this.cdp.send('Page.screencastFrameAck', { sessionId: frame.sessionId }).catch(() => undefined);
    });

    await this.page.setContent(startPageHtml(), { waitUntil: 'domcontentloaded' });
    await this.setStreaming(true);
    this.queueNav();
  }

  /** Screencasting costs CPU, so it only runs while someone is watching. */
  async setStreaming(on: boolean) {
    if (this.closed || on === this.streaming) return;
    this.streaming = on;
    try {
      if (on) {
        await this.cdp.send('Page.startScreencast', {
          format: 'jpeg',
          quality: Math.min(this.opts.jpegQuality ?? 52, 52),
          maxWidth: 960,
          maxHeight: 540,
          everyNthFrame: 1,
        });
      } else {
        await this.cdp.send('Page.stopScreencast');
      }
    } catch {
      /* page is going away */
    }
  }

  /* ---------------- navigation ---------------- */

  async go(input: string) {
    this.touch();
    const target = toUrl(input);
    if (!target) return;
    const verdict = await checkUrl(target, { allowPrivate: this.opts.allowPrivate });
    if (!verdict.ok) return this.opts.onNotice(verdict.reason);
    try {
      await this.page.goto(target, { waitUntil: 'commit', timeout: 20_000 });
    } catch {
      this.opts.onNotice("That page didn't load. Check the address and try again.");
    }
  }

  async back() {
    this.touch();
    await this.page.goBack({ waitUntil: 'commit', timeout: 15_000 }).catch(() => undefined);
  }
  async forward() {
    this.touch();
    await this.page.goForward({ waitUntil: 'commit', timeout: 15_000 }).catch(() => undefined);
  }
  async reload() {
    this.touch();
    await this.page.reload({ waitUntil: 'commit', timeout: 15_000 }).catch(() => undefined);
  }

  /* ---------------- input (callers must have checked the controller) ---------------- */

  async mouse(m: MouseInput) {
    this.touch();
    if (![m.x, m.y].every(Number.isFinite)) return;
    const x = clamp(Math.round(m.x), 0, this.width - 1);
    const y = clamp(Math.round(m.y), 0, this.height - 1);
    const send = (params: Record<string, unknown>) =>
      this.cdp.send('Input.dispatchMouseEvent', params as never).catch(() => undefined);

    switch (m.type) {
      case 'move':
        await send({
          type: 'mouseMoved',
          x,
          y,
          button: this.pressed ?? 'none',
          buttons: this.pressed ? BUTTON_MASK[this.pressed] : 0,
        });
        break;
      case 'down': {
        const button = m.button ?? 'left';
        const now = Date.now();
        const near = Math.hypot(x - this.click.x, y - this.click.y) <= DOUBLE_CLICK_PX;
        this.click.count = now - this.click.at <= DOUBLE_CLICK_MS && near ? Math.min(3, this.click.count + 1) : 1;
        this.click.at = now;
        this.click.x = x;
        this.click.y = y;
        this.pressed = button;
        await send({ type: 'mousePressed', x, y, button, buttons: BUTTON_MASK[button], clickCount: this.click.count });
        break;
      }
      case 'up': {
        const button = m.button ?? this.pressed ?? 'left';
        this.pressed = null;
        await send({ type: 'mouseReleased', x, y, button, buttons: 0, clickCount: this.click.count || 1 });
        break;
      }
      case 'wheel':
        await send({
          type: 'mouseWheel',
          x,
          y,
          deltaX: clamp(Number(m.dx) || 0, -2000, 2000),
          deltaY: clamp(Number(m.dy) || 0, -2000, 2000),
        });
        break;
    }
  }

  async key(type: 'down' | 'up', rawKey: string) {
    this.touch();
    const key = normalizeKey(rawKey);
    if (!key) return;
    try {
      if (type === 'down') await this.page.keyboard.down(key);
      else await this.page.keyboard.up(key);
    } catch {
      /* key unsupported by the automation layer: ignore */
    }
  }

  async text(text: string) {
    this.touch();
    const t = String(text).slice(0, 500);
    if (t) await this.page.keyboard.insertText(t).catch(() => undefined);
  }

  /* ---------------- state ---------------- */

  private touch() {
    this.lastInputAt = Date.now();
  }

  private queueNav() {
    if (this.stateTimer || this.closed) return;
    this.stateTimer = setTimeout(() => {
      this.stateTimer = null;
      void this.refreshNav();
    }, 120);
  }

  private async refreshNav() {
    if (this.closed) return;
    try {
      const history = (await this.cdp.send('Page.getNavigationHistory')) as { currentIndex: number; entries: unknown[] };
      this.nav = {
        url: this.page.url(),
        title: await this.page.title().catch(() => ''),
        loading: this.nav.loading,
        canGoBack: history.currentIndex > 0,
        canGoForward: history.currentIndex < history.entries.length - 1,
      };
      this.opts.onNav(this.nav);
    } catch {
      /* closing */
    }
  }

  async close(reason = 'closed') {
    if (this.closed) return;
    this.closed = true;
    if (this.stateTimer) clearTimeout(this.stateTimer);
    await this.cdp?.send('Page.stopScreencast').catch(() => undefined);
    await this.context?.close().catch(() => undefined);
    this.opts.onClosed(reason);
  }
}
