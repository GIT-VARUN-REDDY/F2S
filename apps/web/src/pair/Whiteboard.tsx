import { useCallback, useEffect, useRef, useState, type PointerEvent as ReactPointerEvent } from 'react';
import type { StrokeChunk } from '@twyne/shared';
import { cx, uid } from '../lib/format';
import { ask } from '../lib/socket';
import { useAuth } from '../state/auth';
import { useLive } from '../state/live';
import { Button, IconButton, Modal } from '../ui/kit';

interface Stroke {
  id: string;
  color: string;
  size: number;
  points: Array<[number, number]>;
  by?: string;
}

const COLORS = [
  { hex: '#f6f5ff', name: 'White' },
  { hex: '#46e3d2', name: 'Tide' },
  { hex: '#ff7e95', name: 'Ember' },
  { hex: '#9a86ff', name: 'Violet' },
  { hex: '#ffc866', name: 'Amber' },
  { hex: '#5fe3a1', name: 'Mint' },
] as const;
const SIZES = [
  { px: 3, name: 'Fine' },
  { px: 7, name: 'Medium' },
  { px: 14, name: 'Bold' },
] as const;

const BG = '#0d0b24';
const REF_WIDTH = 1000; // strokes are authored against a 1000px-wide board and scale from there
const CHUNK = 160; // server accepts at most 200 points per message

/** Draws a stroke (or just its new tail) with midpoint-smoothed curves. */
function paint(ctx: CanvasRenderingContext2D, s: Stroke, w: number, h: number, from = 0) {
  const pts = s.points;
  if (!pts.length) return;
  ctx.strokeStyle = s.color;
  ctx.fillStyle = s.color;
  ctx.lineCap = 'round';
  ctx.lineJoin = 'round';
  ctx.lineWidth = s.size * (w / REF_WIDTH);
  const X = (p: [number, number]) => p[0] * w;
  const Y = (p: [number, number]) => p[1] * h;

  if (pts.length === 1) {
    ctx.beginPath();
    ctx.arc(X(pts[0]!), Y(pts[0]!), ctx.lineWidth / 2, 0, Math.PI * 2);
    ctx.fill();
    return;
  }
  const start = Math.max(0, from - 1);
  ctx.beginPath();
  ctx.moveTo(X(pts[start]!), Y(pts[start]!));
  for (let i = start + 1; i < pts.length; i++) {
    const a = pts[i - 1]!;
    const b = pts[i]!;
    ctx.quadraticCurveTo(X(a), Y(a), (X(a) + X(b)) / 2, (Y(a) + Y(b)) / 2);
  }
  ctx.lineTo(X(pts[pts.length - 1]!), Y(pts[pts.length - 1]!));
  ctx.stroke();
}

export function Whiteboard() {
  const { socket } = useLive();
  const { user } = useAuth();
  const [color, setColor] = useState<string>(COLORS[1].hex);
  const [size, setSize] = useState<number>(SIZES[1].px);
  const [confirmClear, setConfirmClear] = useState(false);
  const [empty, setEmpty] = useState(true);

  const canvas = useRef<HTMLCanvasElement>(null);
  const strokes = useRef<Stroke[]>([]);
  const current = useRef<{ stroke: Stroke; sent: number; timer: number } | null>(null);
  const meId = user!.id;

  const redraw = useCallback(() => {
    const c = canvas.current;
    const ctx = c?.getContext('2d');
    if (!c || !ctx) return;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.fillStyle = BG;
    ctx.fillRect(0, 0, c.width, c.height);
    for (const s of strokes.current) paint(ctx, s, c.width, c.height);
    setEmpty(strokes.current.length === 0);
  }, []);

  /* keep the bitmap sharp at any size */
  useEffect(() => {
    const c = canvas.current;
    if (!c) return;
    const fit = () => {
      const dpr = Math.min(2, window.devicePixelRatio || 1);
      const r = c.getBoundingClientRect();
      c.width = Math.max(1, Math.round(r.width * dpr));
      c.height = Math.max(1, Math.round(r.height * dpr));
      redraw();
    };
    fit();
    const ro = new ResizeObserver(fit);
    ro.observe(c);
    return () => ro.disconnect();
  }, [redraw]);

  /* initial board + everything the other person draws */
  useEffect(() => {
    if (!socket) return;
    const sync = () =>
      ask<StrokeChunk[]>(socket, 'board:sync')
        .then((list) => {
          strokes.current = list.map((s) => ({ id: s.id, color: s.color, size: s.size, points: s.points, by: s.by }));
          redraw();
        })
        .catch(() => undefined);
    void sync();

    const onStroke = (chunk: StrokeChunk) => {
      let s = strokes.current.find((x) => x.id === chunk.id);
      const c = canvas.current;
      const ctx = c?.getContext('2d');
      if (!s) {
        s = { id: chunk.id, color: chunk.color, size: chunk.size, points: [], by: chunk.by };
        strokes.current.push(s);
      }
      const from = s.points.length;
      s.points.push(...chunk.points);
      if (c && ctx) paint(ctx, s, c.width, c.height, from);
      setEmpty(false);
    };
    const onUndo = ({ id }: { id: string }) => {
      strokes.current = strokes.current.filter((s) => s.id !== id);
      redraw();
    };
    const onClear = () => {
      strokes.current = [];
      redraw();
    };
    socket.on('connect', sync);
    socket.on('board:stroke', onStroke);
    socket.on('board:undo', onUndo);
    socket.on('board:clear', onClear);
    return () => {
      socket.off('connect', sync);
      socket.off('board:stroke', onStroke);
      socket.off('board:undo', onUndo);
      socket.off('board:clear', onClear);
    };
  }, [socket, redraw]);

  /* ---- drawing ---- */
  const norm = (e: { clientX: number; clientY: number }): [number, number] => {
    const r = canvas.current!.getBoundingClientRect();
    const clamp = (v: number) => Math.max(0, Math.min(1, v));
    return [Number(clamp((e.clientX - r.left) / r.width).toFixed(4)), Number(clamp((e.clientY - r.top) / r.height).toFixed(4))];
  };

  const flush = (done: boolean) => {
    const cur = current.current;
    if (!cur || !socket) return;
    const { stroke } = cur;
    let pending = stroke.points.slice(cur.sent);
    if (!pending.length && done) pending = [stroke.points[stroke.points.length - 1]!];
    for (let i = 0; i < pending.length; i += CHUNK) {
      const slice = pending.slice(i, i + CHUNK);
      socket.emit('board:stroke', {
        id: stroke.id,
        color: stroke.color,
        size: stroke.size,
        points: slice,
        done: done && i + CHUNK >= pending.length ? true : undefined,
      });
    }
    cur.sent = stroke.points.length;
  };

  const down = (e: ReactPointerEvent<HTMLCanvasElement>) => {
    if (e.button !== 0 && e.pointerType === 'mouse') return;
    e.currentTarget.setPointerCapture(e.pointerId);
    const stroke: Stroke = { id: uid().slice(0, 20), color, size, points: [norm(e)], by: meId };
    strokes.current.push(stroke);
    current.current = { stroke, sent: 0, timer: window.setInterval(() => flush(false), 60) };
    const c = canvas.current!;
    paint(c.getContext('2d')!, stroke, c.width, c.height);
    setEmpty(false);
  };

  const move = (e: ReactPointerEvent<HTMLCanvasElement>) => {
    const cur = current.current;
    if (!cur) return;
    const c = canvas.current!;
    const ctx = c.getContext('2d')!;
    const events = e.nativeEvent.getCoalescedEvents?.() ?? [];
    const list = events.length ? events : [e.nativeEvent];
    const from = cur.stroke.points.length;
    for (const ev of list) cur.stroke.points.push(norm(ev));
    paint(ctx, cur.stroke, c.width, c.height, from);
  };

  const up = () => {
    const cur = current.current;
    if (!cur) return;
    window.clearInterval(cur.timer);
    flush(true);
    current.current = null;
  };

  useEffect(
    () => () => {
      if (current.current) window.clearInterval(current.current.timer);
    },
    [],
  );

  const undo = () => {
    if (socket?.connected) {
      socket.emit('board:undo');
    } else if (strokes.current.length > 0) {
      strokes.current.pop();
      redraw();
    }
  };

  const save = () => {
    canvas.current?.toBlob((blob) => {
      if (!blob) return;
      const a = document.createElement('a');
      a.href = URL.createObjectURL(blob);
      a.download = `twyne-drawing-${new Date().toISOString().slice(0, 10)}.png`;
      a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 4000);
    }, 'image/png');
  };

  return (
    <div className="wb">
      <div className="wb__tools glass glass--md" role="toolbar" aria-label="Drawing tools">
        <div className="wb__group" role="radiogroup" aria-label="Colour">
          {COLORS.map((c) => (
            <button
              key={c.hex}
              type="button"
              role="radio"
              aria-checked={color === c.hex}
              aria-label={c.name}
              title={c.name}
              className={cx('wb__swatch', color === c.hex && 'is-on')}
              style={{ background: c.hex }}
              onClick={() => setColor(c.hex)}
            />
          ))}
        </div>
        <div className="wb__group" role="radiogroup" aria-label="Brush size">
          {SIZES.map((s) => (
            <button key={s.px} type="button" role="radio" aria-checked={size === s.px} aria-label={s.name} title={s.name} className={cx('wb__size', size === s.px && 'is-on')} onClick={() => setSize(s.px)}>
              <i style={{ width: s.px + 4, height: s.px + 4 }} />
            </button>
          ))}
        </div>
        <span className="grow" />
        <IconButton icon="undo" label="Undo my last stroke" onClick={undo} disabled={empty} />
        <IconButton icon="upload" label="Save as image" onClick={save} disabled={empty} />
        <IconButton icon="trash" label="Clear the board" tone="danger" onClick={() => setConfirmClear(true)} disabled={empty} />
      </div>

      <div className="wb__board glass glass--md">
        <canvas
          ref={canvas}
          className="wb__canvas"
          role="img"
          aria-label="Shared drawing board. Draw with your mouse, finger or pen; your pair sees it live."
          onPointerDown={down}
          onPointerMove={move}
          onPointerUp={up}
          onPointerCancel={up}
        />
        {empty ? <p className="wb__hint">Draw anything. Your pair sees every stroke as you make it.</p> : null}
      </div>

      <Modal
        open={confirmClear}
        onClose={() => setConfirmClear(false)}
        title="Clear the whole board?"
        description="This removes everyone's drawings for both of you."
        actions={
          <>
            <Button variant="ghost" onClick={() => setConfirmClear(false)}>
              Keep drawing
            </Button>
            <Button
              variant="danger"
              onClick={() => {
                strokes.current = [];
                redraw();
                socket?.emit('board:clear');
                setConfirmClear(false);
              }}
            >
              Clear board
            </Button>
          </>
        }
      />
    </div>
  );
}
