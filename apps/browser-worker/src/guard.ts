import dns from 'node:dns/promises';
import net from 'node:net';

/**
 * The worker runs Chromium inside our infrastructure, so every address a person can reach through it
 * is an address *we* can reach. This module is the SSRF boundary: only public http(s) destinations pass.
 * Defence in depth: also deny egress to private ranges and cloud metadata at the network layer (see README).
 */

export function isPrivateIp(ip: string): boolean {
  if (net.isIPv4(ip)) {
    const [a = 0, b = 0, c = 0] = ip.split('.').map(Number);
    return (
      a === 0 || // "this" network
      a === 10 ||
      a === 127 || // loopback
      (a === 100 && b >= 64 && b <= 127) || // carrier-grade NAT
      (a === 169 && b === 254) || // link-local, incl. cloud metadata 169.254.169.254
      (a === 172 && b >= 16 && b <= 31) ||
      (a === 192 && b === 168) ||
      (a === 192 && b === 0 && c === 0) || // IETF protocol assignments
      (a === 198 && (b === 18 || b === 19)) || // benchmarking
      a >= 224 // multicast, reserved, broadcast
    );
  }
  if (net.isIPv6(ip)) {
    const l = ip.toLowerCase();
    if (l === '::' || l === '::1') return true;
    if (/^fe[89ab]/.test(l)) return true; // fe80::/10 link-local
    if (/^f[cd]/.test(l)) return true; // fc00::/7 unique local
    const dotted = l.match(/^::ffff:(\d+\.\d+\.\d+\.\d+)$/);
    if (dotted) return isPrivateIp(dotted[1]!);
    const hex = l.match(/^::ffff:([0-9a-f]{1,4}):([0-9a-f]{1,4})$/);
    if (hex) {
      const hi = parseInt(hex[1]!, 16);
      const lo = parseInt(hex[2]!, 16);
      return isPrivateIp(`${hi >> 8}.${hi & 255}.${lo >> 8}.${lo & 255}`);
    }
    return false;
  }
  return true; // not an IP we understand: refuse
}

const BLOCKED_SUFFIXES = ['.localhost', '.local', '.internal', '.lan', '.home', '.corp', '.intranet'];

export function isBlockedHostname(host: string): boolean {
  const h = host.toLowerCase().replace(/\.$/, '');
  return h === 'localhost' || h === 'metadata' || BLOCKED_SUFFIXES.some((s) => h.endsWith(s));
}

export type Verdict = { ok: true } | { ok: false; reason: string };
const no = (reason: string): Verdict => ({ ok: false, reason });

const DNS_TTL_MS = 30_000;
const dnsCache = new Map<string, { ok: boolean; exp: number }>();

export interface GuardOptions {
  /** Test/dev only. Never enable in production. */
  allowPrivate?: boolean;
}

export async function checkUrl(raw: string, opts: GuardOptions = {}): Promise<Verdict> {
  let u: URL;
  try {
    u = new URL(raw);
  } catch {
    return no('That is not a valid address');
  }
  if (u.protocol !== 'http:' && u.protocol !== 'https:') return no('Only http and https pages can be opened');
  if (u.username || u.password) return no('Addresses with embedded credentials are not allowed');
  if (opts.allowPrivate) return { ok: true };

  const host = u.hostname.replace(/^\[|\]$/g, '').toLowerCase();
  if (net.isIP(host)) return isPrivateIp(host) ? no('That address is not reachable from here') : { ok: true };
  if (isBlockedHostname(host)) return no('That address is not reachable from here');

  const cached = dnsCache.get(host);
  if (cached && cached.exp > Date.now()) return cached.ok ? { ok: true } : no('That address is not reachable from here');

  try {
    const addrs = await dns.lookup(host, { all: true, verbatim: true });
    const ok = addrs.length > 0 && addrs.every((a) => !isPrivateIp(a.address));
    dnsCache.set(host, { ok, exp: Date.now() + DNS_TTL_MS });
    if (dnsCache.size > 2000) dnsCache.clear();
    return ok ? { ok: true } : no('That address is not reachable from here');
  } catch {
    return no('We could not find that site');
  }
}

/** Omnibox behaviour: URLs open, bare domains get https, anything else becomes a web search. */
export function toUrl(input: string): string | null {
  const t = input.trim().slice(0, 2000);
  if (!t) return null;
  if (/^(https?):\/\//i.test(t)) return t;
  if (/^(javascript|data|file|chrome|about|view-source|blob|ftp):/i.test(t)) return t; // rejected by checkUrl
  if (!/\s/.test(t) && /^[^\s/@]+\.[a-z]{2,}(:\d+)?([/?#].*)?$/i.test(t)) return `https://${t}`;
  if (/^(\d{1,3}\.){3}\d{1,3}(:\d+)?([/?#].*)?$/.test(t)) return `http://${t}`;
  return `https://duckduckgo.com/?q=${encodeURIComponent(t)}`;
}
