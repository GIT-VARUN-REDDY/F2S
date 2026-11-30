import { useCallback, useEffect, useRef, useState, type PointerEvent as ReactPointerEvent } from 'react';
import type { BoardBrush, StrokeChunk } from '@f2s/shared';
import { cx, uid } from '../lib/format';
import { ask } from '../lib/socket';
import { useAuth } from '../state/auth';
import { useLive } from '../state/live';
import { Icon, type IconName } from '../ui/icons';
import { Button, IconButton, Modal } from '../ui/kit';

interface Stroke {
  id: string;
  color: string;
  size: number;
  points: Array<[number, number]>;
  kind?: 'stroke' | 'fill';
  brush?: BoardBrush;
  by?: string;
}

const COLORS = [
  { hex: '#f6f5ff', name: 'White' },
  { hex: '#46e3d2', name: 'Tide' },
  { hex: '#38bdf8', name: 'Sky' },
  { hex: '#9a86ff', name: 'Violet' },
  { hex: '#ff7e95', name: 'Ember' },
  { hex: '#ff5c5c', name: 'Coral' },
  { hex: '#ffc866', name: 'Amber' },
  { hex: '#5fe3a1', name: 'Mint' },
  { hex: '#a3e635', name: 'Lime' },
  { hex: '#f472b6', name: 'Pink' },
] as const;

const BRUSHES: ReadonlyArray<{ id: BoardBrush; label: string; icon: IconName }> = [
  { id: 'pen', label: 'Pen', icon: 'pencil' },
  { id: 'marker', label: 'Marker', icon: 'sliders' },
  { id: 'neon', label: 'Neon', icon: 'sparkles' },
  { id: 'eraser', label: 'Eraser', icon: 'eraser' },
];

const SIZES = [
  { px: 3, name: 'Fine' },
  { px: 7, name: 'Medium' },
  { px: 14, name: 'Bold' },
  { px: 24, name: 'XL' },
] as const;

const BG = '#0d0b24';
const REF_WIDTH = 1000; // strokes are authored against a 1000px-wide board and scale from there
const CHUNK = 160; // server accepts at most 200 points per message
const FILL_TOLERANCE = 78;

function hexToRgb(hex: string): [number, number, number] {
  const n = parseInt(hex.slice(1), 16);
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
}

/** Fast 4-connected scanline flood fill for filling closed loops cleanly. */
function floodFill(ctx: CanvasRenderingContext2D, w: number, h: number, nx: number, ny: number, fillHex: string) {
  if (w <= 0 || h <= 0) return;
  const sx = Math.max(0, Math.min(w - 1, Math.round(nx * (w - 1))));
  const sy = Math.max(0, Math.min(h - 1, Math.round(ny * (h - 1))));
  const img = ctx.getImageData(0, 0, w, h);
  const d = img.data;
  const startOff = (sy * w + sx) * 4;
  const tr = d[startOff]!;
  const tg = d[startOff + 1]!;
  const tb = d[startOff + 2]!;
  const [fr, fg, fb] = hexToRgb(fillHex);

  if (Math.abs(tr - fr) + Math.abs(tg - fg) + Math.abs(tb - fb) <= 10) return;

  const seen = new Uint8Array(w * h);
  const matches = (idx: number) => {
    const o = idx * 4;
    return Math.abs(d[o]! - tr) + Math.abs(d[o + 1]! - tg) + Math.abs(d[o + 2]! - tb) <= FILL_TOLERANCE;
  };
  const colorize = (idx: number) => {
    const o = idx * 4;
    d[o] = fr;
    d[o + 1] = fg;
    d[o + 2] = fb;
    d[o + 3] = 255;
  };

  const stack: number[] = [sx, sy];
  while (stack.length > 0) {
    const y = stack.pop()!;
    const x = stack.pop()!;
    let lx = x;
    while (lx >= 0 && !seen[y * w + lx] && matches(y * w + lx)) lx--;
    lx++;
    let rx = x;
    while (rx < w && !seen[y * w + rx] && matches(y * w + rx)) rx++;
    rx--;

    let spanAbove = false;
    let spanBelow = false;
    for (let cx = lx; cx <= rx; cx++) {
      const idx = y * w + cx;
      seen[idx] = 1;
      colorize(idx);

      if (y > 0) {
        const up = (y - 1) * w + cx;
        const ok = !seen[up] && matches(up);
        if (!spanAbove && ok) {
          stack.push(cx, y - 1);
          spanAbove = true;
        } else if (spanAbove && !ok) {
          spanAbove = false;
        }
      }
      if (y < h - 1) {
        const down = (y + 1) * w + cx;
        const ok = !seen[down] && matches(down);
        if (!spanBelow && ok) {
          stack.push(cx, y + 1);
          spanBelow = true;
        } else if (spanBelow && !ok) {
          spanBelow = false;
        }
      }
    }
  }
  ctx.putImageData(img, 0, 0);
}

/** Draws a stroke (or flood fill) with midpoint-smoothed curves and brush styles. */
function paint(ctx: CanvasRenderingContext2D, s: Stroke, w: number, h: number, from = 0) {
  const pts = s.points;
  if (!pts.length) return;
  if (s.kind === 'fill') {
    floodFill(ctx, w, h, pts[0]![0], pts[0]![1], s.color);
    return;
  }

  const brush = s.brush ?? 'pen';
  const color = brush === 'eraser' ? BG : s.color;
  const widthScale = brush === 'marker' ? 1.55 : 1;
  const lineWidth = s.size * widthScale * (w / REF_WIDTH);

  ctx.save();
  ctx.strokeStyle = color;
  ctx.fillStyle = color;
  ctx.lineCap = 'round';
  ctx.lineJoin = 'round';
  ctx.lineWidth = lineWidth;
  if (brush === 'marker') {
    ctx.globalAlpha = 0.45;
  } else if (brush === 'neon') {
    ctx.shadowColor = color;
    ctx.shadowBlur = Math.max(8, lineWidth * 1.6);
  }

  const X = (p: [number, number]) => p[0] * w;
  const Y = (p: [number, number]) => p[1] * h;

  if (pts.length === 1) {
    ctx.beginPath();
    ctx.arc(X(pts[0]!), Y(pts[0]!), lineWidth / 2, 0, Math.PI * 2);
    ctx.fill();
    ctx.restore();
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
  ctx.restore();
}

export function Whiteboard() {
  const { socket } = useLive();
  const { user } = useAuth();
  const [color, setColor] = useState<string>(COLORS[1].hex);
  const [brush, setBrush] = useState<BoardBrush>('pen');
  const [tool, setTool] = useState<'draw' | 'fill'>('draw');
  const [size, setSize] = useState<number>(SIZES[1].px);
  const [confirmClear, setConfirmClear] = useState(false);
  const [empty, setEmpty] = useState(true);
  const [full, setFull] = useState(false);

  useEffect(() => {
    if (!full) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setFull(false);
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [full]);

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
      const nw = Math.max(1, Math.round(r.width * dpr));
      const nh = Math.max(1, Math.round(r.height * dpr));
      if (c.width === nw && c.height === nh) return;
      c.width = nw;
      c.height = nh;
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
          strokes.current = list.map((s) => ({
            id: s.id,
            color: s.color,
            size: s.size,
            points: s.points,
            kind: s.kind,
            brush: s.brush,
            by: s.by,
          }));
          redraw();
        })
        .catch(() => undefined);
    void sync();

    const onStroke = (chunk: StrokeChunk) => {
      let s = strokes.current.find((x) => x.id === chunk.id);
      const c = canvas.current;
      const ctx = c?.getContext('2d');
      if (!s) {
        s = { id: chunk.id, color: chunk.color, size: chunk.size, points: [], kind: chunk.kind, brush: chunk.brush, by: chunk.by };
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

  /* ---- drawing & filling ---- */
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
        kind: stroke.kind,
        brush: stroke.brush,
        done: done && i + CHUNK >= pending.length ? true : undefined,
      });
    }
    cur.sent = stroke.points.length;
  };

  const down = (e: ReactPointerEvent<HTMLCanvasElement>) => {
    if (e.button !== 0 && e.pointerType === 'mouse') return;
    const pt = norm(e);
    const c = canvas.current!;
    const ctx = c.getContext('2d')!;

    if (tool === 'fill') {
      const fillItem: Stroke = { id: uid().slice(0, 20), color, size: 1, points: [pt], kind: 'fill', by: meId };
      strokes.current.push(fillItem);
      paint(ctx, fillItem, c.width, c.height);
      setEmpty(false);
      socket?.emit('board:stroke', { id: fillItem.id, color: fillItem.color, size: fillItem.size, points: fillItem.points, kind: 'fill', done: true });
      return;
    }

    e.currentTarget.setPointerCapture(e.pointerId);
    const stroke: Stroke = { id: uid().slice(0, 20), color, size, points: [pt], kind: 'stroke', brush, by: meId };
    strokes.current.push(stroke);
    current.current = { stroke, sent: 0, timer: window.setInterval(() => flush(false), 60) };
    paint(ctx, stroke, c.width, c.height);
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
      a.download = `pairzee-drawing-${new Date().toISOString().slice(0, 10)}.png`;
      a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 4000);
    }, 'image/png');
  };

  const isCustomColor = !COLORS.some((c) => c.hex.toLowerCase() === color.toLowerCase());

  return (
    <div className={cx('wb', full && 'wb--full')}>
      <div className="wb__tools glass glass--md" role="toolbar" aria-label="Drawing tools">
        <div className="wb__section">
          <span className="wb__label">Colors</span>
          <div className="wb__group" role="radiogroup" aria-label="Colors">
            {COLORS.map((c) => (
              <button
                key={c.hex}
                type="button"
                role="radio"
                aria-checked={color === c.hex}
                aria-label={c.name}
                title={c.name}
                className={cx('wb__swatch', color === c.hex && 'is-on')}
                style={{ background: c.hex, ['--sw' as string]: c.hex }}
                onClick={() => {
                  setColor(c.hex);
                  if (brush === 'eraser') setBrush('pen');
                }}
              />
            ))}
            <label className={cx('wb__swatch wb__swatch--custom', isCustomColor && 'is-on')} title="Custom color" style={isCustomColor ? { background: color, ['--sw' as string]: color } : undefined}>
              <input
                type="color"
                aria-label="Custom color"
                value={color}
                onChange={(e) => {
                  setColor(e.target.value);
                  if (brush === 'eraser') setBrush('pen');
                }}
              />
              <span aria-hidden="true">+</span>
            </label>
          </div>
        </div>

        <div className="wb__section">
          <span className="wb__label">Brush</span>
          <div className="wb__group" role="radiogroup" aria-label="Brush style">
            {BRUSHES.map((b) => (
              <button
                key={b.id}
                type="button"
                role="radio"
                aria-checked={tool === 'draw' && brush === b.id}
                className={cx('wb__pill', tool === 'draw' && brush === b.id && 'is-on')}
                onClick={() => {
                  setBrush(b.id);
                  setTool('draw');
                }}
              >
                <Icon name={b.icon} size={15} />
                <span>{b.label}</span>
              </button>
            ))}
          </div>
          <div className="wb__group" role="radiogroup" aria-label="Brush size">
            {SIZES.map((s) => (
              <button
                key={s.px}
                type="button"
                role="radio"
                aria-checked={size === s.px}
                aria-label={s.name}
                title={`${s.name} (${s.px}px)`}
                className={cx('wb__size', size === s.px && 'is-on')}
                onClick={() => {
                  setSize(s.px);
                  setTool('draw');
                }}
              >
                <i style={{ width: Math.min(18, s.px + 3), height: Math.min(18, s.px + 3) }} />
              </button>
            ))}
          </div>
        </div>

        <div className="wb__section">
          <span className="wb__label">Fill &amp; Actions</span>
          <div className="wb__group">
            <button
              type="button"
              aria-pressed={tool === 'fill'}
              className={cx('wb__pill wb__pill--fill', tool === 'fill' && 'is-on')}
              onClick={() => setTool((t) => (t === 'fill' ? 'draw' : 'fill'))}
              title="Tap inside any closed loop to fill it with the selected color"
            >
              <Icon name="bucket" size={16} />
              <span>Fill loop</span>
            </button>
            <IconButton icon="undo" label="Undo my last stroke" onClick={undo} disabled={empty} />
            <IconButton icon="upload" label="Save as image" onClick={save} disabled={empty} />
            <IconButton icon="trash" label="Clear the board" tone="danger" onClick={() => setConfirmClear(true)} disabled={empty} />
            <IconButton icon={full ? 'minimize' : 'expand'} label={full ? 'Exit full screen' : 'Full screen'} onClick={() => setFull((f) => !f)} aria-pressed={full} />
          </div>
        </div>
      </div>

      <div className={cx('wb__board glass glass--md', tool === 'fill' && 'is-fill')}>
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
        {empty ? (
          <p className="wb__hint">
            {tool === 'fill' ? 'Draw a closed shape first, then tap inside it to fill.' : 'Draw anything. Your pair sees every stroke as you make it.'}
          </p>
        ) : tool === 'fill' ? (
          <p className="wb__fill-badge" aria-live="polite">
            <Icon name="bucket" size={14} /> Tap inside any closed loop to fill
          </p>
        ) : null}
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
