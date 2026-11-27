import { useCallback, useEffect, useRef, type PointerEvent as ReactPointerEvent } from 'react';
import { PONG, type PlayerIdx, type PongState } from '@twyne/shared';

interface Props {
  state: PongState;
  me: PlayerIdx;
  names: [string, string];
  /** -1 up, 0 idle, 1 down. Only called when the direction actually changes. */
  onInput: (dir: -1 | 0 | 1) => void;
}

const css = (name: string, fallback: string) => getComputedStyle(document.documentElement).getPropertyValue(name).trim() || fallback;

/**
 * The server runs the simulation at 30 Hz; we render at the display's refresh rate by extrapolating
 * from the latest snapshot. Your own paddle uses your live input, so it responds the instant you press.
 */
export function PongBoard({ state, me, names, onInput }: Props) {
  const canvas = useRef<HTMLCanvasElement>(null);
  const latest = useRef({ state, at: performance.now() });
  const dir = useRef<-1 | 0 | 1>(0);
  const pointer = useRef<{ active: boolean; y: number }>({ active: false, y: 0 });
  const keys = useRef({ up: false, down: false });
  const mine = useRef(state.p[me]);

  latest.current = { state, at: latest.current.state === state ? latest.current.at : performance.now() };

  const setDir = useCallback(
    (next: -1 | 0 | 1) => {
      if (dir.current === next) return;
      dir.current = next;
      onInput(next);
    },
    [onInput],
  );

  const resolveDir = useCallback(() => {
    if (pointer.current.active) {
      const delta = pointer.current.y - mine.current;
      setDir(Math.abs(delta) < 10 ? 0 : delta < 0 ? -1 : 1);
    } else {
      setDir(keys.current.up === keys.current.down ? 0 : keys.current.up ? -1 : 1);
    }
  }, [setDir]);

  /* keyboard + safety nets */
  useEffect(() => {
    const typing = (t: EventTarget | null) => t instanceof HTMLElement && (t.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName));
    const map = (k: string) => (k === 'ArrowUp' || k === 'w' || k === 'W' ? 'up' : k === 'ArrowDown' || k === 's' || k === 'S' ? 'down' : null);
    const down = (e: KeyboardEvent) => {
      const m = map(e.key);
      if (!m || typing(e.target)) return;
      e.preventDefault();
      keys.current[m] = true;
      resolveDir();
    };
    const up = (e: KeyboardEvent) => {
      const m = map(e.key);
      if (!m) return;
      keys.current[m] = false;
      resolveDir();
    };
    const release = () => {
      keys.current = { up: false, down: false };
      pointer.current.active = false;
      setDir(0);
    };
    window.addEventListener('keydown', down);
    window.addEventListener('keyup', up);
    window.addEventListener('blur', release);
    document.addEventListener('visibilitychange', release);
    return () => {
      window.removeEventListener('keydown', down);
      window.removeEventListener('keyup', up);
      window.removeEventListener('blur', release);
      document.removeEventListener('visibilitychange', release);
      onInput(0);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [resolveDir, setDir]);

  /* render loop */
  useEffect(() => {
    const el = canvas.current;
    if (!el) return;
    const ctx = el.getContext('2d');
    if (!ctx) return;
    let raf = 0;
    let last = performance.now();
    let w = 0;
    let h = 0;

    const fit = () => {
      const dpr = Math.min(2, window.devicePixelRatio || 1);
      const r = el.getBoundingClientRect();
      w = Math.max(1, Math.round(r.width * dpr));
      h = Math.max(1, Math.round(r.height * dpr));
      if (el.width !== w || el.height !== h) {
        el.width = w;
        el.height = h;
      }
    };
    fit();
    const ro = new ResizeObserver(fit);
    ro.observe(el);

    const frame = (now: number) => {
      raf = requestAnimationFrame(frame);
      const dt = Math.min(0.08, (now - last) / 1000);
      last = now;
      const { state: s, at } = latest.current;
      const age = Math.min(0.12, (now - at) / 1000); // never extrapolate further than a few ticks
      const playing = s.phase === 'playing';
      const half = PONG.PADDLE_H / 2;
      const clampY = (y: number) => Math.max(half, Math.min(PONG.H - half, y));

      // other paddle: extrapolate from the snapshot; mine: integrate my live input from where it is now
      const p: [number, number] = [clampY(s.p[0] + s.dir[0] * PONG.PADDLE_SPEED * age), clampY(s.p[1] + s.dir[1] * PONG.PADDLE_SPEED * age)];
      mine.current = clampY(mine.current + dir.current * PONG.PADDLE_SPEED * dt);
      // gently reconcile with the server so prediction can never drift
      mine.current += (p[me] - mine.current) * Math.min(1, dt * 8);
      p[me] = mine.current;

      const bx = s.ball.x + (playing ? s.ball.vx * age : 0);
      const by = s.ball.y + (playing ? s.ball.vy * age : 0);

      const k = w / PONG.W;
      ctx.setTransform(k, 0, 0, k, 0, 0);
      ctx.clearRect(0, 0, PONG.W, PONG.H);

      const tide = css('--tide', '#46e3d2');
      const ember = css('--ember', '#ff7e95');
      const ink = css('--ink', '#f6f5ff');

      ctx.fillStyle = 'rgba(8,6,24,0.38)';
      ctx.fillRect(0, 0, PONG.W, PONG.H);

      ctx.setLineDash([10, 14]);
      ctx.strokeStyle = 'rgba(255,255,255,0.18)';
      ctx.lineWidth = 3;
      ctx.beginPath();
      ctx.moveTo(PONG.W / 2, 8);
      ctx.lineTo(PONG.W / 2, PONG.H - 8);
      ctx.stroke();
      ctx.setLineDash([]);

      ctx.font = '700 96px "Bricolage Grotesque", system-ui, sans-serif';
      ctx.textAlign = 'center';
      ctx.fillStyle = 'rgba(255,255,255,0.12)';
      ctx.fillText(String(s.score[0]), PONG.W / 2 - 110, 112);
      ctx.fillText(String(s.score[1]), PONG.W / 2 + 110, 112);

      const paddle = (x: number, y: number, color: string, you: boolean) => {
        ctx.fillStyle = color;
        ctx.shadowColor = color;
        ctx.shadowBlur = you ? 22 : 10;
        ctx.beginPath();
        if (ctx.roundRect) ctx.roundRect(x, y - half, PONG.PADDLE_W, PONG.PADDLE_H, 6);
        else ctx.rect(x, y - half, PONG.PADDLE_W, PONG.PADDLE_H);
        ctx.fill();
        ctx.shadowBlur = 0;
      };
      paddle(PONG.PADDLE_X, p[0], tide, me === 0);
      paddle(PONG.W - PONG.PADDLE_X - PONG.PADDLE_W, p[1], ember, me === 1);

      if (s.phase !== 'over' && (s.phase === 'playing' || s.countdown < PONG.COUNTDOWN_MS)) {
        ctx.fillStyle = ink;
        ctx.shadowColor = 'rgba(255,255,255,0.9)';
        ctx.shadowBlur = 16;
        ctx.beginPath();
        ctx.arc(bx, by, PONG.BALL_R, 0, Math.PI * 2);
        ctx.fill();
        ctx.shadowBlur = 0;
      }

      if (s.phase === 'countdown') {
        ctx.fillStyle = 'rgba(255,255,255,0.92)';
        ctx.font = '700 64px "Bricolage Grotesque", system-ui, sans-serif';
        ctx.fillText(String(Math.max(1, Math.ceil(s.countdown / 500))), PONG.W / 2, PONG.H / 2 + 22);
      }

      ctx.fillStyle = 'rgba(255,255,255,0.7)';
      ctx.font = '600 15px Figtree, system-ui, sans-serif';
      ctx.textAlign = me === 0 ? 'left' : 'right';
      ctx.fillText('You', me === 0 ? PONG.PADDLE_X + 24 : PONG.W - PONG.PADDLE_X - 24, PONG.H - 16);
    };
    raf = requestAnimationFrame(frame);
    return () => {
      cancelAnimationFrame(raf);
      ro.disconnect();
    };
  }, [me]);

  const toLogicalY = (e: ReactPointerEvent<HTMLCanvasElement>) => {
    const r = e.currentTarget.getBoundingClientRect();
    return ((e.clientY - r.top) / r.height) * PONG.H;
  };

  const hold = (d: -1 | 1) => ({
    onPointerDown: (e: ReactPointerEvent) => {
      e.preventDefault();
      keys.current[d < 0 ? 'up' : 'down'] = true;
      resolveDir();
    },
    onPointerUp: () => {
      keys.current[d < 0 ? 'up' : 'down'] = false;
      resolveDir();
    },
    onPointerLeave: () => {
      keys.current[d < 0 ? 'up' : 'down'] = false;
      resolveDir();
    },
    onPointerCancel: () => {
      keys.current[d < 0 ? 'up' : 'down'] = false;
      resolveDir();
    },
  });

  return (
    <div className="pong">
      <p className="pong__legend">
        <span className="pong__dot pong__dot--p0" /> {me === 0 ? 'You' : names[0]}
        <span className="pong__vs">vs</span>
        <span className="pong__dot pong__dot--p1" /> {me === 1 ? 'You' : names[1]}
      </p>
      <canvas
        ref={canvas}
        className="pong__canvas"
        role="img"
        aria-label={`Pong. Score ${state.score[0]} to ${state.score[1]}. You control the ${me === 0 ? 'left' : 'right'} paddle with the arrow keys or W and S, or by dragging.`}
        onPointerDown={(e) => {
          e.currentTarget.setPointerCapture(e.pointerId);
          pointer.current = { active: true, y: toLogicalY(e) };
          resolveDir();
        }}
        onPointerMove={(e) => {
          if (!pointer.current.active) return;
          pointer.current.y = toLogicalY(e);
          resolveDir();
        }}
        onPointerUp={() => {
          pointer.current.active = false;
          resolveDir();
        }}
        onPointerCancel={() => {
          pointer.current.active = false;
          resolveDir();
        }}
      />
      <div className="pong__pad" aria-hidden="true">
        <button type="button" tabIndex={-1} {...hold(-1)}>
          Up
        </button>
        <button type="button" tabIndex={-1} {...hold(1)}>
          Down
        </button>
      </div>
      <p className="pong__hint">Arrow keys or W / S, drag on the court, or hold the buttons. First to {PONG.WIN_SCORE} wins.</p>
    </div>
  );
}
