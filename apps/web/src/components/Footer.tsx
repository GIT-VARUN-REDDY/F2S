import { Link } from '../lib/router';
import { Logo } from '../ui/Logo';

const APK_URL =
  import.meta.env.VITE_APK_URL || 'https://github.com/GIT-VARUN-REDDY/pairzee-app/releases/download/pairzee/pairzee.apk';

export function Footer() {
  return (
    <footer className="footer">
      <div className="container">
        <div className="footer__grid">
          <div>
            <Logo />
            <p className="footer__about">Pairzee connects two real people, then gives them one private space to play, browse, draw, watch, chat and call.</p>
          </div>
          <nav aria-label="Product">
            <h2 className="footer__title">Product</h2>
            <ul className="footer__list">
              <li>
                <Link to="/#features">Features</Link>
              </li>
              <li>
                <Link to="/#how">How it works</Link>
              </li>
              <li>
                <Link to="/#faq">FAQ</Link>
              </li>
              <li>
                <a href={APK_URL} target="_blank" rel="noopener noreferrer">
                  Android App (.apk)
                </a>
              </li>
            </ul>
          </nav>
          <nav aria-label="Account">
            <h2 className="footer__title">Account</h2>
            <ul className="footer__list">
              <li>
                <Link to="/signin">Sign in</Link>
              </li>
              <li>
                <Link to="/signup">Create an account</Link>
              </li>
            </ul>
          </nav>
          <nav aria-label="Legal">
            <h2 className="footer__title">Trust</h2>
            <ul className="footer__list">
              <li>
                <Link to="/safety">Safety</Link>
              </li>
              <li>
                <Link to="/privacy">Privacy</Link>
              </li>
              <li>
                <Link to="/terms">Terms</Link>
              </li>
            </ul>
          </nav>
        </div>
        <div className="footer__legal">
          <span>© {new Date().getFullYear()} Pairzee. You must be 18 or older to use Pairzee.</span>
          <span>Made for two.</span>
        </div>
      </div>
    </footer>
  );
}
