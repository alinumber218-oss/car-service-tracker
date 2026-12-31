# Build from the REPOSITORY ROOT (the services are npm workspaces that share
# one package-lock.json and the libs/shared-types package):
#
#   DOCKER_BUILDKIT=1 docker build -f services/service-log-service/Dockerfile \
#     --secret id=npm_token,src=secrets/nexus_npm_token.txt -t service-log-service:local .
#
# or just run scripts/build-images.sh. See docs/NEXUS.md.
#
# Base images come through the Nexus Docker group (port 8081, path-based). To use Docker
# Hub directly: --build-arg BASE_REGISTRY=docker.io/library
ARG BASE_REGISTRY=ali-devops:8081/docker-group/library
ARG NODE_VERSION=24

# ---- Build stage ----
FROM ${BASE_REGISTRY}/node:${NODE_VERSION}-alpine AS builder
WORKDIR /app

# Only manifests first, so the dependency layer is cached until they change.
# .npmrc holds the Nexus URL, never the token - the token arrives through a
# BuildKit secret and is not stored in any layer.
COPY package.json package-lock.json .npmrc ./
COPY libs/shared-types/package.json libs/shared-types/
COPY services/service-log-service/package.json services/service-log-service/
RUN --mount=type=secret,id=npm_token,target=/run/secrets/npm_token \
    export NEXUS_NPM_TOKEN="$(cat /run/secrets/npm_token 2>/dev/null || true)" && \
    npm ci --workspace=service-log-service --workspace=@car-tracker/shared-types

COPY libs/shared-types libs/shared-types
COPY services/service-log-service services/service-log-service
RUN npm run build --workspace=@car-tracker/shared-types && \
    npm run build --workspace=service-log-service

# ---- Production stage ----
FROM ${BASE_REGISTRY}/node:${NODE_VERSION}-alpine AS production
WORKDIR /app
ENV NODE_ENV=production

COPY package.json package-lock.json .npmrc ./
COPY libs/shared-types/package.json libs/shared-types/
COPY services/service-log-service/package.json services/service-log-service/
RUN --mount=type=secret,id=npm_token,target=/run/secrets/npm_token \
    export NEXUS_NPM_TOKEN="$(cat /run/secrets/npm_token 2>/dev/null || true)" && \
    npm ci --omit=dev --workspace=service-log-service --workspace=@car-tracker/shared-types && \
    npm cache clean --force && \
    # npm is only needed to install; the image runs plain node
    rm -rf /usr/local/lib/node_modules/npm /usr/local/bin/npm /usr/local/bin/npx

COPY --from=builder /app/libs/shared-types/dist libs/shared-types/dist
COPY --from=builder /app/services/service-log-service/dist services/service-log-service/dist

WORKDIR /app/services/service-log-service
USER node
EXPOSE 4003
CMD ["node", "dist/index.js"]
