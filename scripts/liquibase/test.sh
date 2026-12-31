#!/bin/bash
# Tries the two migration images in a THROWAWAY PostgreSQL in the namespace liquibase-test, so nothing
# of staging or production is touched:
#   1. builds the images on this Mac and loads them into the cluster nodes
#   2. empty databases        -> Liquibase creates the schema (what a new environment will see)
#   3. second run             -> nothing is applied again
#   4. databases made by the OLD migration runner -> Liquibase adopts them (what staging and
#      production will see: the 001 SQL is written to be repeatable, so it is applied again harmlessly
#      and recorded)
# Needs db/liquibase/versions.env (scripts/liquibase/pin-versions.sh), Docker and the cluster.
#   ./scripts/liquibase/test.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
[ -r db/liquibase/versions.env ] || { echo "db/liquibase/versions.env is missing; run ./scripts/liquibase/pin-versions.sh" >&2; exit 1; }
. db/liquibase/versions.env
tns=liquibase-test; nodes="desktop-worker desktop-worker2"
pgimg="ali-devops:8081/docker-group/library/postgres:16-alpine"
fail=0; ok() { echo "PASS  $1"; }; bad() { echo "FAIL  $1"; fail=1; }
cleanup() { kubectl delete namespace "$tns" --wait=false >/dev/null 2>&1 || true; }
trap cleanup EXIT

echo "--- 1. build the migration images and load them into the nodes"
sh scripts/liquibase/fetch-driver.sh || { echo "FAIL  the driver could not be fetched"; exit 1; }
for svc in auth-service vehicle-service service-log-service; do
  img="car-migrations-${svc%-service}:test"
  if docker build -q -f db/liquibase/Dockerfile --build-arg SERVICE="$svc" --build-arg LIQUIBASE_IMAGE="${LIQUIBASE_IMAGE:-ali-devops:8081/docker-group/liquibase/liquibase}" --build-arg LIQUIBASE_TAG="$LIQUIBASE_TAG" \
       -t "$img" . >/dev/null; then
    ok "built $img"
  else
    bad "building $img failed (run the same docker build without -q to see why)"; exit 1
  fi
  for n in $nodes; do docker save "$img" | docker exec -i "$n" ctr -n k8s.io images import - >/dev/null 2>&1 || { bad "could not load $img into $n"; exit 1; }; done
done
echo "      who runs inside the image: $(docker run --rm --entrypoint id car-migrations-auth:test 2>/dev/null | tr '\n' ' ')"

echo "--- 2. a throwaway PostgreSQL ($tns)"
kubectl get namespace "$tns" >/dev/null 2>&1 && { echo "Namespace $tns already exists; remove it first: kubectl delete namespace $tns" >&2; exit 1; }
kubectl create namespace "$tns" >/dev/null
kubectl -n "$tns" run pg --image="$pgimg" --restart=Never --env=POSTGRES_PASSWORD=adminpw --port=5432 >/dev/null
kubectl -n "$tns" expose pod pg --port=5432 >/dev/null
kubectl -n "$tns" wait --for=condition=Ready pod/pg --timeout=240s >/dev/null || { bad "PostgreSQL did not start"; exit 1; }
for _ in $(seq 1 30); do kubectl -n "$tns" exec pg -- pg_isready -U postgres >/dev/null 2>&1 && break; sleep 2; done
sleep 3
sql() { kubectl -n "$tns" exec pg -- psql -U postgres -v ON_ERROR_STOP=1 -Atq "$@"; }
sql -c "CREATE ROLE auth_svc LOGIN PASSWORD 'testpw'" -c "CREATE ROLE vehicle_svc LOGIN PASSWORD 'testpw'" -c "CREATE ROLE servicelog_svc LOGIN PASSWORD 'testpw'" >/dev/null
for pair in auth:auth_svc authold:auth_svc vehicle:vehicle_svc servicelog:servicelog_svc servicelogold:servicelog_svc; do
  sql -c "CREATE DATABASE ${pair%%:*} OWNER ${pair#*:}" >/dev/null
done
ok "PostgreSQL up with the same kind of roles as the environments"

runmig() { # pod image "VAR=value ..." arg...
  local pod=$1 img=$2 envs=$3; shift 3; local e; local envargs=()
  for e in $envs; do envargs+=(--env="$e"); done
  kubectl -n "$tns" delete pod "$pod" --ignore-not-found >/dev/null 2>&1
  kubectl -n "$tns" run "$pod" --image="$img" --image-pull-policy=Never --restart=Never "${envargs[@]}" -- "$@" >/dev/null || return 1
  local phase=""
  for _ in $(seq 1 120); do
    phase=$(kubectl -n "$tns" get pod "$pod" -o jsonpath='{.status.phase}' 2>/dev/null)
    case "$phase" in Succeeded|Failed) break;; esac; sleep 2
  done
  kubectl -n "$tns" logs "$pod" > "/tmp/$pod.log" 2>&1 || true
  [ "$phase" = "Succeeded" ]
}
showlog() { echo "      --- last lines of the log:"; tail -n 12 "/tmp/$1.log" | sed 's/^/      /'; }
count() { sql -d "$1" -c "$2" 2>/dev/null; }

A="DATABASE_URL=postgresql://auth_svc:testpw@pg:5432/auth"
V="VEHICLE_DATABASE_URL=postgresql://vehicle_svc:testpw@pg:5432/vehicle"
S="SERVICELOG_DATABASE_URL=postgresql://servicelog_svc:testpw@pg:5432/servicelog"

echo "--- 3. empty databases"
runmig mig-auth car-migrations-auth:test "$A" DATABASE_URL:. && ok "auth-service: migrated an empty database" || { bad "auth-service migration failed"; showlog mig-auth; }
runmig mig-veh car-migrations-vehicle:test "$V" VEHICLE_DATABASE_URL:vehicle && ok "vehicle-service: migrated an empty database" || { bad "vehicle-service migration failed"; showlog mig-veh; }
runmig mig-slog car-migrations-service-log:test "$S" SERVICELOG_DATABASE_URL:servicelog && ok "service-log-service: migrated an empty database" || { bad "service-log-service migration failed"; showlog mig-slog; }
[ "$(count auth "select count(*) from information_schema.tables where table_schema='public' and table_name in ('users','refresh_tokens')")" = "2" ] && ok "auth: users and refresh_tokens exist" || bad "auth tables missing"
[ "$(count vehicle "select count(*) from information_schema.tables where table_schema='public' and table_name in ('vehicles','mileage_history')")" = "2" ] && ok "vehicle: vehicles and mileage_history exist" || bad "vehicle tables missing"
types=$(count servicelog "select count(*) from service_types")
[ -n "$types" ] && [ "$types" -gt 0 ] && ok "servicelog: schema created, $types service types seeded" || bad "servicelog is missing its service types"
for db in auth vehicle servicelog; do
  [ "$(count $db "select count(*) from databasechangelog")" = "1" ] && ok "$db: Liquibase recorded 1 change" || bad "$db: databasechangelog does not hold exactly 1 row"
done

echo "--- 4. a second run changes nothing"
runmig mig-auth2 car-migrations-auth:test "$A" DATABASE_URL:. && ok "auth-service: second run succeeds" || { bad "auth-service second run failed"; showlog mig-auth2; }
runmig mig-veh2 car-migrations-vehicle:test "$V" VEHICLE_DATABASE_URL:vehicle && ok "vehicle-service: second run succeeds" || { bad "vehicle-service second run failed"; showlog mig-veh2; }
runmig mig-slog2 car-migrations-service-log:test "$S" SERVICELOG_DATABASE_URL:servicelog && ok "service-log-service: second run succeeds" || { bad "service-log-service second run failed"; showlog mig-slog2; }
for db in auth vehicle servicelog; do
  [ "$(count $db "select count(*) from databasechangelog")" = "1" ] && ok "$db: still 1 recorded change" || bad "$db: the changelog table changed on the second run"
done

echo "--- 5. databases that already have the schema (made before Liquibase by the old runner, whose SQL is the first changeset)"
kubectl -n "$tns" exec -i pg -- psql -U auth_svc -d authold -v ON_ERROR_STOP=1 -q -f - < services/auth-service/db/changelog/001-init.sql >/dev/null 2>&1 && ok "old schema applied to authold" || bad "could not apply the old auth SQL"
kubectl -n "$tns" exec -i pg -- psql -U servicelog_svc -d servicelogold -v ON_ERROR_STOP=1 -q -f - < services/service-log-service/db/changelog/servicelog/001-init.sql >/dev/null 2>&1 && ok "old schema applied to servicelogold" || bad "could not apply the old servicelog SQL"
before=$(count authold "select count(*) from users")
runmig mig-auth3 car-migrations-auth:test "DATABASE_URL=postgresql://auth_svc:testpw@pg:5432/authold" DATABASE_URL:. && ok "auth-service: Liquibase adopted the existing database" || { bad "adopting authold failed"; showlog mig-auth3; }
[ "$(count authold "select count(*) from databasechangelog")" = "1" ] && ok "authold: recorded 1 change" || bad "authold: databasechangelog is not 1 row"
[ "$(count authold "select count(*) from users")" = "$before" ] && ok "authold: existing rows untouched" || bad "authold: rows changed"
runmig mig-slog3 car-migrations-service-log:test "SERVICELOG_DATABASE_URL=postgresql://servicelog_svc:testpw@pg:5432/servicelogold" SERVICELOG_DATABASE_URL:servicelog && ok "service-log-service: Liquibase adopted servicelogold" || { bad "adopting servicelogold failed"; showlog mig-slog3; }
[ "$(count servicelogold "select count(*) from service_types")" = "$types" ] && ok "servicelogold: same service types as a fresh database ($types)" || bad "servicelogold: service types differ from a fresh database"

[ "$fail" -eq 0 ] && echo "Liquibase test passed: empty databases are created, repeats change nothing, old databases are adopted." || { echo "Liquibase test FAILED."; exit 1; }
