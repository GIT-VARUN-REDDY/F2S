import { RevealImage } from './RevealImage';
/** The F2S emblem. */
export function LogoMark({ size = 32 }: { size?: number }) {
  return <RevealImage className="logo__mark" src="/logo.png" alt="" width={size} height={size} style={{ width: 'auto', height: size }} />;
}

export function Logo({ size = 38 }: { size?: number }) {
  return (
    <span className="logo">
      <RevealImage className="logo__img" src="/logo.png" alt="F2S" style={{ height: size, width: 'auto' }} />
      <span className="logo__sub">Find2Some</span>
    </span>
  );
}
