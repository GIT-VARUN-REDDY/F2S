import { useCallback, useEffect, useRef, useState, type FormEvent, type KeyboardEvent as ReactKeyboardEvent, type PointerEvent as ReactPointerEvent } from 'react';
import { io, type Socket } from 'socket.io-client';
import { BROWSER_VIEWPORT, type BrowserClientToServer, type BrowserServerToClient, type BrowserState } from '@f2s/shared';
import { endpoints } from '../lib/api';
import { cx } from '../lib/format';
import { useAuth } from '../state/auth';
import { useLive } from '../state/live';
import { useToast } from '../state/toast';
import { Button, IconButton, Spinner } from '../ui/kit';
import { Icon } from '../ui/icons';

type BrowserSocket = Socket<BrowserServerToClient, BrowserClientToServer>;
type Phase = 'connecting' | 'live' | 'closed' | 'error';

const CLOSED_COPY: Record<string, string> = {
  idle: 'The browser was closed after a quiet spell.',
  capacity: 'All shared browsers are busy right now. Try again in a minute.',
  unavailable: 'The shared browser is unavailable right now.',
  'browser-restarted': 'The browser restarted. Start it again to continue.',
  'worker-shutdown': 'The browser service is restarting. Start it again in a moment.',
  'pair-ended': 'Your pair has ended, so the shared browser was closed.',
};

/** What people type in the address bar: a URL, a bare domain, or a search. */
function toAddress(raw: string): string {
  const v = raw.trim();
  if (!v) return '';
  if (/^[a-z][a-z\d+.-]*:\/\//i.test(v)) return v;
  if (!/\s/.test(v) && /^[^\s/]+\.[a-z]{2,}(?::\d+)?(?:[/?#].*)?$/i.test(v)) return `https://${v}`;
  return `https://www.google.com/search?q=${encodeURIComponent(v)}`;
}

const BUTTONS = ['left', 'middle', 'right'] as const;

export function SharedBrowser({ onOpenWatch }: { onOpenWatch: () => void }) {
  const { user } = useAuth();
  const { pair } = useLive();
  const toast = useToast();

  const [phase, setPhase] = useState<Phase>('connecting');
  const [message, setMessage] = useState('');
  const [state, setState] = useState<BrowserState | null>(null);
  const [address, setAddress] = useState('');
  const [editing, setEditing] = useState(false);
  const [request, setRequest] = useState<string | null>(null); // someone asked to drive
  const [asked, setAsked] = useState(false);
  const [fps, setFps] = useState(0);
  const [hasFrame, setHasFrame] = useState(false);
  const [attempt, setAttempt] = useState(0);
  const [full, setFull] = useState(false);

  const sock = useRef<BrowserSocket | null>(null);
  const token = useRef('');
  const stage = useRef<HTMLDivElement>(null);
  const screen = useRef<HTMLDivElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const cursorEl = useRef<HTMLDivElement>(null);
  const cursorTimer = useRef<number | undefined>(undefined);
  const softKeys = useRef<HTMLInputElement>(null);

  const meId = user!.id;
  const partner = pair!.partner;
  const driving = state?.controllerId === meId;
  const partnerHere = !!state?.viewers.includes(partner.id);

  /* refs so long-lived DOM handlers always see current values */
  const drivingRef = useRef(driving);
  drivingRef.current = driving;
  const sizeRef = useRef<{ w: number; h: number }>({ w: BROWSER_VIEWPORT.width, h: BROWSER_VIEWPORT.height });
  if (state) sizeRef.current = { w: state.width, h: state.height };

  /* ---------------- connection ---------------- */
  useEffect(() => {
    let disposed = false;
    let socket: BrowserSocket | null = null;
    let frames = 0;
    let pendingFrame: ArrayBuffer | null = null;
    let decoding = false;
    let fpsTimer = 0;

    const drawLatest = async () => {
      decoding = true;
      // "latest frame wins": if decoding falls behind we skip stale frames instead of queueing lag
      while (pendingFrame && !disposed) {
        const buf = pendingFrame;
        pendingFrame = null;
        try {
          const bitmap = await createImageBitmap(new Blob([buf], { type: 'image/jpeg' }));
          const c = canvas.current;
          if (c && !disposed) {
            if (c.width !== bitmap.width || c.height !== bitmap.height) {
              c.width = bitmap.width;
              c.height = bitmap.height;
            }
            c.getContext('2d')?.drawImage(bitmap, 0, 0);
            frames += 1;
            setHasFrame(true);
          }
          bitmap.close();
        } catch {
          /* a corrupt frame is simply skipped */
        }
      }
      decoding = false;
    };

    const open = async () => {
      setPhase('connecting');
      setHasFrame(false);
      setState(null);
      try {
        const session = await endpoints.browserSession();
        if (disposed) return;
        token.current = session.token;
        socket = io(session.url, {
          transports: ['websocket'],
          auth: (cb) => cb({ token: token.current }),
          reconnectionAttempts: 6,
          reconnectionDelayMax: 4000,
        });
        sock.current = socket;

        socket.on('state', (s) => {
          setState(s);
          setPhase('live');
          if (s.controllerId === meId) setAsked(false);
        });
        socket.on('frame', (buf) => {
          pendingFrame = buf;
          if (!decoding) void drawLatest();
        });
        socket.on('cursor', ({ x, y }) => {
          const el = cursorEl.current;
          if (!el) return;
          el.style.left = `${(x / sizeRef.current.w) * 100}%`;
          el.style.top = `${(y / sizeRef.current.h) * 100}%`;
          el.classList.add('is-on');
          window.clearTimeout(cursorTimer.current);
          cursorTimer.current = window.setTimeout(() => el.classList.remove('is-on'), 2500);
        });
        socket.on('control:requested', ({ by }) => {
          if (by !== meId) setRequest(by);
        });
        socket.on('control:declined', () => {
          setAsked((was) => {
            if (was) toast.show(`${partner.name.split(' ')[0]} kept control for now.`);
            return false;
          });
        });
        socket.on('notice', ({ message: m }) => toast.show(m));
        socket.on('closed', ({ reason }) => {
          setMessage(CLOSED_COPY[reason] ?? 'The shared browser was closed.');
          setPhase('closed');
        });
        // a short-lived token may have expired while we were reconnecting: fetch a fresh one for the next try
        socket.on('connect_error', () => {
          endpoints
            .browserSession()
            .then((r) => (token.current = r.token))
            .catch(() => undefined);
        });
        socket.io.on('reconnect_failed', () => {
          setMessage("We couldn't reach the shared browser.");
          setPhase('error');
        });
        fpsTimer = window.setInterval(() => {
          setFps(frames);
          frames = 0;
        }, 1000);
      } catch (err) {
        if (disposed) return;
        setMessage((err as Error).message || "We couldn't start the shared browser.");
        setPhase('error');
      }
    };
    void open();

    return () => {
      disposed = true;
      window.clearInterval(fpsTimer);
      window.clearTimeout(cursorTimer.current);
      socket?.removeAllListeners();
      socket?.disconnect();
      sock.current = null;
    };
    // `attempt` restarts the whole connection
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [attempt, meId]);

  useEffect(() => {
    if (state && !editing) setAddress(state.url);
  }, [state?.url, editing]); // eslint-disable-line react-hooks/exhaustive-deps

  const emit = useCallback(<E extends keyof BrowserClientToServer>(event: E, ...args: Parameters<BrowserClientToServer[E]>) => {
    (sock.current?.emit as (e: string, ...a: unknown[]) => void)?.(event, ...args);
  }, []);

  /* ---------------- pointer & keyboard ---------------- */
  const toViewport = (clientX: number, clientY: number) => {
    const r = canvas.current!.getBoundingClientRect();
    const { w, h } = sizeRef.current;
    return {
      x: Math.max(0, Math.min(w - 1, ((clientX - r.left) / r.width) * w)),
      y: Math.max(0, Math.min(h - 1, ((clientY - r.top) / r.height) * h)),
    };
  };

  const move = useRef<{ raf: number; x: number; y: number }>({ raf: 0, x: 0, y: 0 });
  const touch = useRef<{ id: number; x: number; y: number; scrolling: boolean } | null>(null);
  const lastCursorAt = useRef(0);

  const queueMove = (x: number, y: number) => {
    const m = move.current;
    m.x = x;
    m.y = y;
    if (m.raf) return;
    // at most one move event per animation frame: smooth, and never a backlog
    m.raf = requestAnimationFrame(() => {
      m.raf = 0;
      if (drivingRef.current) emit('input:mouse', { type: 'move', x: m.x, y: m.y });
    });
  };

  const onPointerDown = (e: ReactPointerEvent) => {
    screen.current?.focus({ preventScroll: true });
    if (!drivingRef.current) return;
    const p = toViewport(e.clientX, e.clientY);
    e.currentTarget.setPointerCapture(e.pointerId);
    if (e.pointerType === 'touch') {
      touch.current = { id: e.pointerId, x: e.clientX, y: e.clientY, scrolling: false };
      return;
    }
    emit('input:mouse', { type: 'down', ...p, button: BUTTONS[e.button] ?? 'left' });
  };

  const onPointerMove = (e: ReactPointerEvent) => {
    const p = toViewport(e.clientX, e.clientY);
    if (!drivingRef.current) {
      // the person who isn't driving can still point at things
      const now = performance.now();
      if (e.pointerType !== 'touch' && now - lastCursorAt.current > 33) {
        lastCursorAt.current = now;
        emit('cursor', p);
      }
      return;
    }
    const t = touch.current;
    if (t && t.id === e.pointerId) {
      const dx = e.clientX - t.x;
      const dy = e.clientY - t.y;
      if (!t.scrolling && Math.hypot(dx, dy) > 8) t.scrolling = true;
      if (t.scrolling) {
        const k = sizeRef.current.w / canvas.current!.getBoundingClientRect().width;
        emit('input:mouse', { type: 'wheel', ...p, dx: -dx * k, dy: -dy * k });
        t.x = e.clientX;
        t.y = e.clientY;
      }
      return;
    }
    queueMove(p.x, p.y);
  };

  const onPointerUp = (e: ReactPointerEvent) => {
    if (!drivingRef.current) return;
    const p = toViewport(e.clientX, e.clientY);
    const t = touch.current;
    if (t && t.id === e.pointerId) {
      touch.current = null;
      if (!t.scrolling) {
        // a tap is a click
        emit('input:mouse', { type: 'move', ...p });
        emit('input:mouse', { type: 'down', ...p, button: 'left' });
        emit('input:mouse', { type: 'up', ...p, button: 'left' });
      }
      return;
    }
    emit('input:mouse', { type: 'up', ...p, button: BUTTONS[e.button] ?? 'left' });
  };

  /* wheel must be a non-passive listener so we can stop the page from scrolling underneath */
  useEffect(() => {
    const el = screen.current;
    if (!el) return;
    const onWheel = (e: WheelEvent) => {
      if (!drivingRef.current) return;
      e.preventDefault();
      const unit = e.deltaMode === 1 ? 16 : e.deltaMode === 2 ? 400 : 1;
      emit('input:mouse', { type: 'wheel', ...toViewport(e.clientX, e.clientY), dx: e.deltaX * unit, dy: e.deltaY * unit });
    };
    el.addEventListener('wheel', onWheel, { passive: false });
    return () => el.removeEventListener('wheel', onWheel);
  }, [emit, phase]);

  const held = useRef(new Set<string>());
  const lastEsc = useRef(0);

  const onKeyDown = (e: ReactKeyboardEvent) => {
    if (e.key === 'Escape') {
      // pressing Escape twice hands the keyboard back to the page, so nobody gets stuck inside the browser
      const now = performance.now();
      if (now - lastEsc.current < 450) {
        screen.current?.blur();
        return;
      }
      lastEsc.current = now;
    }
    if (!drivingRef.current || e.metaKey || e.nativeEvent.isComposing) return;
    if ((e.ctrlKey && e.key.toLowerCase() === 'v') || e.key === 'Unidentified') return; // paste arrives as text
    e.preventDefault();
    held.current.add(e.key);
    emit('input:key', { type: 'down', key: e.key });
  };
  const onKeyUp = (e: ReactKeyboardEvent) => {
    if (!drivingRef.current || !held.current.delete(e.key)) return;
    e.preventDefault();
    emit('input:key', { type: 'up', key: e.key });
  };
  const onBlur = () => {
    for (const k of held.current) emit('input:key', { type: 'up', key: k });
    held.current.clear();
  };

  useEffect(() => {
    const onPaste = (e: ClipboardEvent) => {
      if (document.activeElement !== screen.current || !drivingRef.current) return;
      const text = e.clipboardData?.getData('text/plain');
      if (text) {
        e.preventDefault();
        emit('input:text', { text: text.slice(0, 2000) });
      }
    };
    document.addEventListener('paste', onPaste);
    return () => document.removeEventListener('paste', onPaste);
  }, [emit]);

  /* the soft keyboard on phones doesn't produce usable key events, so it types through a hidden input */
  useEffect(() => {
    const el = softKeys.current;
    if (!el) return;
    const onBefore = (e: InputEvent) => {
      if (!drivingRef.current) return;
      e.preventDefault();
      if (e.inputType === 'deleteContentBackward') {
        emit('input:key', { type: 'down', key: 'Backspace' });
        emit('input:key', { type: 'up', key: 'Backspace' });
      } else if (e.inputType === 'insertLineBreak' || e.inputType === 'insertParagraph') {
        emit('input:key', { type: 'down', key: 'Enter' });
        emit('input:key', { type: 'up', key: 'Enter' });
      } else {
        const text = e.data ?? e.dataTransfer?.getData('text/plain');
        if (text) emit('input:text', { text });
      }
    };
    el.addEventListener('beforeinput', onBefore);
    return () => el.removeEventListener('beforeinput', onBefore);
  }, [emit, phase]);

  /* ---------------- actions ---------------- */
  const go = (e: FormEvent) => {
    e.preventDefault();
    const url = toAddress(address);
    if (url) emit('nav:go', { url });
    setEditing(false);
    (document.activeElement as HTMLElement | null)?.blur();
  };

  const requestControl = () => {
    emit('control:request');
    setAsked(true);
  };
  const respond = (accept: boolean) => {
    emit('control:respond', { accept });
    setRequest(null);
  };

  const exitFullscreen = useCallback(() => {
    setFull(false);
    if (document.fullscreenElement) void document.exitFullscreen().catch(() => undefined);
  }, []);

  const fullscreen = () => {
    const el = stage.current;
    if (!el) return;
    if (full || document.fullscreenElement) {
      exitFullscreen();
    } else {
      setFull(true);
      void el.requestFullscreen?.().catch(() => undefined);
    }
  };

  useEffect(() => {
    const onFsChange = () => setFull(Boolean(document.fullscreenElement));
    document.addEventListener('fullscreenchange', onFsChange);
    return () => document.removeEventListener('fullscreenchange', onFsChange);
  }, []);

  useEffect(() => {
    if (!full) return;
    const onEsc = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        e.preventDefault();
        exitFullscreen();
      }
    };
    window.addEventListener('keydown', onEsc, true);
    return () => window.removeEventListener('keydown', onEsc, true);
  }, [full, exitFullscreen]);

  /* ---------------- render ---------------- */
  if (phase === 'error' || phase === 'closed') {
    return (
      <div className="vb vb--ended glass glass--xl">
        <span className="vb__ended-icon" aria-hidden="true">
          <Icon name="globe" size={30} />
        </span>
        <h2>{phase === 'closed' ? 'Shared browser closed' : 'Shared browser unavailable'}</h2>
        <p>{message}</p>
        <Button variant="primary" icon="refresh" onClick={() => setAttempt((n) => n + 1)}>
          Start again
        </Button>
      </div>
    );
  }

  const first = partner.name.split(' ')[0];

  return (
    <div className={cx('vb', full && 'is-full')} ref={stage}>
      <div className="vb__bar glass glass--md">
        <div className="row" role="group" aria-label="Page navigation">
          <IconButton icon="chevronLeft" label="Back" disabled={!driving || !state?.canGoBack} onClick={() => emit('nav:back')} />
          <IconButton icon="chevronRight" label="Forward" disabled={!driving || !state?.canGoForward} onClick={() => emit('nav:forward')} />
          <IconButton icon="refresh" label="Reload" disabled={!driving} onClick={() => emit('nav:reload')} />
        </div>
        <form className="vb__address" onSubmit={go}>
          <label className="sr-only" htmlFor="vb-address">
            Address or search
          </label>
          <Icon name={state?.url.startsWith('https:') ? 'lock' : 'globe'} />
          <input
            id="vb-address"
            className="vb__input"
            type="text"
            inputMode="url"
            autoCapitalize="off"
            autoCorrect="off"
            spellCheck={false}
            value={address}
            readOnly={!driving}
            placeholder={driving ? 'Search or enter a web address' : `${first} is driving`}
            onFocus={(e) => {
              setEditing(true);
              e.currentTarget.select();
            }}
            onBlur={() => setEditing(false)}
            onChange={(e) => setAddress(e.target.value)}
          />
        </form>
        <div className="row">
          <IconButton icon="keyboard" label="Show keyboard" className="vb__kbd" disabled={!driving} onClick={() => softKeys.current?.focus()} />
          <IconButton icon={full ? 'minimize' : 'expand'} label={full ? 'Exit full screen' : 'Full screen'} onClick={fullscreen} />
        </div>
      </div>

      <div className="vb__ctl" role="status" aria-live="polite">
        <span className={cx('vb__who', driving && 'is-me')}>
          <Icon name="cursor" />
          {driving ? "You're driving" : `${first} is driving`}
        </span>
        <span className={cx('vb__here', partnerHere && 'is-on')}>
          <i aria-hidden="true" />
          {partnerHere ? `${first} is watching` : `${first} hasn't opened the browser yet`}
        </span>
        <span className="grow" />
        {driving ? (
          <Button size="sm" icon="swap" disabled={!partnerHere} onClick={() => emit('control:pass')}>
            Pass control
          </Button>
        ) : (
          <Button size="sm" icon="cursor" loading={asked} onClick={requestControl}>
            {asked ? `Asked ${first}…` : 'Request control'}
          </Button>
        )}
      </div>

      {request ? (
        <div className="notice glass glass--md" role="alert">
          <Icon name="cursor" />
          <p className="grow">
            <b>{partner.name}</b> would like to drive the browser.
          </p>
          <Button size="sm" variant="primary" onClick={() => respond(true)}>
            Hand over
          </Button>
          <Button size="sm" variant="ghost" onClick={() => respond(false)}>
            Not yet
          </Button>
        </div>
      ) : null}

      <div
        ref={screen}
        className={cx('vb__screen glass glass--md', driving && 'is-driving')}
        tabIndex={0}
        role="application"
        aria-label={driving ? 'Shared browser. You are driving: click, scroll and type. Press Escape twice to leave.' : `Shared browser, driven by ${partner.name}. You are watching.`}
        onPointerDown={onPointerDown}
        onPointerMove={onPointerMove}
        onPointerUp={onPointerUp}
        onContextMenu={(e) => driving && e.preventDefault()}
        onKeyDown={onKeyDown}
        onKeyUp={onKeyUp}
        onBlur={onBlur}
      >
        <canvas ref={canvas} className="vb__canvas" width={BROWSER_VIEWPORT.width} height={BROWSER_VIEWPORT.height} />
        <div ref={cursorEl} className="vb__cursor" aria-hidden="true">
          <Icon name="cursor" />
          <span>{first}</span>
        </div>
        {state?.loading ? <span className="vb__loading" aria-hidden="true" /> : null}
        {!hasFrame ? (
          <div className="vb__wait">
            <Spinner label="Starting the shared browser" />
            <p>Starting a private browser for the two of you…</p>
          </div>
        ) : null}
      </div>

      {/* hidden input: summons the on-screen keyboard on phones */}
      <input ref={softKeys} className="vb__soft" aria-label="Type into the shared browser" autoCapitalize="off" autoCorrect="off" spellCheck={false} />

      <p className="vb__foot">
        <span>
          {state?.title ? <b className="truncate">{state.title}</b> : 'Both of you see the same page.'}
          {phase === 'live' && fps > 0 ? <em> · {fps} fps</em> : null}
        </span>
        <span>
          Sound from websites isn't shared here.{' '}
          <button type="button" className="linklike" onClick={onOpenWatch}>
            Use Watch Together for videos and music.
          </button>
        </span>
      </p>
    </div>
  );
}
