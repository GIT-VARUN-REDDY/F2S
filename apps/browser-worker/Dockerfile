# Build context: the repository root.   docker build -f apps/browser-worker/Dockerfile -t twyne-worker .
# The Playwright image already contains Chromium and every system library it needs.
# Keep this tag in step with the pinned playwright-core version in apps/browser-worker/package.json.
FROM mcr.microsoft.com/playwright:v1.49.1-noble AS build
WORKDIR /repo
COPY package.json tsconfig.base.json ./
COPY packages/shared packages/shared
COPY apps/browser-worker apps/browser-worker
RUN npm install --workspace @twyne/browser-worker --include-workspace-root=false \
 && npm run build -w @twyne/browser-worker

FROM mcr.microsoft.com/playwright:v1.49.1-noble AS run
ENV NODE_ENV=production \
    PLAYWRIGHT_BROWSERS_PATH=/ms-playwright
WORKDIR /repo
COPY package.json ./
COPY packages/shared packages/shared
COPY apps/browser-worker/package.json apps/browser-worker/
RUN PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 npm install --omit=dev --workspace @twyne/browser-worker --include-workspace-root=false \
 && npm cache clean --force
COPY --from=build /repo/apps/browser-worker/dist apps/browser-worker/dist
WORKDIR /repo/apps/browser-worker
EXPOSE 4100
# Chromium's own sandbox needs extra kernel permissions. Inside a container, set CHROMIUM_NO_SANDBOX=true and rely on
# the container boundary plus an egress firewall (see README → Security).
HEALTHCHECK --interval=15s --timeout=3s --start-period=20s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:'+(process.env.PORT||4100)+'/healthz').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"
CMD ["node", "dist/index.js"]
