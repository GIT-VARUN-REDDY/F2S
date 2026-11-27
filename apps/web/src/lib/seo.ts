import { useEffect } from 'react';

const SITE = (import.meta.env.VITE_SITE_URL ?? (typeof window !== 'undefined' ? window.location.origin : '')).replace(/\/$/, '');
const DEFAULT_TITLE = 'F2S — Find 2 Some';
const DEFAULT_DESC =
  'F2S (Find 2 Some) connects two real people. Find your pair, then play games, browse the web, draw, watch videos, chat and call together in one private space.';

export interface SeoOptions {
  /** Page title without the brand. Omit for the home page. */
  title?: string;
  description?: string;
  /** Canonical path, e.g. "/safety". */
  path?: string;
  /** Private screens: keep out of search results. */
  noindex?: boolean;
  jsonLd?: Record<string, unknown>;
}

function setMeta(selector: string, attr: 'name' | 'property', key: string, value: string) {
  let el = document.head.querySelector<HTMLMetaElement>(selector);
  if (!el) {
    el = document.createElement('meta');
    el.setAttribute(attr, key);
    document.head.appendChild(el);
  }
  el.setAttribute('content', value);
}

/** Keeps <title>, description, canonical, Open Graph, Twitter and robots in step with the current screen. */
export function useSeo({ title, description = DEFAULT_DESC, path, noindex = false, jsonLd }: SeoOptions = {}) {
  const jsonKey = jsonLd ? JSON.stringify(jsonLd) : '';
  useEffect(() => {
    const full = title ? `${title} | F2S` : DEFAULT_TITLE;
    const url = `${SITE}${path ?? window.location.pathname}`;
    document.title = full;
    setMeta('meta[name="description"]', 'name', 'description', description);
    setMeta('meta[name="robots"]', 'name', 'robots', noindex ? 'noindex, nofollow' : 'index, follow, max-image-preview:large');
    setMeta('meta[property="og:title"]', 'property', 'og:title', full);
    setMeta('meta[property="og:description"]', 'property', 'og:description', description);
    setMeta('meta[property="og:url"]', 'property', 'og:url', url);
    setMeta('meta[name="twitter:title"]', 'name', 'twitter:title', full);
    setMeta('meta[name="twitter:description"]', 'name', 'twitter:description', description);

    let link = document.head.querySelector<HTMLLinkElement>('link[rel="canonical"]');
    if (!link) {
      link = document.createElement('link');
      link.rel = 'canonical';
      document.head.appendChild(link);
    }
    link.href = url;

    let script: HTMLScriptElement | null = null;
    if (jsonKey) {
      script = document.createElement('script');
      script.type = 'application/ld+json';
      script.dataset.page = 'true';
      script.textContent = jsonKey;
      document.head.appendChild(script);
    }
    return () => script?.remove();
  }, [title, description, path, noindex, jsonKey]);
}
