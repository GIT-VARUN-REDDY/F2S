import { Link } from '../lib/router';
import { Logo } from '../ui/Logo';

import { APK_URL } from '../lib/download';

export function Footer() {
  return (
    <footer className="footer">
      <div className="container">
        <div className="footer__grid">
          <div>
            <Logo />
            <p className="footer__about">Pairzee for Android gives two people one private space to play, draw, watch, chat and call.</p>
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
                  Android beta (.apk)
                </a>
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
