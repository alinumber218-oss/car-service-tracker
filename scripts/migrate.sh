#!/bin/bash
# Docker-compose development: runs each service's Liquibase migrations against the compose databases.
# Builds the same migration images the pipeline builds, then runs them on the compose network using the
# database URLs the running service containers already use. Run after ./scripts/dev-up.sh and whenever you
# add a changelog file. Needs db/liquibase/versions.env and access to the Nexus Maven proxy (driver download).
set -e
cd "$(dirname "$0")/.."

[ -r db/liquibase/versions.env ] || { echo "db/liquibase/versions.env is missing; run ./scripts/liquibase/pin-versions.sh" >&2; exit 1; }
. db/liquibase/versions.env
sh scripts/liquibase/fetch-driver.sh

cid="$(docker compose ps -q auth-service)"
[ -n "$cid" ] || { echo "auth-service is not running; start it with ./scripts/dev-up.sh" >&2; exit 1; }
net="$(docker inspect -f '{{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}' "$cid" | awk '{print $1}')"

build() {
  docker build -q -f db/liquibase/Dockerfile --build-arg SERVICE="$1" \
    --build-arg LIQUIBASE_IMAGE="${LIQUIBASE_IMAGE:-ali-devops:8081/docker-group/liquibase/liquibase}" \
    --build-arg LIQUIBASE_TAG="$LIQUIBASE_TAG" -t "$2" . >/dev/null
}
url() { docker compose exec -T "$1" printenv "$2" | tr -d '\r'; }

echo "Running Auth Service migrations..."
build auth-service car-migrations-auth:dev
docker run --rm --network "$net" -e DATABASE_URL="$(url auth-service DATABASE_URL)" \
  car-migrations-auth:dev DATABASE_URL:.

echo "Running Vehicle Service migrations (vehicle database)..."
build vehicle-service car-migrations-vehicle:dev
docker run --rm --network "$net" \
  -e VEHICLE_DATABASE_URL="$(url vehicle-service VEHICLE_DATABASE_URL)" \
  car-migrations-vehicle:dev VEHICLE_DATABASE_URL:vehicle

echo "Running Service Log Service migrations (servicelog database)..."
build service-log-service car-migrations-servicelog:dev
docker run --rm --network "$net" \
  -e SERVICELOG_DATABASE_URL="$(url service-log-service SERVICELOG_DATABASE_URL)" \
  car-migrations-servicelog:dev SERVICELOG_DATABASE_URL:servicelog

echo "Migrations complete."
