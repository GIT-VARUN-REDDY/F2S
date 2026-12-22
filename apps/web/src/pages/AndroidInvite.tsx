import { useRef, useState, useSyncExternalStore } from 'react';
import { APK_URL } from '../lib/download';
import { useSeo } from '../lib/seo';
import '../styles/invite.css';

function subscribeToFragment(onChange: () => void) {
  window.addEventListener('hashchange', onChange);
  window.addEventListener('popstate', onChange);
  return () => {
    window.removeEventListener('hashchange', onChange);
    window.removeEventListener('popstate', onChange);
  };
}

function readInviteCode() {
  // Keep the code client-side. Never read it from search params, persist it,
  // or send it to a server, tracking service, or the download destination.
  const code = window.location.hash.slice(1);
  return code.length === 8 && /^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{8}$/.test(code) ? code : '';
}

export default function AndroidInvite() {
  const code = useSyncExternalStore(subscribeToFragment, readInviteCode, () => '');
  useSeo({
    title: 'Pairzee invitation',
    description: 'Download Pairzee for Android and join a private pair using the invite code you were sent.',
    path: '/invite',
    noindex: true,
  });

  return (
    <section className="android-invite" aria-labelledby="invite-title">
      <div className="android-invite__card glass glass--xl">
        <span className="android-invite__kicker">PAIRZEE · ANDROID</span>
        <h1 id="invite-title">{code ? 'You’re invited to Pairzee' : 'Download Pairzee for Android'}</h1>
        <p>{code
          ? 'Play, draw and hang out together in one private space.'
          : 'Find your pair, then play, draw and hang out together in one private space.'}</p>
        {code && <InviteCode key={code} code={code} />}
        <a href={APK_URL} target="_blank" rel="noopener noreferrer" className="btn btn--primary btn--lg btn--block">
          Download Android beta (.apk)
        </a>
        {code && <p className="android-invite__next">After installing, open <strong>Find your pair → Private invite</strong>, paste the code, then tap <strong>Send pair request</strong>.</p>}
      </div>
    </section>
  );
}

function InviteCode({ code }: { code: string }) {
  const input = useRef<HTMLInputElement>(null);
  const [status, setStatus] = useState('');

  async function copy() {
    try {
      await navigator.clipboard.writeText(code);
      setStatus('Invite code copied.');
    } catch {
      input.current?.focus();
      input.current?.select();
      setStatus('Automatic copy unavailable. Press and hold the code to copy it, or enter it manually.');
    }
  }

  return (
    <div className="android-invite__code">
      <label htmlFor="pairzee-invite-code">Your invite code</label>
      <div className="android-invite__copy">
        <input
          id="pairzee-invite-code"
          ref={input}
          value={code}
          readOnly
          inputMode="none"
          spellCheck={false}
          autoComplete="off"
          translate="no"
          onFocus={(event) => event.currentTarget.select()}
        />
        <button className="btn btn--glass" type="button" onClick={() => void copy()}>Copy code</button>
      </div>
      <p className="android-invite__status" role="status">{status}</p>
    </div>
  );
}
