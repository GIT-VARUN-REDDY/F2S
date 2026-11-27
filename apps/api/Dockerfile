# Build context: the repository root.   docker build -f apps/api/Dockerfile -t twyne-api .
FROM node:22-bookworm-slim AS build
WORKDIR /repo
COPY package.json tsconfig.base.json ./
COPY packages/shared packages/shared
COPY apps/api apps/api
# `npm ci` once a package-lock.json is committed; `install` works without one.
RUN npm install --workspace @twyne/api --include-workspace-root=false \
 && npm run build -w @twyne/api

FROM node:22-bookworm-slim AS run
ENV NODE_ENV=production
WORKDIR /repo
COPY package.json ./
COPY packages/shared packages/shared
COPY apps/api/package.json apps/api/
RUN npm install --omit=dev --workspace @twyne/api --include-workspace-root=false \
 && npm cache clean --force
COPY --from=build /repo/apps/api/dist apps/api/dist
USER node
WORKDIR /repo/apps/api
EXPOSE 4000
HEALTHCHECK --interval=15s --timeout=3s --start-period=20s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:'+(process.env.PORT||4000)+'/api/health').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"
CMD ["node", "dist/index.js"]
