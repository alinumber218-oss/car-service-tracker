#!/bin/sh
# Pulls images on this Mac and imports them into the Docker Desktop worker
# nodes, for images the nodes cannot download themselves (see docs/RUNNER.md).
# Safe to repeat. Usage:  ./scripts/ci/preload-images.sh [image ...]
set -eu
NODES="desktop-worker desktop-worker2"
if [ "$#" -gt 0 ]; then IMAGES="$*"; else
IMAGES="docker.io/library/docker:24 docker.io/library/docker:24-dind aquasec/trivy:latest zricethezav/gitleaks:latest"
fi
for img in $IMAGES; do
  echo "== $img"
  docker pull --platform linux/arm64 "$img"
  for n in $NODES; do
    docker save "$img" | docker exec -i "$n" ctr -n k8s.io images import - >/dev/null
    echo "   imported into $n"
  done
done
for n in $NODES; do echo "-- $n"; docker exec "$n" ctr -n k8s.io images ls -q | grep -E "docker|trivy|gitleaks" || true; done
