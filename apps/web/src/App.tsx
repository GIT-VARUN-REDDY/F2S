import { lazy, Suspense, useEffect, useRef } from 'react';
import { Footer } from './components/Footer';
import { Navbar } from './components/Navbar';
import { matchPath, useLocation } from './lib/router';
import { LiquidBackground } from './ui/LiquidBackground';
import { Spinner } from './ui/kit';
import Landing from './pages/Landing';
import NotFound from './pages/NotFound';

const AndroidInvite = lazy(() => import('./pages/AndroidInvite'));
const Legal = lazy(() => import('./pages/Legal'));
const ResetPassword = lazy(() => import('./pages/ResetPassword'));
const ANDROID_ONLY = ['/signin', '/signup', '/auth', '/onboarding', '/discover', '/pair', '/profile', '/admin'];

export default function App() {
  const { pathname } = useLocation();
  const first = useRef(true);
  useEffect(() => {
    if (first.current) {
      first.current = false;
      return;
    }
    document.getElementById('main')?.focus({ preventScroll: true });
  }, [pathname]);

  /* Live specular meniscus light tracking across 3D liquid glass cards & buttons. */
  useEffect(() => {
    if (window.matchMedia('(pointer: coarse), (prefers-reduced-motion: reduce)').matches) return;
    let raf = 0;
    let pending: { el: HTMLElement; x: number; y: number } | null = null;
    const flush = () => {
      raf = 0;
      if (!pending) return;
      const { el, x, y } = pending;
      pending = null;
      const rect = el.getBoundingClientRect();
      if (rect.width <= 0 || rect.height <= 0) return;
      el.style.setProperty('--gx', `${(((x - rect.left) / rect.width) * 100).toFixed(1)}%`);
      el.style.setProperty('--gy', `${(((y - rect.top) / rect.height) * 100).toFixed(1)}%`);
    };
    const onMove = (e: PointerEvent) => {
      if (e.pointerType && e.pointerType !== 'mouse' && e.pointerType !== 'pen') return;
      const target = e.target as HTMLElement | null;
      const glass = target?.closest<HTMLElement>('.glass, .btn--glass');
      if (!glass) return;
      pending = { el: glass, x: e.clientX, y: e.clientY };
      if (!raf) raf = window.requestAnimationFrame(flush);
    };
    window.addEventListener('pointermove', onMove, { passive: true });
    return () => {
      window.removeEventListener('pointermove', onMove);
      if (raf) window.cancelAnimationFrame(raf);
    };
  }, []);

  const legal = (['safety', 'privacy', 'terms'] as const).find((page) => matchPath(`/${page}`, pathname));
  const body = matchPath('/', pathname) ? <Landing />
    : legal ? <Legal page={legal} />
      : matchPath('/invite', pathname) ? <AndroidInvite />
        : matchPath('/reset-password', pathname) ? <ResetPassword />
          : <NotFound androidOnly={ANDROID_ONLY.some((path) => matchPath(`${path}/*`, pathname))} />;

  return (
    <div className="app">
      <LiquidBackground />
      <Navbar />
      <main className="main" id="main" tabIndex={-1}>
        <Suspense fallback={<div className="boot"><Spinner label="Loading Pairzee" /></div>}>
          <div className="route-scene" key={pathname}>{body}</div>
        </Suspense>
      </main>
      <Footer />
    </div>
  );
}
