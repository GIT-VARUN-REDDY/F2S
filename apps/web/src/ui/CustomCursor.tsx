import { useEffect, useRef } from 'react';

const INTERACTIVE_SELECTOR =
  'a[href], button:not(:disabled):not([aria-disabled="true"]), summary, [role="button"]:not([aria-disabled="true"]), [role="tab"], [role="menuitem"], .chip, .gamecard, label[for], input[type="checkbox"], input[type="radio"], input[type="range"]';
const TEXT_SELECTOR =
  'input:not([type="range"]):not([type="checkbox"]):not([type="radio"]):not([type="button"]):not([type="submit"]), textarea, [contenteditable="true"]';
const NATIVE_YIELD_SELECTOR = 'canvas, iframe, video, select';

/**
 * Zero-latency razor-sharp custom pointer cursor aligned 1:1 with the hardware
 * mouse coordinate, with instant zero-lag tip reticle & chromatic shift on hover.
 */
export function CustomCursor() {
  const wrapRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const fine = window.matchMedia('(hover: hover) and (pointer: fine)');
    const reduced = window.matchMedia('(prefers-reduced-motion: reduce)');
    if (!fine.matches || reduced.matches) return;

    const wrap = wrapRef.current;
    if (!wrap) return;

    const root = document.documentElement;
    let enabled = false;
    let visible = false;
    let lastMode = 'default';

    const setMode = (mode: 'default' | 'hover' | 'text' | 'hidden') => {
      if (mode !== lastMode) {
        lastMode = mode;
        wrap.dataset.mode = mode;
      }
    };

    const show = () => {
      if (!enabled) {
        enabled = true;
        root.classList.add('has-custom-cursor');
      }
      if (!visible) {
        visible = true;
        wrap.classList.add('is-visible');
      }
    };

    const hide = () => {
      visible = false;
      wrap.classList.remove('is-visible', 'is-down');
    };

    const onMove = (e: PointerEvent) => {
      if (e.pointerType && e.pointerType !== 'mouse') {
        if (enabled) {
          enabled = false;
          root.classList.remove('has-custom-cursor');
          hide();
        }
        return;
      }

      wrap.style.transform = `translate3d(${e.clientX}px, ${e.clientY}px, 0)`;
      show();

      const target = e.target as Element | null;
      if (!target || target.closest(NATIVE_YIELD_SELECTOR)) {
        setMode('hidden');
      } else if (target.closest(TEXT_SELECTOR)) {
        setMode('text');
      } else if (target.closest(INTERACTIVE_SELECTOR)) {
        setMode('hover');
      } else {
        setMode('default');
      }
    };

    const onDown = (e: PointerEvent) => {
      if (e.pointerType && e.pointerType !== 'mouse') return;
      wrap.classList.add('is-down');
    };

    const onUp = () => {
      wrap.classList.remove('is-down');
    };

    window.addEventListener('pointermove', onMove, { passive: true });
    window.addEventListener('pointerover', onMove, { passive: true });
    window.addEventListener('pointerdown', onDown, { passive: true });
    window.addEventListener('pointerup', onUp, { passive: true });
    document.addEventListener('mouseleave', hide);
    window.addEventListener('blur', hide);

    return () => {
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerover', onMove);
      window.removeEventListener('pointerdown', onDown);
      window.removeEventListener('pointerup', onUp);
      document.removeEventListener('mouseleave', hide);
      window.removeEventListener('blur', hide);
      root.classList.remove('has-custom-cursor');
    };
  }, []);

  return (
    <div ref={wrapRef} className="f2s-cursor" data-mode="default" aria-hidden="true">
      <div className="f2s-cursor__tipring" />
      <svg className="f2s-cursor__arrow" width="24" height="24" viewBox="0 0 24 24" fill="none">
        <defs>
          <linearGradient id="f2s-cur-fill" x1="2" y1="2" x2="18" y2="20" gradientUnits="userSpaceOnUse">
            <stop offset="0%" stopColor="currentColor" />
            <stop offset="100%" stopColor="currentColor" stopOpacity="0.9" />
          </linearGradient>
          <linearGradient id="f2s-cur-hover" x1="2" y1="2" x2="19" y2="19" gradientUnits="userSpaceOnUse">
            <stop offset="0%" stopColor="#46e3d2" />
            <stop offset="55%" stopColor="#9a86ff" />
            <stop offset="100%" stopColor="#ff7e95" />
          </linearGradient>
          <linearGradient id="f2s-cur-edge" x1="2" y1="2" x2="19" y2="18" gradientUnits="userSpaceOnUse">
            <stop offset="0%" stopColor="#46e3d2" />
            <stop offset="55%" stopColor="#9a86ff" />
            <stop offset="100%" stopColor="#ff7e95" />
          </linearGradient>
        </defs>
        <path
          d="M2 2 L19.5 9.8 L12.2 12.2 L9.2 19.8 Z"
          fill="none"
          stroke="rgba(6, 5, 18, 0.62)"
          strokeWidth="2.8"
          strokeLinejoin="miter"
          strokeMiterlimit="6"
        />
        <path
          className="f2s-cursor__shape"
          d="M2 2 L19.5 9.8 L12.2 12.2 L9.2 19.8 Z"
          fill="url(#f2s-cur-fill)"
          stroke="url(#f2s-cur-edge)"
          strokeWidth="1.3"
          strokeLinejoin="miter"
          strokeMiterlimit="6"
        />
        <path
          className="f2s-cursor__shape-hover"
          d="M2 2 L19.5 9.8 L12.2 12.2 L9.2 19.8 Z"
          fill="url(#f2s-cur-hover)"
          stroke="#ffffff"
          strokeWidth="1.25"
          strokeLinejoin="miter"
          strokeMiterlimit="6"
        />
      </svg>
      <div className="f2s-cursor__caret" />
    </div>
  );
}
