# syntax=docker/dockerfile:1
# Build from the REPOSITORY ROOT (the services are npm workspaces that share
# one package-lock.json and the libs/shared-types package):
#
#   DOCKER_BUILDKIT=1 docker build -f services/core-service/Dockerfile \
#     --secret id=npm_token,src=secrets/nexus_npm_token.txt -t core-service:local .
#
# or just run scripts/build-images.sh. See docs/NEXUS.md.
#
# Base images come through the Nexus Docker group (port 8082). To use Docker
# Hub directly: --build-arg BASE_REGISTRY=docker.io/library
ARG BASE_REGISTRY=ali-devops:8082/library
ARG NODE_VERSION=24

# ---- Build stage ----
FROM ${BASE_REGISTRY}/node:${NODE_VERSION}-alpine AS builder
WORKDIR /app

# Only manifests first, so the dependency layer is cached until they change.
# .npmrc holds the Nexus URL, never the token - the token arrives through a
# BuildKit secret and is not stored in any layer.
COPY package.json package-lock.json .npmrc ./
COPY libs/shared-types/package.json libs/shared-types/
COPY services/core-service/package.json services/core-service/
RUN --mount=type=secret,id=npm_token,target=/run/secrets/npm_token \
    export NEXUS_NPM_TOKEN="$(cat /run/secrets/npm_token 2>/dev/null || true)" && \
    npm ci --workspace=core-service --workspace=@car-tracker/shared-types

COPY libs/shared-types libs/shared-types
COPY services/core-service services/core-service
RUN npm run build --workspace=@car-tracker/shared-types && \
    npm run build --workspace=core-service
# tsc only emits .ts - copy the raw .sql migrations next to compiled migrate.js
RUN mkdir -p services/core-service/dist/db/migrations && \
    cp -r services/core-service/src/db/migrations/. services/core-service/dist/db/migrations/

# ---- Production stage ----
FROM ${BASE_REGISTRY}/node:${NODE_VERSION}-alpine AS production
WORKDIR /app
ENV NODE_ENV=production

COPY package.json package-lock.json .npmrc ./
COPY libs/shared-types/package.json libs/shared-types/
COPY services/core-service/package.json services/core-service/
RUN --mount=type=secret,id=npm_token,target=/run/secrets/npm_token \
    export NEXUS_NPM_TOKEN="$(cat /run/secrets/npm_token 2>/dev/null || true)" && \
    npm ci --omit=dev --workspace=core-service --workspace=@car-tracker/shared-types && \
    npm cache clean --force && \
    # npm is only needed to install; the image runs plain node
    rm -rf /usr/local/lib/node_modules/npm /usr/local/bin/npm /usr/local/bin/npx

COPY --from=builder /app/libs/shared-types/dist libs/shared-types/dist
COPY --from=builder /app/services/core-service/dist services/core-service/dist

WORKDIR /app/services/core-service
USER node
EXPOSE 4002
CMD ["node", "dist/index.js"]
