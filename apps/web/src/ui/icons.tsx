import type { ReactNode } from 'react';

/** One consistent 24px, 1.8-stroke icon family so every screen speaks the same visual language. */
const PATHS = {
  home: <path d="M3 10.5 12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z" />,
  compass: (
    <>
      <circle cx="12" cy="12" r="9" />
      <path d="m15.5 8.5-2 5-5 2 2-5z" />
    </>
  ),
  link: (
    <>
      <path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1" />
      <path d="M14 10a4 4 0 0 0-5.7 0l-3 3A4 4 0 0 0 11 18.7l1-1" />
    </>
  ),
  unlink: (
    <>
      <path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1" />
      <path d="M14 10a4 4 0 0 0-5.7 0l-3 3A4 4 0 0 0 11 18.7l1-1" />
      <path d="M4 4l16 16" />
    </>
  ),
  user: (
    <>
      <circle cx="12" cy="8" r="4" />
      <path d="M4 21c0-4 3.6-7 8-7s8 3 8 7" />
    </>
  ),
  userPlus: (
    <>
      <circle cx="10" cy="8" r="4" />
      <path d="M2.5 21c0-4 3.4-7 7.5-7 1.6 0 3 .4 4.200 1.200M19 14v6M16 17h6" />
    </>
  ),
  bell: (
    <>
      <path d="M6 9a6 6 0 1 1 12 0c0 6 2 7.500 2 7.500H4S6 15 6 9z" />
      <path d="M10 20a2 2 0 0 0 4 0" />
    </>
  ),
  bellOff: (
    <>
      <path d="M8.700 4.200A6 6 0 0 1 18 9c0 2 .3 3.500.7 4.600M6 9c0 6-2 7.500-2 7.500h11" />
      <path d="M10 20a2 2 0 0 0 4 0M3 3l18 18" />
    </>
  ),
  moon: <path d="M20 14.500A8.500 8.500 0 0 1 9.500 4 8.500 8.500 0 1 0 20 14.500z" />,
  sun: (
    <>
      <circle cx="12" cy="12" r="4" />
      <path d="M12 2v2M12 20v2M4.900 4.900l1.400 1.400M17.700 17.700l1.400 1.400M2 12h2M20 12h2M4.900 19.100l1.400-1.400M17.700 6.300l1.400-1.400" />
    </>
  ),
  menu: <path d="M4 7h16M4 12h16M4 17h16" />,
  x: <path d="M6 6l12 12M18 6 6 18" />,
  check: <path d="m5 12.500 4.500 4.500L19 7.500" />,
  plus: <path d="M12 5v14M5 12h14" />,
  send: <path d="M21 3 10 14M21 3l-7 18-4-7-7-4z" />,
  reply: <path d="M9 17 4 12l5-5M4 12h11a4 4 0 0 1 4 4v2" />,
  image: (
    <>
      <rect x="3" y="4" width="18" height="16" rx="3" />
      <circle cx="9" cy="10" r="1.800" />
      <path d="m21 16-5-5-8 8" />
    </>
  ),
  camera: (
    <>
      <path d="M4 8h3l1.500-2.500h7L17 8h3a1 1 0 0 1 1 1v9a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V9a1 1 0 0 1 1-1z" />
      <circle cx="12" cy="13" r="3.500" />
    </>
  ),
  mic: (
    <>
      <rect x="9" y="3" width="6" height="11" rx="3" />
      <path d="M5 11a7 7 0 0 0 14 0M12 18v3" />
    </>
  ),
  micOff: (
    <>
      <path d="M15 9.300V6a3 3 0 0 0-5.900-.8M9 9v2a3 3 0 0 0 4.500 2.600M5 11a7 7 0 0 0 11.300 5.500M19 11a7 7 0 0 1-.6 2.800M12 18v3" />
      <path d="M3 3l18 18" />
    </>
  ),
  phone: <path d="M5 4h4l2 5-2.500 1.500a11 11 0 0 0 5 5L15 13l5 2v4a2 2 0 0 1-2 2A16 16 0 0 1 3 6a2 2 0 0 1 2-2z" />,
  phoneOff: <path d="M3 15c5-4 13-4 18 0l-1.500 3-4-1.500V14a11 11 0 0 0-7 0v2.500L4.500 18z" />,
  video: (
    <>
      <rect x="3" y="6" width="13" height="12" rx="3" />
      <path d="m16 10 5-3v10l-5-3z" />
    </>
  ),
  videoOff: (
    <>
      <path d="M16 11V9a3 3 0 0 0-3-3H6M3 8v7a3 3 0 0 0 3 3h7a3 3 0 0 0 2.800-2M16 10l5-3v10l-3.500-2.100" />
      <path d="M3 3l18 18" />
    </>
  ),
  flipCam: (
    <>
      <path d="M4 8h3l1.500-2.500h7L17 8h3a1 1 0 0 1 1 1v9a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V9a1 1 0 0 1 1-1z" />
      <path d="M9 13a3 3 0 0 1 5.2-2l.8.8M15 13a3 3 0 0 1-5.2 2l-.8-.8" />
      <path d="M15 9.8v2h-2M9 16.2v-2h2" />
    </>
  ),
  heart: <path d="M12 20s-8-4.700-8-10.500A4.500 4.500 0 0 1 12 7a4.500 4.500 0 0 1 8 2.500C20 15.300 12 20 12 20z" />,
  wave: (
    <path d="M8 12V6.500a1.500 1.500 0 0 1 3 0V11M11 11V4.500a1.500 1.500 0 0 1 3 0V11M14 11V6.500a1.500 1.500 0 0 1 3 0V14a7 7 0 0 1-7 7h-1a6 6 0 0 1-5-3l-2-3.500a1.500 1.500 0 0 1 2.400-1.800L8 15" />
  ),
  undo: <path d="M9 14 4 9l5-5M4 9h10a6 6 0 0 1 0 12h-3" />,
  sliders: (
    <>
      <path d="M4 6h8M18 6h2M4 12h2M12 12h8M4 18h10M20 18h0" />
      <circle cx="15" cy="6" r="2" />
      <circle cx="9" cy="12" r="2" />
      <circle cx="17" cy="18" r="2" />
    </>
  ),
  pin: (
    <>
      <path d="M12 21s7-6 7-11a7 7 0 1 0-14 0c0 5 7 11 7 11z" />
      <circle cx="12" cy="10" r="2.500" />
    </>
  ),
  shield: (
    <>
      <path d="M12 3 5 6v6c0 4.500 3 7.500 7 9 4-1.500 7-4.500 7-9V6z" />
      <path d="m9 12 2 2 4-4" />
    </>
  ),
  flag: <path d="M5 21V4M5 4h11l-2 4 2 4H5" />,
  ban: (
    <>
      <circle cx="12" cy="12" r="9" />
      <path d="m5.600 5.600 12.800 12.800" />
    </>
  ),
  logout: <path d="M9 4H5a1 1 0 0 0-1 1v14a1 1 0 0 0 1 1h4M16 8l4 4-4 4M20 12H9" />,
  settings: (
    <>
      <circle cx="12" cy="12" r="3" />
      <path d="M19.400 13a7.500 7.500 0 0 0 0-2l2-1.500-2-3.400-2.300.9a7.500 7.500 0 0 0-1.700-1L15 3.500h-4L10.600 6a7.500 7.500 0 0 0-1.700 1l-2.300-.9-2 3.400 2 1.500a7.500 7.500 0 0 0 0 2l-2 1.500 2 3.400 2.300-.9a7.500 7.500 0 0 0 1.700 1l.4 2.500h4l.4-2.500a7.500 7.500 0 0 0 1.700-1l2.300.9 2-3.400z" />
    </>
  ),
  globe: (
    <>
      <circle cx="12" cy="12" r="9" />
      <path d="M3 12h18M12 3c3 3 3 15 0 18M12 3c-3 3-3 15 0 18" />
    </>
  ),
  gamepad: (
    <>
      <rect x="2.500" y="7" width="19" height="11" rx="5" />
      <path d="M7 10.500v4M5 12.500h4" />
      <circle cx="15.500" cy="11.500" r=".9" />
      <circle cx="18" cy="14" r=".9" />
    </>
  ),
  pencil: <path d="m4 20 1-4L16.500 4.500a2.100 2.100 0 0 1 3 3L8 19zM14.500 6.500l3 3" />,
  eraser: <path d="m7 21-4-4a1.500 1.500 0 0 1 0-2L14 4a2 2 0 0 1 3 0l3 3a2 2 0 0 1 0 3L11 19M7 21h13M9 11l6 6" />,
  bucket: (
    <>
      <path d="m19 11-8-8-8.6 8.6a2 2 0 0 0 0 2.8l5.2 5.2c.8.8 2 .8 2.8 0L19 11Z" />
      <path d="m5 2 5 5M2 13h15" />
      <path d="M22 20a2 2 0 1 1-4 0c0-1.6 1.7-2.4 2-4 .3 1.6 2 2.4 2 4Z" />
    </>
  ),
  play: <path d="M7 4.500v15l13-7.500z" fill="currentColor" />,
  pause: (
    <>
      <rect x="6" y="5" width="4" height="14" rx="1" fill="currentColor" />
      <rect x="14" y="5" width="4" height="14" rx="1" fill="currentColor" />
    </>
  ),
  stop: <rect x="6" y="6" width="12" height="12" rx="2.500" fill="currentColor" />,
  eye: (
    <>
      <path d="M2 12s3.600-7 10-7 10 7 10 7-3.600 7-10 7S2 12 2 12z" />
      <circle cx="12" cy="12" r="3" />
    </>
  ),
  eyeOff: <path d="M3 3l18 18M10.600 5.100A9.800 9.800 0 0 1 12 5c6.400 0 10 7 10 7a17 17 0 0 1-3.200 4M6.600 6.700A16 16 0 0 0 2 12s3.600 7 10 7a9.800 9.800 0 0 0 4.200-.9M9.900 9.900a3 3 0 0 0 4.200 4.200" />,
  copy: (
    <>
      <rect x="8" y="8" width="12" height="12" rx="2.500" />
      <path d="M16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2" />
    </>
  ),
  share: (
    <>
      <circle cx="6" cy="12" r="2.500" />
      <circle cx="18" cy="6" r="2.500" />
      <circle cx="18" cy="18" r="2.500" />
      <path d="m8.200 10.800 7.600-3.600M8.200 13.200l7.600 3.600" />
    </>
  ),
  chevronLeft: <path d="m15 5-7 7 7 7" />,
  chevronRight: <path d="m9 5 7 7-7 7" />,
  chevronDown: <path d="m5 9 7 7 7-7" />,
  chevronUp: <path d="m5 15 7-7 7 7" />,
  arrowLeft: <path d="M19 12H5M11 6l-6 6 6 6" />,
  arrowRight: <path d="M5 12h14M13 6l6 6-6 6" />,
  search: (
    <>
      <circle cx="11" cy="11" r="6.500" />
      <path d="m16 16 4.500 4.500" />
    </>
  ),
  sparkles: (
    <>
      <path d="M12 3l1.800 5.200L19 10l-5.200 1.800L12 17l-1.800-5.200L5 10l5.200-1.800z" />
      <path d="M19 16l.8 2.200L22 19l-2.200.8L19 22l-.8-2.200L16 19l2.200-.8z" />
    </>
  ),
  clock: (
    <>
      <circle cx="12" cy="12" r="9" />
      <path d="M12 7v5l3 2" />
    </>
  ),
  lock: (
    <>
      <rect x="5" y="11" width="14" height="10" rx="2.500" />
      <path d="M8 11V8a4 4 0 0 1 8 0v3" />
    </>
  ),
  keyboard: (
    <>
      <rect x="2.500" y="6" width="19" height="12" rx="3" />
      <path d="M7 10h.01M11 10h.01M15 10h.01M18 10h.01M7 14h10" />
    </>
  ),
  refresh: <path d="M20 11a8 8 0 0 0-14.500-3.500M4 5v4h4M4 13a8 8 0 0 0 14.500 3.500M20 19v-4h-4" />,
  trash: <path d="M4 7h16M10 11v6M14 11v6M6 7l1 13h10l1-13M9 7V4h6v3" />,
  smile: (
    <>
      <circle cx="12" cy="12" r="9" />
      <path d="M8.500 14a4 4 0 0 0 7 0M9 9.500h.01M15 9.500h.01" />
    </>
  ),
  info: (
    <>
      <circle cx="12" cy="12" r="9" />
      <path d="M12 11v5M12 8h.01" />
    </>
  ),
  chat: <path d="M4 5h16a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1h-8l-5 4v-4H4a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1z" />,
  more: (
    <>
      <circle cx="5" cy="12" r="1.200" fill="currentColor" />
      <circle cx="12" cy="12" r="1.200" fill="currentColor" />
      <circle cx="19" cy="12" r="1.200" fill="currentColor" />
    </>
  ),
  badge: (
    <>
      <path
        d="M12 2.500l2.300 1.700 2.800-.2 1 2.700 2.400 1.500-.9 2.700.9 2.700-2.400 1.500-1 2.700-2.800-.2L12 21.500l-2.300-1.700-2.800.2-1-2.700-2.400-1.500.9-2.700-.9-2.700 2.400-1.500 1-2.700 2.800.2z"
        fill="currentColor"
        stroke="none"
      />
      <path d="m8.500 12 2.500 2.500 4.500-5" stroke="var(--bg)" strokeWidth="2" />
    </>
  ),
  expand: <path d="M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5" />,
  minimize: <path d="M9 4v5H4M15 4v5h5M9 20v-5H4M15 20v-5h5" />,
  screenShare: (
    <>
      <rect x="2.5" y="4" width="19" height="13" rx="2.5" />
      <path d="M8 20h8M12 17v3M12 8v5M9.5 10.5 12 8l2.5 2.5" />
    </>
  ),
  swap: <path d="M7 4 3 8l4 4M3 8h14M17 20l4-4-4-4M21 16H7" />,
  trophy: <path d="M8 4h8v5a4 4 0 0 1-8 0zM8 6H4v1a4 4 0 0 0 4 4M16 6h4v1a4 4 0 0 1-4 4M12 13v4M8 21h8M10 17h4" />,
  external: <path d="M14 4h6v6M20 4l-9 9M18 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h5" />,
  upload: <path d="M12 16V4M7 9l5-5 5 5M4 17v2a1 1 0 0 0 1 1h14a1 1 0 0 0 1-1v-2" />,
  download: <path d="M12 4v12m-5-5 5 5 5-5M4 17v2a1 1 0 0 0 1 1h14a1 1 0 0 0 1-1v-2" />,
  mail: (
    <>
      <rect x="3" y="5" width="18" height="14" rx="3" />
      <path d="m4 8 8 6 8-6" />
    </>
  ),
  cursor: <path d="M5 3l14 7-6 2-2 6z" />,
  userCheck: (
    <>
      <circle cx="10" cy="8" r="4" />
      <path d="M2.500 21c0-4 3.400-7 7.500-7M15 18l2.500 2.500L22 15" />
    </>
  ),
} satisfies Record<string, ReactNode>;

export type IconName = keyof typeof PATHS;

export function Icon({ name, size, title, className }: { name: IconName; size?: number; title?: string; className?: string }) {
  const dim = size ?? undefined;
  return (
    <svg
      viewBox="0 0 24 24"
      width={dim ?? '1em'}
      height={dim ?? '1em'}
      fill="none"
      stroke="currentColor"
      strokeWidth="1.8"
      strokeLinecap="round"
      strokeLinejoin="round"
      role={title ? 'img' : undefined}
      aria-hidden={title ? undefined : true}
      className={className}
      focusable="false"
    >
      {title ? <title>{title}</title> : null}
      {PATHS[name]}
    </svg>
  );
}
