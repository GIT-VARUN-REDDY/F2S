import { useTheme } from '../lib/theme';
import { RevealImage } from './RevealImage';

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
    </span>
  );
}
