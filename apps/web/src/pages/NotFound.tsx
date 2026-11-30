import { Link } from '../lib/router';
import { useSeo } from '../lib/seo';

export default function NotFound() {
  useSeo({ title: 'Page not found', noindex: true });
  return (
    <div className="lost">
      <div className="lost__card glass glass--xl">
        <div className="lost__code" aria-hidden>
          404
        </div>
        <h1 style={{ fontSize: 'var(--fs-2xl)' }}>This thread goes nowhere</h1>
        <p>The page you are looking for does not exist or has moved.</p>
        <Link to="/" className="btn btn--primary btn--lg">
          Back to Pairzee
        </Link>
      </div>
    </div>
  );
}
