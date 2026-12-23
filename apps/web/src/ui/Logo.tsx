

import markUrl from '../assets/pairzee-mark.png';

/** Two Worlds: two people sharing one orbit. */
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
      <span className="logo__word" role="img" aria-label="Pairzee">
        <LogoMark size={size} />
        <span aria-hidden="true">Pairzee</span>
      </span>
      <span className="logo__sub">Find your pair</span>
    </span>
  );
}



