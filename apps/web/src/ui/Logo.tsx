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
      <LogoMark size={size} />
      <span className="logo__text">
        <span className="logo__word">Pairzee</span>
        <span className="logo__sub">Find your pair</span>
      </span>
    </span>
  );
}
