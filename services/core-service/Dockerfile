# syntax=docker/dockerfile:1
# Requires BuildKit (default in modern Docker Engine / `docker buildx`).

# Base images are pulled through our Nexus Docker group (port 8082), which
# proxies Docker Hub. Needs: ali-devops:8082 in Docker's insecure-registries
# list and a `docker login ali-devops:8082`. To use Docker Hub directly:
#   docker build --build-arg BASE_REGISTRY=docker.io/library .
# See docs/NEXUS.md.
ARG BASE_REGISTRY=ali-devops:8082/library

# ---- Build stage ----
FROM ${BASE_REGISTRY}/node:20-alpine AS builder
WORKDIR /app

# .npmrc here only contains the Nexus registry URL, never the auth token -
# the token is injected via a BuildKit secret mount at build time so it
# never gets baked into an image layer or its history.
COPY package*.json .npmrc ./
RUN --mount=type=secret,id=npm_token,target=/run/secrets/npm_token \
    export NEXUS_NPM_TOKEN="$(cat /run/secrets/npm_token 2>/dev/null || true)" && \
    npm install

COPY tsconfig.json ./
COPY src ./src
RUN npm run build
# tsc only compiles .ts files - copy the raw .sql migrations alongside the
# compiled migrate.js so the runtime migration runner can find them.
RUN mkdir -p dist/db/migrations && cp -r src/db/migrations/. dist/db/migrations/

# ---- Production stage ----
FROM ${BASE_REGISTRY}/node:20-alpine AS production
WORKDIR /app
ENV NODE_ENV=production

COPY package*.json .npmrc ./
RUN --mount=type=secret,id=npm_token,target=/run/secrets/npm_token \
    export NEXUS_NPM_TOKEN="$(cat /run/secrets/npm_token 2>/dev/null || true)" && \
    npm install --omit=dev

COPY --from=builder /app/dist ./dist

USER node
EXPOSE 4002
CMD ["node", "dist/index.js"]
