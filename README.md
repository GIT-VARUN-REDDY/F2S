# Pairzee

**Pairzee** introduces you to one real person at a time. Once two people pair, they share a private space: two-player games, a shared browser that both of them see, a whiteboard, watch-together, chat, and voice or video calls.

- **Stack:** MongoDB · Express · React · Node (TypeScript throughout), Socket.IO, Cloudinary, WebRTC, Playwright
- **Look:** a liquid WebGL wave background, glass surfaces, dark and light themes, one design system across every screen

---

## What's in the box

| Area | What it does |
| --- | --- |
| **Landing** | Every feature on one page, indexable, with structured data. Sign-in leads to Home (the landing page plus **Find Pair**). |
| **Accounts** | Email + password (Argon2id) or Google. Access and refresh tokens in httpOnly cookies, refresh rotation, Origin-header CSRF guard. A short onboarding collects the profile; only completed profiles appear to others. |
| **Discover** | A 3D scroll-stack of real people. Filters for gender, age, distance, interests and online-now. Compatibility score, shared interests, a Daily Pick, cursor pagination. |
| **Pair requests** | One tap on a card sends a request. The other person gets a live bell notification (and a push notification if they allow it) and can accept or decline. One active pair at a time. |
| **Pair Space** | Unlocked only while paired. Header with both people, mood, online state, day count and win stats, plus one-tap emoji bursts. |
| **Games** | Tic-Tac-Toe, Connect 4, Chess, Pong. Server-authoritative (the server validates every move; Pong runs at 30 Hz with client-side prediction), rematch, invites from chat. |
| **Shared browser** | One real Chromium on a server, streamed to both people. One controls, the other watches, and they can pass or request control. Mouse, wheel, keyboard, paste, touch. |
| **Whiteboard** | Draw together in real time; undo, clear (with confirmation), save as PNG. |
| **Watch together** | A shared YouTube player. Play, pause and seek stay in sync. |
| **Chat** | A floating button that appears only when paired. Text, photos, voice notes, game invites, typing indicator, delivered/seen receipts, retry on failure, icebreaker suggestions. |
| **Calls** | Voice and video over WebRTC, with a TURN relay for networks that block direct connections. |
| **Safety** | Report, block (ends the pair), photo verification reviewed by an admin, Do Not Disturb, rate limits on every sensitive route. |
| **Extras** | Mood status, invite codes, installable PWA, keyboard and screen-reader support, reduced-motion support. |

---

## Architecture

```
                         ┌──────────────────────────────┐
  Browser  ── HTTPS ───▶ │ web (nginx)                  │  static app + prerendered public pages
                         │   /api, /socket.io ─────────┼──▶  api (Express + Socket.IO)  ──▶ MongoDB
                         └──────────────────────────────┘          │   ▲                    Redis (optional)
                                                                    │   │  signed session token
  Browser  ── WebSocket (JPEG frames, input) ───────────────▶  browser-worker (Playwright Chromium)
  Browser  ◀── WebRTC media (via STUN/TURN) ──▶  Browser
  Browser  ── signed upload ───────────────────────────────▶  Cloudinary
```

```
apps/
  api/             Express, Mongoose, Zod, Socket.IO (auth, discover, pairing, chat, games, calls)
  web/             React 19 + Vite, hand-written CSS design system, WebGL background
  browser-worker/  Playwright Chromium streamed over Socket.IO, SSRF guard, control handoff
packages/
  shared/          Types, validation schemas, socket event contracts, game constants
deploy/            nginx config, security headers, coturn config
scripts/           make-assets.mjs (share image and icons), gen-secrets.mjs
```

**Why a separate worker?** A real browser is heavy and runs untrusted pages, so it is isolated from the API. The API only hands out short-lived signed tokens for a pair's room; the worker verifies them.

**How the shared browser stays fast.** Chromium streams JPEG frames through the DevTools screencast. Frames travel over a WebSocket marked *volatile*, so a slow client drops frames instead of building a queue, and the client always draws the newest frame. Input goes back as small coordinate messages. Expect roughly 50 to 120 ms end to end on a good connection. That is excellent for browsing, reading, and turn-based or casual games, but it is a streamed browser, so don't plan on twitch gaming in it. **There is no audio in the shared browser**; use *Watch together* for video with sound.

---

## Quick start (local)

Requirements: Node 20.11 or newer, MongoDB, a free [Cloudinary](https://cloudinary.com) account. Redis is optional.

```bash
npm install
cp .env.example .env                 # then fill it in
node scripts/gen-secrets.mjs         # prints JWT and worker secrets to paste into .env
cp apps/web/.env.example apps/web/.env

npm run services:up                  # MongoDB + Redis in Docker (or use your own)
npm run dev:all                      # API :4000 · web :5173 · browser worker :4100
```

Open <http://localhost:5173>. In `.env` for local work set `ALLOW_PRIVATE_NETWORK=true` if you want to point the shared browser at `localhost` pages, and `CHROMIUM_NO_SANDBOX=true` only if you run as root.

The first run of the browser worker needs Chromium: `npx playwright-core install chromium`.

### Useful commands

```bash
npm run typecheck        # all workspaces
npm test                 # shared, API helpers, browser-worker guard/keys/session
npm run build            # production builds
npm run build:seo -w @f2s/web   # build the web app and write prerendered HTML for the public pages
node scripts/make-assets.mjs      # regenerate og.png and the app icons after a brand change
```

---

## Configuration

- **API and worker:** [`.env.example`](./.env.example) (every variable is documented there). Missing or weak secrets stop the process at start with a readable message.
- **Web (build time):** [`apps/web/.env.example`](./apps/web/.env.example): `VITE_SITE_URL` (used for canonical links, Open Graph, `sitemap.xml`, `robots.txt`), `VITE_API_URL`, `VITE_GOOGLE_CLIENT_ID`, `VITE_CONTACT_EMAIL`.

### Cloudinary

Uploads go **directly from the browser to Cloudinary** using signatures the API issues per upload, scoped to a folder and size. The API never proxies image bytes, and it checks the uploaded asset's type and size when a message or profile is saved. Allowed voice formats: webm, ogg, mp3, m4a, wav, mp4. Set `CLOUDINARY_MODERATION` if you have an auto-moderation add-on.

### Google sign-in (optional)

Create a Web OAuth client in Google Cloud, add your site origin, and put the client ID in both `GOOGLE_CLIENT_ID` (API) and `VITE_GOOGLE_CLIENT_ID` (web build).

---

## Deploying

### Docker Compose (one server)

```bash
cp .env.example .env     # fill in secrets, Cloudinary, and the URLs below
docker compose up -d --build
```

For a compose run on your own machine set, in `.env`:

```
CLIENT_URL=http://localhost:8080
WORKER_URL=http://localhost:4100
VITE_SITE_URL=http://localhost:8080
```

| Service | Port | Notes |
| --- | --- | --- |
| `web` | 8080 | nginx: static app, prerendered public pages, real 404s, security headers + CSP, proxies `/api` and `/socket.io` to the API (same origin, so cookies need no special setup) |
| `api` | internal | health check at `/api/health` |
| `worker` | 4100 | **needs its own public origin with TLS**, e.g. `https://browser.example.com`, set as `WORKER_URL` |
| `mongo`, `redis` | local only | remove the published ports in production, or use managed services |
| `coturn` | host network | `docker compose --profile turn up -d`. Needs `TURN_SECRET` and `TURN_EXTERNAL_IP`; set `TURN_URLS` and `TURN_SECRET` for the API too |

Put a TLS terminator (Caddy, Traefik, a cloud load balancer) in front of `web` and `worker`. Behind it, keep `TRUST_PROXY` equal to the number of proxies so rate limits see real client IPs.

### Without Docker

`npm run build`, then run `node apps/api/dist/index.js` and `node apps/browser-worker/dist/index.js`, and serve `apps/web/dist` from any static host with the rules in [`deploy/nginx.web.conf`](./deploy/nginx.web.conf) (try the file, then `<path>/index.html`, 404 otherwise; the signed-in routes serve `index.html`). If the API is on a different origin, build the web app with `VITE_API_URL` and set `COOKIE_DOMAIN` (same site) or `COOKIE_SAMESITE=none` (cross-site, HTTPS only).

### Before you launch

- [ ] `NODE_ENV=production`, strong unique secrets, HTTPS everywhere
- [ ] `CLIENT_URL` lists exactly your site origin(s)
- [ ] An **egress firewall** on the worker's network (see Security)
- [ ] `TURN_URLS` + `TURN_SECRET` configured (otherwise some calls will not connect)
- [ ] `ADMIN_EMAILS` set, and someone watching the report and verification queues
- [ ] Reviewed the Safety, Privacy and Terms pages (`apps/web/src/pages/Legal.tsx`) with your own contact details and legal counsel
- [ ] MongoDB backups, and `VAPID_*` keys if you want push

---

### Optional 24-hour notification and chat retention

Set `CHAT_NOTIFICATION_RETENTION_24H=true` on the long-running API only
after explicitly approving the deletion and informing users. It immediately
hides inbox entries aged 24 hours or more and excludes them from unread
counts. A bounded startup/continuous sweep deletes eligible existing
notification and legacy message rows and stamps recent ones with an exact
MongoDB expiry. MongoDB then purges newly created and backfilled rows even
while the API sleeps; physical deletion can lag the cutoff while TTL runs or
the legacy backlog drains. The active encrypted message mailbox already
enforces a 24-hour lookup and MongoDB TTL independently.

This does not touch accounts, profiles, matches, games, or the underlying
pending pair requests. Cloudinary originals, separate backups, saved copies,
and notification history on users’ devices are not deleted by this setting.
Disabling it stops new stamps and migration but cannot reverse permanent
deletions or remove TTL from previously stamped rows.

## SEO

What ships in the box:

- **Prerendered public pages.** `npm run build:seo` snapshots `/`, `/signup`, `/safety`, `/privacy` and `/terms` to static HTML (headline, copy, title, meta, structured data) so crawlers and link previews need no JavaScript. The app still takes over for visitors.
- **Per-page metadata.** Unique `<title>` and description, canonical URL, Open Graph and Twitter card (1200 × 630 `og.png`), `theme-color`, and exactly one `<h1>` per page.
- **Structured data.** `Organization`, `WebSite` and `WebApplication` JSON-LD on the landing page.
- **Crawl control.** Generated `sitemap.xml` and `robots.txt`. Signed-in screens (`/discover`, `/pair`, `/profile`, `/onboarding`) and `/signin` are `noindex` and disallowed. Unknown URLs return a **real 404**, so nothing is indexed as a soft 404.
- **Performance and accessibility.** Route-level code splitting (the Pair Space is its own chunk), preconnects, a skip link, semantic landmarks, visible focus, reduced-motion support.
- **Installable.** Web app manifest, maskable icon, push-only service worker (it never caches pages, so deploys are instant).

After launch: add the site in Google Search Console and Bing Webmaster Tools, submit `https://your-domain/sitemap.xml`, and check the share card with the Facebook Sharing Debugger and the LinkedIn Post Inspector. SEO work that only you can do: a real domain, written content (a blog or guides) and backlinks.

---

## Scaling and limits

- **One API instance is the supported default.** Chat, notifications and presence fan out across instances through the Redis adapter, but **games, calls, the whiteboard and watch-together keep their live state in the memory of the API process**. If you run more than one API instance, both people of a pair must land on the same instance (route by a pair identifier at the load balancer). Single Node processes handle many thousands of sockets, so scale up first.
- **The browser worker is also single-instance.** `MAX_SESSIONS` (default 8) caps concurrent shared browsers; each one needs roughly 300 to 600 MB of RAM. Idle sessions close after `IDLE_MINUTES` and when a pair ends or someone blocks.
- Free-tier limits you may hit: Cloudinary storage and bandwidth, MongoDB Atlas connections.

---

## Security

- **Shared browser isolation.** The worker only allows `http` and `https`, resolves each host and **blocks private, loopback, link-local and cloud-metadata addresses**. Every request the page makes is vetted, not just the address bar, so redirects and sub-requests are covered too. Downloads and service workers are off, dialogs are dismissed, popups fold into the single tab, and each pair gets its own browser context that is destroyed when the session ends.
- **Do add an egress firewall.** The guard resolves a name and then Chromium resolves it again, so a hostile DNS server can in principle rebind it to an internal address between the two. The only complete fix is at the network level: block the worker's access to your internal ranges (and `169.254.169.254`), and give the worker no secrets other than its own.
- **Auth.** Argon2id hashes, short-lived access tokens, rotating refresh tokens, httpOnly + Secure + SameSite cookies, short-lived tokens for sockets.
- **Abuse controls.** Per-route and per-socket rate limits, strict Zod validation on every input and every socket event. Blocked people are hidden from Discover, can't be sent requests, and blocking ends an active pair.
- **Headers.** Helmet on the API; nginx adds a strict Content-Security-Policy, HSTS, frame denial and a Permissions-Policy (camera and microphone only for the app itself).
- **Admin.** `GET/POST /api/admin/verifications` and `/api/admin/reports` for people in `ADMIN_EMAILS` (an API only; there is no admin UI yet).

---

## Testing

```bash
npm test
```

Covers shared validation, game rules and the chess engine wrapper, the API's pagination cursors, TURN credentials and socket rate limiter, and the browser worker's SSRF guard, key mapping and session handling. The web app is smoke-tested in a real browser against a mocked API and socket (landing, auth, discover, notifications, every game, chat, calls, the shared browser, whiteboard, watch-together, mobile layouts).

---

## Known limitations

- Shared-browser **audio is not supported** (use Watch together).
- Realtime game, call, whiteboard and watch state is per API instance (see Scaling).
- Chess pieces are drawn with system font glyphs, so their exact look differs a little by device.
- No admin web UI yet (the admin endpoints exist) and no payments.
- Google sign-in, Cloudinary uploads and push notifications need your own credentials and can only be exercised against the real services.
