#!/bin/bash
# Builds both service images. On Docker Desktop's Kubernetes, images built
# here are immediately visible to the cluster - no separate "load into
# cluster" step needed (unlike kind/minikube), since Docker Desktop's
# Kubernetes shares the same image store as the Docker Engine.
#
# Base images and npm packages are pulled through Nexus (ali-devops:8082 and
# :8081 by default). Set NEXUS_DOCKER_PROXY=docker.io/library to bypass it.
# NOTE: if your cluster is Docker Desktop's multi-node ("kind") type, its nodes
# keep their own image store, so images built here may NOT be visible to
# them. The fix (push to Nexus, pull from there) arrives with the Helm step.
# See docs/NEXUS.md.
set -e

cd "$(dirname "$0")/../.."

BASE_REGISTRY="${NEXUS_DOCKER_PROXY:-ali-devops:8081/docker-group/library}"
NPM_TOKEN_FILE="${NEXUS_NPM_TOKEN_FILE:-./secrets/nexus_npm_token.txt}"
[ -f "$NPM_TOKEN_FILE" ] || touch "$NPM_TOKEN_FILE"

echo "Building auth-service:local (BASE_REGISTRY=$BASE_REGISTRY)..."
DOCKER_BUILDKIT=1 docker build \
  --build-arg BASE_REGISTRY="$BASE_REGISTRY" \
  --secret id=npm_token,src="$NPM_TOKEN_FILE" \
  -f services/auth-service/Dockerfile \
  -t auth-service:local .

echo "Building vehicle-service:local (BASE_REGISTRY=$BASE_REGISTRY)..."
DOCKER_BUILDKIT=1 docker build \
  --build-arg BASE_REGISTRY="$BASE_REGISTRY" \
  --secret id=npm_token,src="$NPM_TOKEN_FILE" \
  -f services/vehicle-service/Dockerfile \
  -t vehicle-service:local .

echo "Building service-log-service:local (BASE_REGISTRY=$BASE_REGISTRY)..."
DOCKER_BUILDKIT=1 docker build \
  --build-arg BASE_REGISTRY="$BASE_REGISTRY" \
  --secret id=npm_token,src="$NPM_TOKEN_FILE" \
  -f services/service-log-service/Dockerfile \
  -t service-log-service:local .

echo ""
echo "Images built:"
docker images | grep -E "^(auth-service|vehicle-service|service-log-service)\s" || true
