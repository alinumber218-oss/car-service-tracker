#!/bin/sh
# Prints the current digest of each third-party CI image, ready to paste into
# the variables block of .gitlab-ci.yml as  image@sha256:...
# Needs Docker and network access to the registries (or Nexus).
#   ./scripts/ci/print-digests.sh
set -eu
for img in \
  sonarsource/sonar-scanner-cli:latest \
  zricethezav/gitleaks:latest \
  aquasec/trivy:latest \
  bitnami/kubectl:latest \
  docker.io/library/node:24-alpine \
  docker.io/library/python:3.12-alpine \
  docker.io/library/postgres:16-alpine \
  docker:24 docker:24-dind
do
  digest=$(docker buildx imagetools inspect "$img" 2>/dev/null | sed -n 's/^Digest: *//p' | head -n 1)
  echo "${img%%:*}@${digest:-NOT-FOUND}    # from $img"
done
