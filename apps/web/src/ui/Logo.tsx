import { useTheme } from '../lib/theme';
import { RevealImage } from './RevealImage';

<<<<<<< Updated upstream
export function Logo({ size = 52 }: { size?: number }) {
  const [theme] = useTheme();
  return (
    <span className="logo">
      <RevealImage
        className="logo__img"
        src={theme === 'light' ? '/logo.png' : '/logo-dark.png'}
        alt="Find2Some"
        width={Math.round(size * 1.5)}
        height={size}
      />
=======
/** The mark is a heart in two halves — two people leaning in, one pair. */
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
      <path
        d="M31.2 19.5C29 12.5 24.5 9 19.5 9C12.5 9 6.5 15 6.5 23C6.5 33.5 17 45 32 55Z"
        fill={`url(#${id}a)`}
      />
      <path
        d="M32.8 19.5C35 12.5 39.5 9 44.5 9C51.5 9 57.5 15 57.5 23C57.5 33.5 47 45 32 55Z"
        fill={`url(#${id}b)`}
      />
    </svg>
  );
}

export function Logo({ size = 30 }: { size?: number }) {
  return (
    <span className="logo">
      <LogoMark size={size} />
      <span className="logo__text">
        <span className="logo__word">Pairzee</span>
        <span className="logo__sub">Find your pair</span>
      </span>
>>>>>>> Stashed changes
    </span>
  );
}
