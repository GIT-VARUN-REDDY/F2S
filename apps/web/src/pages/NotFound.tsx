import { APK_URL } from '../lib/download';
import { Link } from '../lib/router';
import { useSeo } from '../lib/seo';

export default function NotFound({ androidOnly = false }: { androidOnly?: boolean }) {
  useSeo({ title: androidOnly ? 'Continue on Android' : 'Page not found', noindex: true });
  return (
    <div className="lost">
      <div className="lost__card glass glass--xl">
        {!androidOnly && <div className="lost__code" aria-hidden>404</div>}
        <h1 style={{ fontSize: 'var(--fs-2xl)' }}>{androidOnly ? 'Pairzee is now Android only' : 'This thread goes nowhere'}</h1>
        <p>{androidOnly ? 'Sign in, verify your email with the code from your inbox, or use your existing account in the Android app.' : 'The page you are looking for does not exist or has moved.'}</p>
        {androidOnly
          ? <a href={APK_URL} target="_blank" rel="noopener noreferrer" className="btn btn--primary btn--lg">Download Android beta (.apk)</a>
          : <Link to="/" className="btn btn--primary btn--lg">Back to Pairzee</Link>}
      </div>
    </div>
  );
}
