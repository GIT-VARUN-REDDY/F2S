import { useLayoutEffect, useRef } from 'react';
import { useAuth } from '../state/auth';
import { useLive } from '../state/live';
import { useToast } from '../state/toast';
import { cx } from '../lib/format';
import { Link, navigate, useLocation } from '../lib/router';
import { useTheme } from '../lib/theme';
import { Avatar, Badge, Button, IconButton, Menu, MenuItem, MenuSep } from '../ui/kit';
import { Icon, type IconName } from '../ui/icons';
import { Logo } from '../ui/Logo';
import { NotificationBell } from './NotificationBell';

interface NavItem {
  to: string;
  label: string;
  icon: IconName;
  /** Shows a live dot (you're paired). */
  live?: boolean;
}

const isActive = (path: string, to: string) => (to === '/' ? path === '/' : path === to || path.startsWith(`${to}/`));

function useActivePill(pathname: string, enabled: boolean) {
  const nav = useRef<HTMLElement>(null);
  const [theme] = useTheme();

  useLayoutEffect(() => {
    const root = nav.current;
    const pill = root?.querySelector<HTMLElement>('.nav__active-pill');
    const active = root?.querySelector<HTMLElement>('[aria-current="page"]');
    if (!root || !pill) return;

    if (!enabled || theme !== 'light' || !active) {
      delete root.dataset.pillReady;
      return;
    }

    const move = () => {
      if (!active.offsetWidth) {
        delete root.dataset.pillReady;
        return;
      }

      const left = `${active.offsetLeft}px`;
      if (root.dataset.pillReady && pill.style.left !== left &&
        !window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
        pill.animate(
          [{ scale: '1 1' }, { scale: '1.12 0.88', offset: 0.35 }, { scale: '1 1' }],
          { duration: 440, easing: 'ease-out' },
        );
      }

      Object.assign(pill.style, {
        left,
        top: `${active.offsetTop}px`,
        width: `${active.offsetWidth}px`,
        height: `${active.offsetHeight}px`,
      });
      root.dataset.pillReady = 'true';
    };

    move();
    const observer = new ResizeObserver(move);
    observer.observe(root);
    root.querySelectorAll('a').forEach(link => observer.observe(link));
    return () => observer.disconnect();
  }, [pathname, enabled, theme]);

  return nav;
}

export function ThemeToggle() {
  const [theme, toggle] = useTheme();
  return <IconButton icon={theme === 'dark' ? 'sun' : 'moon'} label={theme === 'dark' ? 'Switch to light theme' : 'Switch to dark theme'} onClick={toggle} />;
}

export function Navbar() {
  const { user, logout } = useAuth();
  const { pair, setDnd } = useLive();
  const toast = useToast();
  const { pathname } = useLocation();

  const full = !!user?.onboarded;
  const navRef = useActivePill(pathname, full);
  const items: NavItem[] = full
    ? [
      { to: '/', label: 'Home', icon: 'home' },
      { to: '/discover', label: 'Find Pair', icon: 'compass' },
      { to: '/pair', label: 'Pair Space', icon: 'link', live: !!pair },
    ]
    : [];

  return (
    <>
      <header className="nav">
        <div className="nav__inner glass glass--md">
          <Link to="/" className="nav__brand" aria-label="Pairzee home">
            <Logo />
          </Link>

          <nav ref={navRef} className="nav__links" aria-label="Main">
            {full ? <span className="nav__active-pill" aria-hidden="true" /> : null}
            {full ? (
              items.map((it) => (
                <Link key={it.to} to={it.to} className={cx('nav__link', isActive(pathname, it.to) && 'is-active')} aria-current={isActive(pathname, it.to) ? 'page' : undefined}>
                  {it.label}
                  {it.live ? <span className="dot" title="You're paired" /> : null}
                </Link>
              ))
            ) : user ? null : (
              <>
                <Link to="/#features" className="nav__link">
                  Features
                </Link>
                <Link to="/#how" className="nav__link">
                  How it works
                </Link>
                <Link to="/#faq" className="nav__link">
                  FAQ
                </Link>
              </>
            )}
          </nav>

          <span className="nav__spacer" />

          <div className="nav__actions">
            <ThemeToggle />
            {user ? (
              <>
                {full ? <NotificationBell /> : null}
                <Menu
                  label="Account"
                  trigger={({ toggle, props }) => (
                    <button type="button" className="nav__user" onClick={toggle} aria-label={`Account menu for ${user.name}`} {...props}>
                      <Avatar name={user.name} photo={user.photos[0]} size={36} />
                    </button>
                  )}
                >
                  <MenuItem icon="user" onClick={() => navigate('/profile')}>
                    Profile
                  </MenuItem>
                  <MenuItem icon="settings" onClick={() => navigate('/profile?tab=settings')}>
                    Settings
                  </MenuItem>
                  <MenuItem
                    icon="moon"
                    onClick={() =>
                      setDnd(!user.settings.dnd)
                        .then(() => toast.show(user.settings.dnd ? 'Do Not Disturb is off.' : "Do Not Disturb is on. We'll keep things quiet."))
                        .catch((e: Error) => toast.error(e.message))
                    }
                  >
                    {user.settings.dnd ? 'Turn off Do Not Disturb' : 'Do Not Disturb'}
                  </MenuItem>
                  <MenuItem icon="shield" onClick={() => navigate('/safety')}>
                    Safety
                  </MenuItem>
                  {user.role === 'admin' ? (
                    <MenuItem icon="badge" onClick={() => navigate('/admin')}>
                      Moderator
                    </MenuItem>
                  ) : null}
                  <MenuSep />
                  <MenuItem
                    icon="logout"
                    onClick={() =>
                      void logout().then(() => {
                        navigate('/', { replace: true });
                      })
                    }
                  >
                    Sign out
                  </MenuItem>
                </Menu>
              </>
            ) : (
              <>
                <Button size="sm" variant="ghost" className="nav__signin" onClick={() => navigate('/signin')}>
                  Sign in
                </Button>
                <Button size="sm" variant="primary" onClick={() => navigate('/signup')}>
                  Get started
                </Button>
              </>
            )}
          </div>
        </div>
      </header>

      {full ? <TabBar items={items} pathname={pathname} /> : null}
    </>
  );
}

function TabBar({ items, pathname }: { items: NavItem[]; pathname: string }) {
  const { incoming } = useLive();
  const navRef = useActivePill(pathname, true);
  const all: NavItem[] = [...items, { to: '/profile', label: 'Profile', icon: 'user' }];
  return (
    <nav ref={navRef} className="tabbar glass glass--md" aria-label="Primary">
      <span className="nav__active-pill" aria-hidden="true" />
      {all.map((it) => (
        <Link key={it.to} to={it.to} className={cx('tabbar__item', isActive(pathname, it.to) && 'is-active')} aria-current={isActive(pathname, it.to) ? 'page' : undefined}>
          <Icon name={it.icon} />
          {it.label}
          {it.to === '/discover' && incoming.length ? <Badge count={incoming.length} /> : null}
          {it.live ? <span className="presence is-online" style={{ position: 'absolute', top: 8, left: 'calc(50% + 8px)' }} aria-hidden /> : null}
        </Link>
      ))}
    </nav>
  );
}



