#!/bin/bash
# Runs the unit AND integration tests for every service.
#
# The integration tests need a PostgreSQL server. They create a throwaway,
# randomly named database per test run and drop it afterwards, so they never
# touch your dev data.
#
#   ./scripts/test.sh                         # starts a disposable Postgres in Docker
#   TEST_DATABASE_URL=postgresql://user:pw@host:5432/postgres ./scripts/test.sh
#                                             # uses your own server (user needs CREATEDB)
#   ./scripts/test.sh --unit                  # unit tests only, no database needed
#
# Docker image comes from Nexus; override with NEXUS_DOCKER_PROXY=docker.io/library
set -euo pipefail
cd "$(dirname "$0")/.."

if [ "${1:-}" = "--unit" ]; then
  unset TEST_DATABASE_URL
  npm test
  exit 0
fi

CONTAINER=""
cleanup() { [ -n "$CONTAINER" ] && docker rm -f "$CONTAINER" >/dev/null 2>&1 || true; }
trap cleanup EXIT

if [ -z "${TEST_DATABASE_URL:-}" ]; then
  IMAGE="${NEXUS_DOCKER_PROXY:-ali-devops:8081/docker-group/library}/postgres:16-alpine"
  CONTAINER="car-tracker-test-pg-$$"
  echo "Starting disposable PostgreSQL ($IMAGE)..."
  docker run -d --name "$CONTAINER" -e POSTGRES_PASSWORD=test -p 127.0.0.1::5432 "$IMAGE" >/dev/null
  PORT="$(docker port "$CONTAINER" 5432/tcp | head -1 | sed 's/.*://')"
  for _ in $(seq 1 40); do
    docker exec "$CONTAINER" pg_isready -U postgres >/dev/null 2>&1 && break
    sleep 1
  done
  # pg_isready can answer before the init restart finishes; confirm with a real query
  for _ in $(seq 1 20); do
    docker exec "$CONTAINER" psql -U postgres -c 'select 1' >/dev/null 2>&1 && break
    sleep 1
  done
  export TEST_DATABASE_URL="postgresql://postgres:test@127.0.0.1:${PORT}/postgres"
fi

npm test
