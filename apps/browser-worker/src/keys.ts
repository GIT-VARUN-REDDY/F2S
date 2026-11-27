const ALIASES: Record<string, string> = {
  ' ': 'Space',
  Spacebar: 'Space',
  Esc: 'Escape',
  Del: 'Delete',
  Left: 'ArrowLeft',
  Right: 'ArrowRight',
  Up: 'ArrowUp',
  Down: 'ArrowDown',
  OS: 'Meta',
};

const NAMED = new Set([
  'Enter',
  'Tab',
  'Backspace',
  'Delete',
  'Escape',
  'Space',
  'ArrowUp',
  'ArrowDown',
  'ArrowLeft',
  'ArrowRight',
  'Home',
  'End',
  'PageUp',
  'PageDown',
  'Insert',
  'Shift',
  'Control',
  'Alt',
  'Meta',
  'CapsLock',
  ...Array.from({ length: 12 }, (_, i) => `F${i + 1}`),
]);

/**
 * Maps a DOM `KeyboardEvent.key` to a key name the automation layer accepts.
 * Returns null for anything we don't want to forward (media keys, "Dead", "Unidentified", junk).
 */
export function normalizeKey(key: unknown): string | null {
  if (typeof key !== 'string' || key.length === 0 || key.length > 12) return null;
  const aliased = ALIASES[key] ?? key;
  if (NAMED.has(aliased)) return aliased;
  // A single printable character (one code point, so emoji survive).
  if ([...aliased].length === 1) return aliased;
  return null;
}
