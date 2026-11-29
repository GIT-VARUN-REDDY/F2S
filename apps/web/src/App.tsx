import { lazy, Suspense, useEffect, useRef, type ReactNode } from 'react';
import { Footer } from './components/Footer';
import { Navbar } from './components/Navbar';
import { CallOverlay } from './pair/CallOverlay';
import { ChatDock } from './pair/ChatDock';
import { EmojiLayer } from './pair/EmojiLayer';
import { cx } from './lib/format';
import { matchPath, Redirect, useLocation } from './lib/router';
import { useAuth } from './state/auth';
import { LiquidBackground } from './ui/LiquidBackground';
import { Spinner } from './ui/kit';
import Auth from './pages/Auth';
import Landing from './pages/Landing';
import NotFound from './pages/NotFound';
import Onboarding from './pages/Onboarding';

/* Heavy, signed-in screens load on demand so the landing page stays light. */
const loadDiscover = () => import('./pages/Discover');
const loadPairSpace = () => import('./pages/PairSpace');
const loadProfile = () => import('./pages/Profile');
const Discover = lazy(loadDiscover);
const PairSpace = lazy(loadPairSpace);
const Profile = lazy(loadProfile);
const Legal = lazy(() => import('./pages/Legal'));
const Admin = lazy(() => import('./pages/Admin'));

type Access = 'public' | 'guest' | 'onboarding' | 'member';

interface RouteDef {
  path: string;
  access: Access;
  footer?: boolean;
  render: (params: Record<string, string>) => ReactNode;
}

const ROUTES: RouteDef[] = [
  { path: '/', access: 'public', footer: true, render: () => <Landing /> },
  { path: '/signin', access: 'guest', render: () => <Auth mode="signin" /> },
  { path: '/signup', access: 'guest', render: () => <Auth mode="signup" /> },
  { path: '/onboarding', access: 'onboarding', render: () => <Onboarding /> },
  { path: '/discover', access: 'member', render: () => <Discover /> },
  { path: '/pair', access: 'member', render: () => <PairSpace /> },
  { path: '/profile', access: 'member', render: () => <Profile /> },
  { path: '/admin', access: 'member', render: () => <Admin /> },
  { path: '/safety', access: 'public', footer: true, render: () => <Legal page="safety" /> },
  { path: '/privacy', access: 'public', footer: true, render: () => <Legal page="privacy" /> },
  { path: '/terms', access: 'public', footer: true, render: () => <Legal page="terms" /> },
];

const Boot = () => (
  <div className="boot">
    <Spinner label="Loading F2S" />
  </div>
);

export default function App() {
  const { pathname, search } = useLocation();
  const { user, status } = useAuth();

  const route = ROUTES.find((r) => matchPath(r.path, pathname));
  const full = !!user?.onboarded;

  /* after client-side navigation, move focus to the new page so keyboard and screen-reader users follow along */
  const first = useRef(true);
  useEffect(() => {
    if (first.current) {
      first.current = false;
      return;
    }
    document.getElementById('main')?.focus({ preventScroll: true });
  }, [pathname]);

  useEffect(() => {
    const preload = () => {
      void loadDiscover();
      void loadPairSpace();
      void loadProfile();
    };
    const w = window as Window & { requestIdleCallback?: (cb: () => void, opts?: { timeout: number }) => number; cancelIdleCallback?: (id: number) => void };
    if (typeof w.requestIdleCallback === 'function') {
      const id = w.requestIdleCallback(preload, { timeout: 120 });
      return () => w.cancelIdleCallback?.(id);
    }
    const t = window.setTimeout(preload, 80);
    return () => window.clearTimeout(t);
  }, []);

  /* Enter native-feel fullscreen automatically (or on first gesture when browser policy blocks load-time fullscreen). */
  useEffect(() => {
    const root = document.documentElement;
    if (typeof root.requestFullscreen !== 'function') return;
    const isPwa =
      window.matchMedia('(display-mode: standalone), (display-mode: fullscreen)').matches ||
      (navigator as Navigator & { standalone?: boolean }).standalone === true;
    if (isPwa) return;

    let userExited = false;
    let enteredOnce = !!document.fullscreenElement;

    const enter = () => {
      if (userExited || document.fullscreenElement) return;
      void root.requestFullscreen({ navigationUI: 'hide' }).catch(() => undefined);
    };

    const onChange = () => {
      if (document.fullscreenElement) {
        enteredOnce = true;
      } else if (enteredOnce) {
        userExited = true;
        cleanup();
      }
    };

    const onGesture = () => {
      enter();
    };

    const cleanup = () => {
      window.removeEventListener('pointerdown', onGesture, true);
      window.removeEventListener('keydown', onGesture, true);
      document.removeEventListener('fullscreenchange', onChange);
    };

    enter();
    window.addEventListener('pointerdown', onGesture, { capture: true, passive: true });
    window.addEventListener('keydown', onGesture, { capture: true, passive: true });
    document.addEventListener('fullscreenchange', onChange);
    return cleanup;
  }, []);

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

  let body: ReactNode;
  if (!route) {
    body = <NotFound />;
  } else if (route.access === 'public') {
    body = route.render({});
  } else if (route.access === 'guest') {
    body = user ? <Redirect to={user.onboarded ? '/' : '/onboarding'} /> : route.render({});
  } else if (status === 'loading') {
    body = <Boot />;
  } else if (!user) {
    body = <Redirect to={`/signin?next=${encodeURIComponent(pathname + search)}`} />;
  } else if (route.access === 'onboarding') {
    body = user.onboarded ? <Redirect to="/profile" /> : route.render({});
  } else {
    body = user.onboarded ? route.render({}) : <Redirect to="/onboarding" />;
  }

  return (
    <div className={cx('app', full && 'has-tabbar')}>
      <LiquidBackground />
      <Navbar />
      <main className="main" id="main" tabIndex={-1}>
        <Suspense fallback={<Boot />}>{body}</Suspense>
      </main>
      {route?.footer ? <Footer /> : null}
      {full ? (
        <>
          <ChatDock />
          <CallOverlay />
          <EmojiLayer />
        </>
      ) : null}
    </div>
  );
}
