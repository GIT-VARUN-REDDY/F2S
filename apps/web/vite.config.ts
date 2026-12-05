import { loadEnv, defineConfig, type Plugin } from 'vite';
import react from '@vitejs/plugin-react';

/** The Android download site and its public policy pages. */
export const PUBLIC_ROUTES = [
  { path: '/', changefreq: 'weekly', priority: '1.0' },
  { path: '/safety', changefreq: 'monthly', priority: '0.6' },
  { path: '/privacy', changefreq: 'yearly', priority: '0.3' },
  { path: '/terms', changefreq: 'yearly', priority: '0.3' },
];

/** Fills in the site URL everywhere it must be absolute: HTML meta, robots.txt and sitemap.xml. */
function seo(site: string, apkUrl: string): Plugin {
  const today = new Date().toISOString().slice(0, 10);
  return {
    name: 'pairzee-seo',
    transformIndexHtml: (html) => html.replaceAll('__SITE_URL__', site).replaceAll('__APK_URL__', apkUrl.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;')),
    generateBundle() {
      this.emitFile({
        type: 'asset',
        fileName: 'robots.txt',
        source: [
          'User-agent: *',
          'Allow: /',
          'Disallow: /api/',
          'Disallow: /discover',
          'Disallow: /pair',
          'Disallow: /onboarding',
          'Disallow: /profile',
          'Disallow: /signin',
          '',
          `Sitemap: ${site}/sitemap.xml`,
          '',
        ].join('\n'),
      });
      const urls = PUBLIC_ROUTES.map(
        (r) =>
          `  <url><loc>${site}${r.path === '/' ? '/' : r.path}</loc><lastmod>${today}</lastmod><changefreq>${r.changefreq}</changefreq><priority>${r.priority}</priority></url>`,
      ).join('\n');
      this.emitFile({
        type: 'asset',
        fileName: 'sitemap.xml',
        source: `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${urls}\n</urlset>\n`,
      });
    },
  };
}

export default defineConfig(({ mode }) => {
  const env = loadEnv(mode, process.cwd(), '');
  const fallbackSite = process.env.VERCEL ? 'https://pairzee.vercel.app' : 'http://localhost:5173';
  const site = (env.VITE_SITE_URL || fallbackSite).replace(/\/$/, '');
  const apkUrl = env.VITE_APK_URL || 'https://github.com/GIT-VARUN-REDDY/pairzee-app/releases/tag/v1.0.2-beta.4';
  const api = env.VITE_DEV_API || 'http://localhost:4000';
  return {
    plugins: [react(), seo(site, apkUrl)],
    server: {
      port: 5173,
      proxy: {
        '/api': { target: api, changeOrigin: true },
        '/socket.io': { target: api, ws: true, changeOrigin: true },
      },
    },
    esbuild: mode === 'production' ? { drop: ['debugger'] } : undefined,
    build: {
      target: 'es2022',
      minify: 'esbuild',
      cssMinify: true,
      sourcemap: false,
      rollupOptions: {
        output: {
          manualChunks: { react: ['react', 'react-dom'] },
        },
      },
    },
  };
});
