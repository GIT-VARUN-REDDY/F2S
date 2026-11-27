import { useId } from 'react';

/** The mark is two strands crossing: the product in one glyph. */
export function LogoMark({ size = 32 }: { size?: number }) {
  const id = useId();
  return (
    <svg width={size} height={size} viewBox="0 0 64 64" aria-hidden="true" focusable="false">
      <defs>
        <linearGradient id={`${id}a`} x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" stopColor="var(--tide)" />
          <stop offset="1" stopColor="var(--cross)" />
        </linearGradient>
        <linearGradient id={`${id}b`} x1="1" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="var(--ember)" />
          <stop offset="1" stopColor="var(--cross)" />
        </linearGradient>
      </defs>
      <path d="M6 44c13 0 11-24 26-24s13 24 26 24" fill="none" stroke={`url(#${id}a)`} strokeWidth="8" strokeLinecap="round" />
      <path d="M6 20c13 0 11 24 26 24s13-24 26-24" fill="none" stroke={`url(#${id}b)`} strokeWidth="8" strokeLinecap="round" opacity="0.94" />
    </svg>
  );
}

export function Logo({ size = 30 }: { size?: number }) {
  return (
    <span className="logo">
      <LogoMark size={size} />
      <span className="logo__text">
        <span className="logo__word">F2S</span>
        <span className="logo__sub">Find 2 Some</span>
      </span>
    </span>
  );
}
