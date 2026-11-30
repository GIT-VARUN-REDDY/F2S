# Build context: the repository root.   docker build -f apps/web/Dockerfile -t pairzee-web \
#   --build-arg VITE_SITE_URL=https://find2some.vercel.app .
# Stage 1 builds the app, then snapshots the public pages to static HTML (needs Chromium, hence the Playwright image).
FROM mcr.microsoft.com/playwright:v1.49.1-noble AS build
WORKDIR /repo
ARG VITE_SITE_URL=http://localhost:8080
ARG VITE_API_URL=
ARG VITE_GOOGLE_CLIENT_ID=
ARG VITE_CONTACT_EMAIL=
ENV VITE_SITE_URL=$VITE_SITE_URL \
    VITE_API_URL=$VITE_API_URL \
    VITE_GOOGLE_CLIENT_ID=$VITE_GOOGLE_CLIENT_ID \
    VITE_CONTACT_EMAIL=$VITE_CONTACT_EMAIL \
    PLAYWRIGHT_BROWSERS_PATH=/ms-playwright
COPY package.json tsconfig.base.json ./
COPY packages/shared packages/shared
COPY apps/web apps/web
RUN npm install --workspace @f2s/web --include-workspace-root=false \
 && npm run typecheck -w @f2s/web \
 && npm run build:seo -w @f2s/web

# Stage 2: static files + reverse proxy for /api and /socket.io.
FROM nginx:1.27-alpine AS run
COPY deploy/nginx.web.conf /etc/nginx/conf.d/default.conf
COPY deploy/security-headers.conf /etc/nginx/snippets/security-headers.conf
COPY --from=build /repo/apps/web/dist /usr/share/nginx/html
EXPOSE 80
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://127.0.0.1/healthz >/dev/null || exit 1
