import { APK_URL } from '../lib/download';
import { Link } from '../lib/router';
import { useTheme } from '../lib/theme';
import { IconButton } from '../ui/kit';
import { Logo } from '../ui/Logo';

export function ThemeToggle() {
  const [theme, toggle] = useTheme();
  return <IconButton icon={theme === 'dark' ? 'sun' : 'moon'} label={theme === 'dark' ? 'Switch to light theme' : 'Switch to dark theme'} onClick={toggle} />;
}

export function Navbar() {
  return (
    <header className="nav">
      <div className="nav__inner glass glass--md">
        <Link to="/" className="nav__brand" aria-label="Pairzee home"><Logo /></Link>
        <nav className="nav__links" aria-label="Main">
          <Link to="/#features" className="nav__link">Features</Link>
          <Link to="/#how" className="nav__link">How it works</Link>
          <Link to="/#faq" className="nav__link">FAQ</Link>
        </nav>
        <span className="nav__spacer" />
        <div className="nav__actions">
          <ThemeToggle />
          <a href={APK_URL} target="_blank" rel="noopener noreferrer" className="btn btn--primary btn--sm">Android beta</a>
        </div>
      </div>
    </header>
  );
}
