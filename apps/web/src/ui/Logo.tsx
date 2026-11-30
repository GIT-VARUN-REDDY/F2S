

import markUrl from '../assets/pairzee-mark.png';

/** The mark: a folded ribbon "P" with a heart knocked out of its bowl — the pair, inside the name. */
export function LogoMark({ size = 32 }: { size?: number }) {
  return (
    <img
      className="logo__mark"
      src={markUrl}
      width={size}
      height={size}
      alt=""
      aria-hidden="true"
      decoding="async"
    />
  );
}

export function Logo({ size = 26 }: { size?: number }) {
  return (
    <span className="logo">
      <span
        className="logo__word"
        role="img"
        aria-label="Pairzee"
        style={{ display: 'inline-flex', alignItems: 'baseline', justifyContent: 'center' }}
      >
        <span style={{ display: 'inline-block', lineHeight: 0, marginInlineEnd: -3 }}>
          <LogoMark size={size} />
        </span>
        <span aria-hidden="true">airzee</span>
      </span>
      <span className="logo__sub">Find your pair</span>
    </span>
  );
}



