import { useEffect, useRef } from 'react';

const INTERACTIVE_SELECTOR =
  'a, button, summary, [role="button"], [role="tab"], .chip, .gamecard, label[for]';
const TEXT_SELECTOR =
  'input:not([type="range"]):not([type="checkbox"]):not([type="radio"]), textarea, [contenteditable="true"]';
const NATIVE_YIELD_SELECTOR = 'canvas, iframe, video, select';

/**
 * Zero-latency razor-sharp custom pointer cursor aligned 1:1 with the hardware
 * mouse event coordinate, with crisp context morphing for clickables and text.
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

      // Direct 1:1 GPU transform on the event tick — zero rAF queueing or trailing lag.
      wrap.style.transform = `translate3d(${e.clientX}px, ${e.clientY}px, 0)`;
      show();

      const target = e.target as HTMLElement | null;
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
    <div ref={wrapRef} className="pairzee-cursor" data-mode="default" aria-hidden="true">
      <svg className="pairzee-cursor__arrow" width="24" height="24" viewBox="0 0 24 24" fill="none">
        <defs>
          <linearGradient id="pairzee-cur-fill" x1="2" y1="2" x2="18" y2="20" gradientUnits="userSpaceOnUse">
            <stop offset="0%" stopColor="currentColor" />
            <stop offset="100%" stopColor="currentColor" stopOpacity="0.88" />
          </linearGradient>
          <linearGradient id="pairzee-cur-edge" x1="2" y1="2" x2="19" y2="18" gradientUnits="userSpaceOnUse">
            <stop offset="0%" stopColor="#46e3d2" />
            <stop offset="55%" stopColor="#9a86ff" />
            <stop offset="100%" stopColor="#ff7e95" />
          </linearGradient>
        </defs>
        <path
          d="M2 2 L19.5 9.8 L12.2 12.2 L9.2 19.8 Z"
          fill="none"
          stroke="rgba(6, 5, 18, 0.55)"
          strokeWidth="2.8"
          strokeLinejoin="miter"
          strokeMiterlimit="6"
        />
        <path
          className="pairzee-cursor__shape"
          d="M2 2 L19.5 9.8 L12.2 12.2 L9.2 19.8 Z"
          fill="url(#pairzee-cur-fill)"
          stroke="url(#pairzee-cur-edge)"
          strokeWidth="1.3"
          strokeLinejoin="miter"
          strokeMiterlimit="6"
        />
      </svg>
      <div className="pairzee-cursor__caret" />
    </div>
  );
}
