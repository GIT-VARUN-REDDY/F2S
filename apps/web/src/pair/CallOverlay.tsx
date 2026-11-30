import { useCallback, useEffect, useLayoutEffect, useRef, useState, type PointerEvent as ReactPointerEvent } from 'react';
import { clock, cx } from '../lib/format';
import { useLocation } from '../lib/router';
import { useCallState, useLive } from '../state/live';
import { Avatar, Button, IconButton, Modal } from '../ui/kit';

type Corner = 'tr' | 'tl' | 'br' | 'bl';
const CORNERS: readonly Corner[] = ['tr', 'tl', 'br', 'bl'];
type Anchor = 'tl' | 'tc' | 'tr' | 'ml' | 'mr' | 'bl' | 'bc' | 'br';
const ANCHORS: readonly Anchor[] = ['tl', 'tc', 'tr', 'ml', 'mr', 'bl', 'bc', 'br'];
const clamp = (n: number, min: number, max: number) => Math.max(min, Math.min(max, n));

function anchorPoint(anchor: Anchor, vw: number, vh: number, w: number, h: number) {
  const pad = 12;
  const topY = vw <= 860 ? 68 : 78;
  const bottomY = Math.max(topY, vh - h - (vw <= 860 ? 94 : 16));
  const midY = Math.round((topY + bottomY) / 2);
  const leftX = pad;
  const rightX = Math.max(pad, vw - w - pad);
  const midX = Math.round((leftX + rightX) / 2);
  const x = anchor === 'tl' || anchor === 'ml' || anchor === 'bl' ? leftX : anchor === 'tc' || anchor === 'bc' ? midX : rightX;
  const y = anchor === 'tl' || anchor === 'tc' || anchor === 'tr' ? topY : anchor === 'ml' || anchor === 'mr' ? midY : bottomY;
  return { x, y };
}

/** Attaches a MediaStream whenever the media element mounts or the stream changes. */
function useAttachedStream(stream: MediaStream | null) {
  const [el, setEl] = useState<HTMLVideoElement | null>(null);
  useEffect(() => {
    if (!el) return;
    if (el.srcObject !== stream) el.srcObject = stream;
    if (stream) void el.play().catch(() => undefined);
  }, [el, stream]);
  return setEl;
}

function useElapsed(startedAt: number | null): string {
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    if (!startedAt) return;
    setNow(Date.now());
    const t = window.setInterval(() => setNow(Date.now()), 1000);
    return () => window.clearInterval(t);
  }, [startedAt]);
  return startedAt ? clock(Math.max(0, Math.floor((now - startedAt) / 1000))) : '0:00';
}

function cornerPoint(corner: Corner, cw: number, ch: number, pw: number, ph: number, barH: number) {
  const pad = 14;
  const maxX = Math.max(pad, cw - pw - pad);
  const topY = corner === 'tl' ? 68 : pad;
  const bottomY = Math.max(topY, ch - ph - Math.max(76, barH + 12));
  return {
    x: corner === 'tl' || corner === 'bl' ? pad : maxX,
    y: corner === 'tl' || corner === 'tr' ? topY : bottomY,
  };
}

/**
 * Ringing, connecting and in-call UI. The call lives in a floating window rather than a modal so
 * people can keep playing, browsing or drawing while they talk.
 */
export function CallOverlay() {
  const call = useCallState();
  const { pair } = useLive();
  const { pathname, search } = useLocation();
  const [expanded, setExpanded] = useState(false);
  const [leavePrompt, setLeavePrompt] = useState(false);
  const [remotePortrait, setRemotePortrait] = useState(false);
  const [corner, setCorner] = useState<Corner>('tr');
  const [pipPos, setPipPos] = useState<{ x: number; y: number } | null>(null);
  const [dragPos, setDragPos] = useState<{ x: number; y: number } | null>(null);
  const [cardAnchor, setCardAnchor] = useState<Anchor>('bl');
  const [cardPos, setCardPos] = useState<{ x: number; y: number } | null>(null);
  const cardDragRef = useRef<{
    id: number;
    startX: number;
    startY: number;
    originX: number;
    originY: number;
    curX: number;
    curY: number;
    lastX: number;
    lastY: number;
    lastT: number;
    vx: number;
    vy: number;
  } | null>(null);

  const callRef = useRef<HTMLElement>(null);
  const localWrapRef = useRef<HTMLDivElement>(null);
  const barRef = useRef<HTMLDivElement>(null);
  const prevRect = useRef<DOMRect | null>(null);
  const phaseRef = useRef(call.phase);
  phaseRef.current = call.phase;
  const expandedRef = useRef(false);
  const pushedHistory = useRef(false);
  const guardArmedRef = useRef(false);
  const leavingRef = useRef(false);
  const dragRef = useRef<{
    id: number;
    startX: number;
    startY: number;
    originX: number;
    originY: number;
    curX: number;
    curY: number;
    lastX: number;
    lastY: number;
    lastT: number;
    vx: number;
    vy: number;
  } | null>(null);

  const [zoom, setZoom] = useState({ scale: 1, x: 0, y: 0 });
  const [zoomActive, setZoomActive] = useState(false);
  const zoomRef = useRef({ scale: 1, x: 0, y: 0 });
  const zoomPointersRef = useRef<Map<number, { x: number; y: number }>>(new Map());
  const pinchRef = useRef<{ startDist: number; startScale: number; startX: number; startY: number; midX: number; midY: number } | null>(null);
  const panRef = useRef<{ id: number; startX: number; startY: number; originX: number; originY: number; moved: boolean } | null>(null);
  const lastTapRef = useRef<{ t: number; x: number; y: number } | null>(null);

  const setRemoteEl = useAttachedStream(call.remoteStream);
  const setLocalEl = useAttachedStream(call.localStream);
  const elapsed = useElapsed(call.startedAt);

  const applyZoom = useCallback((next: { scale: number; x: number; y: number }) => {
    zoomRef.current = next;
    setZoom(next);
  }, []);

  const resetZoom = useCallback(() => {
    zoomPointersRef.current.clear();
    pinchRef.current = null;
    panRef.current = null;
    lastTapRef.current = null;
    setZoomActive(false);
    applyZoom({ scale: 1, x: 0, y: 0 });
  }, [applyZoom]);

  const captureRect = useCallback(() => {
    prevRect.current = callRef.current?.getBoundingClientRect() ?? null;
  }, []);

  const expand = useCallback(() => {
    if (expandedRef.current) return;
    captureRect();
    expandedRef.current = true;
    if (!pushedHistory.current) {
      window.history.pushState({ pairzeeCallFull: true }, '');
      pushedHistory.current = true;
    }
    setExpanded(true);
  }, [captureRect]);

  const minimize = useCallback(() => {
    if (!expandedRef.current) return;
    captureRect();
    expandedRef.current = false;
    setDragPos(null);
    dragRef.current = null;
    resetZoom();
    setExpanded(false);
    if (pushedHistory.current) {
      pushedHistory.current = false;
      window.history.back();
    }
  }, [captureRect, resetZoom]);

  const stayInCall = useCallback(() => {
    setLeavePrompt(false);
  }, []);

  const confirmLeave = useCallback(() => {
    leavingRef.current = true;
    guardArmedRef.current = false;
    setLeavePrompt(false);
    call.hangup();
    window.history.back();
  }, [call]);

  /* Arm a root history guard while in a call so pressing Back to leave the site warns first. */
  useEffect(() => {
    if (call.phase === 'idle' || leavePrompt || leavingRef.current) return;
    const st = window.history.state as { pairzeeRoot?: boolean; pairzeeCallGuard?: boolean; pairzeeCallFull?: boolean } | null;
    if (st?.pairzeeRoot && !st.pairzeeCallGuard) {
      window.history.pushState({ ...st, pairzeeCallGuard: true }, '');
      guardArmedRef.current = true;
    } else if (st?.pairzeeCallGuard) {
      guardArmedRef.current = true;
    } else if (!st?.pairzeeCallFull) {
      guardArmedRef.current = false;
    }
  }, [call.phase, pathname, search, leavePrompt]);

  /* Back button minimizes fullscreen video first; at app root it prompts before cutting the call. */
  useEffect(() => {
    const onPop = () => {
      if (leavingRef.current) return;
      if (expandedRef.current) {
        pushedHistory.current = false;
        captureRect();
        expandedRef.current = false;
        setDragPos(null);
        dragRef.current = null;
        resetZoom();
        setExpanded(false);
        return;
      }
      if (phaseRef.current === 'idle') return;
      const st = window.history.state as { pairzeeRoot?: boolean; pairzeeCallGuard?: boolean } | null;
      if (st?.pairzeeCallGuard) {
        guardArmedRef.current = true;
        return;
      }
      if (guardArmedRef.current && st?.pairzeeRoot) {
        guardArmedRef.current = false;
        setLeavePrompt(true);
      }
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && expandedRef.current) minimize();
    };
    window.addEventListener('popstate', onPop);
    window.addEventListener('keydown', onKey);
    return () => {
      window.removeEventListener('popstate', onPop);
      window.removeEventListener('keydown', onKey);
    };
  }, [captureRect, minimize]);

  useEffect(() => {
    if (call.phase !== 'idle') return;
    expandedRef.current = false;
    setExpanded(false);
    setLeavePrompt(false);
    setRemotePortrait(false);
    leavingRef.current = false;
    guardArmedRef.current = false;
    setDragPos(null);
    dragRef.current = null;
    resetZoom();
    setCorner('tr');
    if (pushedHistory.current) {
      pushedHistory.current = false;
      if ((window.history.state as { pairzeeCallFull?: boolean } | null)?.pairzeeCallFull) window.history.back();
    } else if ((window.history.state as { pairzeeCallGuard?: boolean } | null)?.pairzeeCallGuard) {
      window.history.back();
    }
  }, [call.phase]);

  /* Liquid FLIP transition between floating mini window and fullscreen. */
  useLayoutEffect(() => {
    const el = callRef.current;
    const first = prevRect.current;
    prevRect.current = null;
    if (!el || !first) return;
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;

    const last = el.getBoundingClientRect();
    if (!last.width || !last.height) return;
    const dx = first.left - last.left;
    const dy = first.top - last.top;
    const sx = first.width / last.width;
    const sy = first.height / last.height;

    el.style.transition = 'none';
    el.style.transformOrigin = 'top left';
    el.style.transform = `translate3d(${dx}px, ${dy}px, 0) scale(${sx}, ${sy})`;
    void el.offsetWidth;
    el.style.transition = 'transform 460ms cubic-bezier(0.22, 1, 0.36, 1), border-radius 460ms cubic-bezier(0.22, 1, 0.36, 1)';
    el.style.transform = 'translate3d(0px, 0px, 0) scale(1, 1)';

    const reset = () => {
      el.style.transition = '';
      el.style.transform = '';
      el.style.transformOrigin = '';
    };
    const onEnd = (ev: TransitionEvent) => {
      if (ev.target !== el || ev.propertyName !== 'transform') return;
      reset();
      el.removeEventListener('transitionend', onEnd);
    };
    el.addEventListener('transitionend', onEnd);
    const fallback = window.setTimeout(() => {
      reset();
      el.removeEventListener('transitionend', onEnd);
    }, 520);
    return () => {
      window.clearTimeout(fallback);
      el.removeEventListener('transitionend', onEnd);
    };
  }, [expanded]);

  /* Keep the snapped PiP corner aligned to the fullscreen container on layout/resize. */
  const syncPipCorner = useCallback(() => {
    const host = callRef.current;
    const pip = localWrapRef.current;
    if (!expandedRef.current || !host || !pip) {
      setPipPos(null);
      return;
    }
    const cw = host.clientWidth;
    const ch = host.clientHeight;
    const pw = pip.offsetWidth;
    const ph = pip.offsetHeight;
    const barH = barRef.current?.offsetHeight ?? 76;
    if (!cw || !ch || !pw || !ph) return;
    setPipPos(cornerPoint(corner, cw, ch, pw, ph, barH));
  }, [corner]);

  useLayoutEffect(() => {
    if (!expanded) {
      setPipPos(null);
      return;
    }
    syncPipCorner();
    const host = callRef.current;
    if (!host || typeof ResizeObserver === 'undefined') return;
    const ro = new ResizeObserver(syncPipCorner);
    ro.observe(host);
    return () => ro.disconnect();
  }, [expanded, call.camOn, syncPipCorner]);

  const onPipDown = (e: ReactPointerEvent<HTMLDivElement>) => {
    if (!expanded || !callRef.current || !localWrapRef.current) return;
    e.stopPropagation();
    e.currentTarget.setPointerCapture(e.pointerId);
    const cur =
      dragPos ??
      pipPos ??
      cornerPoint(
        corner,
        callRef.current.clientWidth,
        callRef.current.clientHeight,
        localWrapRef.current.offsetWidth,
        localWrapRef.current.offsetHeight,
        barRef.current?.offsetHeight ?? 76,
      );
    dragRef.current = {
      id: e.pointerId,
      startX: e.clientX,
      startY: e.clientY,
      originX: cur.x,
      originY: cur.y,
      curX: cur.x,
      curY: cur.y,
      lastX: e.clientX,
      lastY: e.clientY,
      lastT: performance.now(),
      vx: 0,
      vy: 0,
    };
    setDragPos(cur);
  };

  const onPipMove = (e: ReactPointerEvent<HTMLDivElement>) => {
    const d = dragRef.current;
    const host = callRef.current;
    const pip = localWrapRef.current;
    if (!d || d.id !== e.pointerId || !host || !pip) return;
    const pad = 10;
    const maxX = Math.max(pad, host.clientWidth - pip.offsetWidth - pad);
    const maxY = Math.max(pad, host.clientHeight - pip.offsetHeight - pad);
    const nx = clamp(d.originX + (e.clientX - d.startX), pad, maxX);
    const ny = clamp(d.originY + (e.clientY - d.startY), pad, maxY);

    const now = performance.now();
    const dt = Math.max(1, now - d.lastT);
    d.vx = d.vx * 0.5 + ((e.clientX - d.lastX) / dt) * 0.5;
    d.vy = d.vy * 0.5 + ((e.clientY - d.lastY) / dt) * 0.5;
    d.lastX = e.clientX;
    d.lastY = e.clientY;
    d.lastT = now;
    d.curX = nx;
    d.curY = ny;
    setDragPos({ x: nx, y: ny });
  };

  const onPipEnd = (e: ReactPointerEvent<HTMLDivElement>) => {
    const d = dragRef.current;
    if (!d || d.id !== e.pointerId) return;
    dragRef.current = null;
    const host = callRef.current;
    const pip = localWrapRef.current;
    setDragPos(null);
    if (!host || !pip) return;

    const cw = host.clientWidth;
    const ch = host.clientHeight;
    const pw = pip.offsetWidth;
    const ph = pip.offsetHeight;
    const barH = barRef.current?.offsetHeight ?? 76;
    const projX = d.curX + d.vx * 140;
    const projY = d.curY + d.vy * 140;

    let best: Corner = corner;
    let bestDist = Infinity;
    for (const c of CORNERS) {
      const pt = cornerPoint(c, cw, ch, pw, ph, barH);
      const dist = Math.hypot(projX - pt.x, projY - pt.y);
      if (dist < bestDist) {
        bestDist = dist;
        best = c;
      }
    }
    setCorner(best);
    setPipPos(cornerPoint(best, cw, ch, pw, ph, barH));
  };

  const hasRemoteVideoTrack = !!call.remoteStream && call.remoteStream.getVideoTracks().length > 0;
  const isVideo = call.mode === 'video' || call.sharing || (call.remoteMedia.video && hasRemoteVideoTrack);

  useEffect(() => {
    if (call.phase === 'idle' || !isVideo || expanded) return;
    const sync = () => {
      const el = callRef.current;
      if (!el) return;
      setCardPos(anchorPoint(cardAnchor, window.innerWidth, window.innerHeight, el.offsetWidth, el.offsetHeight));
    };
    sync();
    window.addEventListener('resize', sync);
    return () => window.removeEventListener('resize', sync);
  }, [call.phase, isVideo, expanded, remotePortrait, cardAnchor]);

  const onCardDown = (e: ReactPointerEvent<HTMLElement>) => {
    if (expanded || !isVideo || !callRef.current) return;
    if ((e.target as HTMLElement).closest('button')) return;
    const el = callRef.current;
    el.setPointerCapture(e.pointerId);
    const cur = cardPos ?? anchorPoint(cardAnchor, window.innerWidth, window.innerHeight, el.offsetWidth, el.offsetHeight);
    el.style.transition = 'none';
    cardDragRef.current = {
      id: e.pointerId,
      startX: e.clientX,
      startY: e.clientY,
      originX: cur.x,
      originY: cur.y,
      curX: cur.x,
      curY: cur.y,
      lastX: e.clientX,
      lastY: e.clientY,
      lastT: performance.now(),
      vx: 0,
      vy: 0,
    };
  };

  const onCardMove = (e: ReactPointerEvent<HTMLElement>) => {
    const d = cardDragRef.current;
    const el = callRef.current;
    if (!d || d.id !== e.pointerId || !el) return;
    const pad = 8;
    const maxX = Math.max(pad, window.innerWidth - el.offsetWidth - pad);
    const maxY = Math.max(pad, window.innerHeight - el.offsetHeight - pad);
    const nx = clamp(d.originX + (e.clientX - d.startX), pad, maxX);
    const ny = clamp(d.originY + (e.clientY - d.startY), pad, maxY);

    const now = performance.now();
    const dt = Math.max(1, now - d.lastT);
    d.vx = d.vx * 0.5 + ((e.clientX - d.lastX) / dt) * 0.5;
    d.vy = d.vy * 0.5 + ((e.clientY - d.lastY) / dt) * 0.5;
    d.lastX = e.clientX;
    d.lastY = e.clientY;
    d.lastT = now;
    d.curX = nx;
    d.curY = ny;
    el.style.transform = `translate3d(${nx}px, ${ny}px, 0)`;
  };

  const onCardEnd = (e: ReactPointerEvent<HTMLElement>) => {
    const d = cardDragRef.current;
    const el = callRef.current;
    if (!d || d.id !== e.pointerId || !el) return;
    cardDragRef.current = null;
    if (e.type === 'pointerup' && Math.hypot(e.clientX - d.startX, e.clientY - d.startY) < 6) {
      expand();
      return;
    }
    const vw = window.innerWidth;
    const vh = window.innerHeight;
    const w = el.offsetWidth;
    const h = el.offsetHeight;
    const projX = d.curX + d.vx * 140;
    const projY = d.curY + d.vy * 140;

    let best: Anchor = cardAnchor;
    let bestDist = Infinity;
    for (const a of ANCHORS) {
      const pt = anchorPoint(a, vw, vh, w, h);
      const dist = Math.hypot(projX - pt.x, projY - pt.y);
      if (dist < bestDist) {
        bestDist = dist;
        best = a;
      }
    }
    const target = anchorPoint(best, vw, vh, w, h);
    el.style.transition = 'transform 380ms cubic-bezier(0.22, 1, 0.36, 1)';
    el.style.transform = `translate3d(${target.x}px, ${target.y}px, 0)`;
    setCardAnchor(best);
    setCardPos(target);
  };

  const clampPan = (x: number, y: number, scale: number, el: HTMLElement) => {
    const maxX = ((scale - 1) * el.clientWidth) / 2;
    const maxY = ((scale - 1) * el.clientHeight) / 2;
    return { x: clamp(x, -maxX, maxX), y: clamp(y, -maxY, maxY) };
  };

  const toggleDoubleTapZoom = (clientX: number, clientY: number, el: HTMLElement) => {
    setZoomActive(false);
    if (zoomRef.current.scale > 1.05) {
      applyZoom({ scale: 1, x: 0, y: 0 });
      return;
    }
    const nextScale = 2.2;
    const rect = el.getBoundingClientRect();
    const cx = clientX - (rect.left + rect.width / 2);
    const cy = clientY - (rect.top + rect.height / 2);
    const clamped = clampPan(-cx * (nextScale - 1), -cy * (nextScale - 1), nextScale, el);
    applyZoom({ scale: nextScale, ...clamped });
  };

  const onRemoteDown = (e: ReactPointerEvent<HTMLVideoElement>) => {
    if (!expanded || !showRemoteVideo) return;
    const el = e.currentTarget;
    el.setPointerCapture(e.pointerId);
    zoomPointersRef.current.set(e.pointerId, { x: e.clientX, y: e.clientY });

    if (zoomPointersRef.current.size === 2) {
      const [p1, p2] = Array.from(zoomPointersRef.current.values());
      const dist = Math.max(10, Math.hypot(p2.x - p1.x, p2.y - p1.y));
      panRef.current = null;
      lastTapRef.current = null;
      pinchRef.current = {
        startDist: dist,
        startScale: zoomRef.current.scale,
        startX: zoomRef.current.x,
        startY: zoomRef.current.y,
        midX: (p1.x + p2.x) / 2,
        midY: (p1.y + p2.y) / 2,
      };
      setZoomActive(true);
    } else if (zoomPointersRef.current.size === 1 && zoomRef.current.scale > 1.05) {
      panRef.current = {
        id: e.pointerId,
        startX: e.clientX,
        startY: e.clientY,
        originX: zoomRef.current.x,
        originY: zoomRef.current.y,
        moved: false,
      };
      setZoomActive(true);
    }
  };

  const onRemoteMove = (e: ReactPointerEvent<HTMLVideoElement>) => {
    if (!expanded || !showRemoteVideo) return;
    if (!zoomPointersRef.current.has(e.pointerId)) return;
    zoomPointersRef.current.set(e.pointerId, { x: e.clientX, y: e.clientY });
    const el = e.currentTarget;

    if (zoomPointersRef.current.size >= 2 && pinchRef.current) {
      const [p1, p2] = Array.from(zoomPointersRef.current.values());
      const curDist = Math.hypot(p2.x - p1.x, p2.y - p1.y);
      const curMidX = (p1.x + p2.x) / 2;
      const curMidY = (p1.y + p2.y) / 2;
      const pinch = pinchRef.current;
      const nextScale = clamp(pinch.startScale * (curDist / pinch.startDist), 1, 4);
      const ratio = nextScale / pinch.startScale;
      const rect = el.getBoundingClientRect();
      const offX = pinch.midX - (rect.left + rect.width / 2);
      const offY = pinch.midY - (rect.top + rect.height / 2);
      const rawX = pinch.startX * ratio + (curMidX - pinch.midX) - offX * (ratio - 1);
      const rawY = pinch.startY * ratio + (curMidY - pinch.midY) - offY * (ratio - 1);
      const clamped = clampPan(rawX, rawY, nextScale, el);
      applyZoom({ scale: nextScale, ...clamped });
      return;
    }

    const pan = panRef.current;
    if (pan && pan.id === e.pointerId && zoomRef.current.scale > 1.05) {
      const dx = e.clientX - pan.startX;
      const dy = e.clientY - pan.startY;
      if (Math.hypot(dx, dy) > 4) pan.moved = true;
      const clamped = clampPan(pan.originX + dx, pan.originY + dy, zoomRef.current.scale, el);
      applyZoom({ scale: zoomRef.current.scale, ...clamped });
    }
  };

  const onRemoteEnd = (e: ReactPointerEvent<HTMLVideoElement>) => {
    if (!expanded || !showRemoteVideo) return;
    const wasPinch = pinchRef.current !== null;
    const wasMovedPan = panRef.current?.id === e.pointerId && panRef.current.moved;
    zoomPointersRef.current.delete(e.pointerId);
    if (zoomPointersRef.current.size < 2) pinchRef.current = null;
    if (panRef.current?.id === e.pointerId) panRef.current = null;

    if (zoomPointersRef.current.size === 0) {
      setZoomActive(false);
      if (zoomRef.current.scale < 1.06) {
        applyZoom({ scale: 1, x: 0, y: 0 });
      }
      if (e.type === 'pointerup' && !wasPinch && !wasMovedPan) {
        const now = performance.now();
        const prev = lastTapRef.current;
        if (prev && now - prev.t < 300 && Math.hypot(e.clientX - prev.x, e.clientY - prev.y) < 32) {
          lastTapRef.current = null;
          toggleDoubleTapZoom(e.clientX, e.clientY, e.currentTarget);
        } else {
          lastTapRef.current = { t: now, x: e.clientX, y: e.clientY };
        }
      }
    }
  };

  const onRemoteWheel = (e: React.WheelEvent<HTMLVideoElement>) => {
    if (!expanded || !showRemoteVideo || !e.ctrlKey) return;
    e.preventDefault();
    const el = e.currentTarget;
    const nextScale = clamp(zoomRef.current.scale * (1 - e.deltaY * 0.01), 1, 4);
    if (nextScale < 1.03) {
      applyZoom({ scale: 1, x: 0, y: 0 });
      return;
    }
    const rect = el.getBoundingClientRect();
    const offX = e.clientX - (rect.left + rect.width / 2);
    const offY = e.clientY - (rect.top + rect.height / 2);
    const ratio = nextScale / zoomRef.current.scale;
    const rawX = zoomRef.current.x * ratio - offX * (ratio - 1);
    const rawY = zoomRef.current.y * ratio - offY * (ratio - 1);
    const clamped = clampPan(rawX, rawY, nextScale, el);
    applyZoom({ scale: nextScale, ...clamped });
  };

  if (call.phase === 'idle' || !pair) return null;
  const partner = pair.partner;
  const video = isVideo;
  const live = call.phase === 'connecting' || call.phase === 'active';

  const leaveModal = (
    <Modal
      open={leavePrompt}
      onClose={stayInCall}
      title="Leave this call?"
      description={`Going back out of Pairzee will cut your ${video ? 'video' : 'voice'} call with ${partner.name}.`}
      actions={
        <>
          <Button variant="ghost" onClick={stayInCall}>
            Stay in call
          </Button>
          <Button variant="danger" onClick={confirmLeave}>
            End call &amp; go back
          </Button>
        </>
      }
    />
  );

  if (call.phase === 'incoming') {
    return (
      <>
        <div className="ring glass glass--solid glass--xl" role="alertdialog" aria-labelledby="ring-title" aria-describedby="ring-sub">
          <Avatar name={partner.name} photo={partner.photo} size={52} />
          <div className="grow">
            <p id="ring-title" className="ring__title">
              {partner.name}
            </p>
            <p id="ring-sub" className="ring__sub">
              Incoming {video ? 'video' : 'voice'} call
            </p>
          </div>
          <IconButton icon="phoneOff" label="Decline call" tone="danger" round onClick={call.hangup} />
          <IconButton icon={video ? 'video' : 'phone'} label="Answer call" tone="glass" round className="ring__answer" onClick={() => void call.accept()} />
        </div>
        {leaveModal}
      </>
    );
  }

  if (call.phase === 'calling') {
    return (
      <>
        <div className="ring glass glass--solid glass--xl" role="status" aria-live="polite">
          <Avatar name={partner.name} photo={partner.photo} size={52} />
          <div className="grow">
            <p className="ring__title">Calling {partner.name}…</p>
            <p className="ring__sub">{video ? 'Video' : 'Voice'} call</p>
          </div>
          <IconButton icon="phoneOff" label="Cancel call" tone="danger" round onClick={call.hangup} />
        </div>
        {leaveModal}
      </>
    );
  }

  const showRemoteVideo = video && call.remoteMedia.video && !!call.remoteStream && (call.mode === 'video' || hasRemoteVideoTrack);
  const showLocalVideo = (call.sharing || (call.mode === 'video' && call.camOn)) && !!call.localStream;
  const activePip = dragPos ?? pipPos;
  const pipStyle =
    expanded && activePip
      ? {
          transform: `translate3d(${activePip.x}px, ${activePip.y}px, 0) scale(${dragPos ? 1.04 : 1})`,
        }
      : undefined;

  return (
    <>
      {video ? <div className={cx('call-backdrop', expanded && 'is-on')} aria-hidden="true" onClick={expanded ? minimize : undefined} /> : null}
      <section
        ref={callRef}
        className={cx('call glass glass--solid glass--xl', video && 'call--video', remotePortrait && 'call--remote-portrait', expanded && 'call--full')}
        style={!expanded && video && cardPos ? { top: 0, left: 0, bottom: 'auto', right: 'auto', transform: `translate3d(${cardPos.x}px, ${cardPos.y}px, 0)` } : undefined}
        onPointerDown={onCardDown}
        onPointerMove={onCardMove}
        onPointerUp={onCardEnd}
        onPointerCancel={onCardEnd}
        aria-label={`${video ? 'Video' : 'Voice'} call with ${partner.name}`}
      >
        {/* the remote element is always mounted so voice calls are audible too */}
        <video
          ref={setRemoteEl}
          className={cx('call__remote', !showRemoteVideo && 'is-hidden', expanded && zoomActive && 'is-zooming')}
          style={
            expanded && (zoom.scale !== 1 || zoom.x !== 0 || zoom.y !== 0)
              ? { transform: `translate3d(${zoom.x}px, ${zoom.y}px, 0) scale(${zoom.scale})` }
              : undefined
          }
          autoPlay
          playsInline
          onPointerDown={onRemoteDown}
          onPointerMove={onRemoteMove}
          onPointerUp={onRemoteEnd}
          onPointerCancel={onRemoteEnd}
          onWheel={onRemoteWheel}
          onLoadedMetadata={(e) => {
            const v = e.currentTarget;
            if (v.videoWidth && v.videoHeight) setRemotePortrait(v.videoHeight > v.videoWidth);
          }}
          onResize={(e) => {
            const v = e.currentTarget;
            if (v.videoWidth && v.videoHeight) setRemotePortrait(v.videoHeight > v.videoWidth);
          }}
        />

        {!showRemoteVideo ? (
          <div className="call__avatar">
            <Avatar name={partner.name} photo={partner.photo} size={video ? 88 : 40} />
          </div>
        ) : null}

        {expanded && video ? (
          <IconButton icon="minimize" label="Minimize video call" tone="glass" round className="call__min" onClick={minimize} />
        ) : null}

        {showLocalVideo ? (
          <div
            ref={localWrapRef}
            className={cx('call__local-wrap', expanded && 'is-draggable', dragPos && 'is-dragging')}
            style={pipStyle}
            onPointerDown={onPipDown}
            onPointerMove={onPipMove}
            onPointerUp={onPipEnd}
            onPointerCancel={onPipEnd}
          >
            <video
              ref={setLocalEl}
              className={cx('call__local', call.facing === 'environment' && 'is-rear', call.sharing && 'is-screen')}
              autoPlay
              playsInline
              muted
              aria-label={call.sharing ? 'Your shared screen' : 'Your camera'}
            />
          </div>
        ) : null}

        {call.reconnecting ? <p className="call__reconnecting" role="status">Reconnecting to {partner.name}…</p> : null}
        <div ref={barRef} className="call__bar">
          <div className="call__who">
            <span className="call__name truncate">{partner.name}</span>
            <span className="call__time" aria-live="off">
              {call.phase === 'connecting' ? 'Connecting…' : elapsed}
              {!call.remoteMedia.audio && live ? ' · muted' : ''}
            </span>
          </div>
          <div className="call__actions">
            <IconButton icon={call.micOn ? 'mic' : 'micOff'} label={call.micOn ? 'Mute microphone' : 'Unmute microphone'} tone="glass" round on={!call.micOn} onClick={call.toggleMic} aria-pressed={!call.micOn} />
            {call.mode === 'video' && !call.sharing ? (
              <IconButton icon={call.camOn ? 'video' : 'videoOff'} label={call.camOn ? 'Turn camera off' : 'Turn camera on'} tone="glass" round on={!call.camOn} onClick={call.toggleCam} aria-pressed={!call.camOn} />
            ) : null}
            {call.mode === 'video' && call.camOn && !call.sharing ? (
              <IconButton icon="flipCam" label="Switch camera" tone="glass" round onClick={() => void call.flipCam()} />
            ) : null}
            {live ? (
              <IconButton icon="screenShare" label={call.sharing ? 'Stop sharing screen' : 'Share screen'} tone="glass" round on={call.sharing} onClick={() => void call.toggleScreenShare()} aria-pressed={call.sharing} />
            ) : null}
            {video && !expanded ? <IconButton icon="expand" label="Enlarge video" tone="glass" round onClick={expand} /> : null}
            <IconButton icon="phoneOff" label="End call" tone="danger" round className="call__end" onClick={call.hangup} />
          </div>
        </div>
      </section>
      {leaveModal}
    </>
  );
}
