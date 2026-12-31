#!/bin/bash
# Creates every Secret one environment needs, with random passwords, so the database,
# RabbitMQ and the services all agree. Interim: Vault replaces this in step 5d.
#
#   ./scripts/helm/create-env-secrets.sh staging
#   ./scripts/helm/create-env-secrets.sh production
#
# It refuses to run if any of the Secrets already exists (a second run would create
# passwords that no longer match the database). Nothing is printed or written to disk;
# the passwords are only visible in the process list for a moment.
set -euo pipefail
env="${1:-}"
case "$env" in staging|production) ;; *) echo "usage: $0 staging|production" >&2; exit 1;; esac
ns="car-tracker-$env"
names="postgres-credentials rabbitmq-credentials auth-service-secrets vehicle-service-secrets service-log-service-secrets"

kubectl get namespace "$ns" >/dev/null 2>&1 || kubectl create namespace "$ns"
for n in $names; do
  if kubectl -n "$ns" get secret "$n" >/dev/null 2>&1; then
    echo "Secret $n already exists in $ns; nothing was changed." >&2
    echo "To start over: kubectl -n $ns delete secret $names (and delete the PostgreSQL volume)." >&2
    exit 1
  fi
done

rand() { openssl rand -hex 24; }
pg=$(rand); auth_pw=$(rand); veh_pw=$(rand); slog_pw=$(rand); mq_pw=$(rand)
access=$(openssl rand -hex 32); refresh=$(openssl rand -hex 32)
create() { kubectl -n "$ns" create secret generic "$@"; }

create postgres-credentials \
  --from-literal=POSTGRES_PASSWORD="$pg" \
  --from-literal=AUTH_DB_PASSWORD="$auth_pw" \
  --from-literal=VEHICLE_DB_PASSWORD="$veh_pw" \
  --from-literal=SERVICELOG_DB_PASSWORD="$slog_pw"
create rabbitmq-credentials \
  --from-literal=RABBITMQ_DEFAULT_USER=app \
  --from-literal=RABBITMQ_DEFAULT_PASS="$mq_pw"
create auth-service-secrets \
  --from-literal=DATABASE_URL="postgresql://auth_svc:${auth_pw}@postgres:5432/auth" \
  --from-literal=JWT_ACCESS_SECRET="$access" \
  --from-literal=JWT_REFRESH_SECRET="$refresh"
create vehicle-service-secrets \
  --from-literal=VEHICLE_DATABASE_URL="postgresql://vehicle_svc:${veh_pw}@postgres:5432/vehicle" \
  --from-literal=JWT_ACCESS_SECRET="$access"
create service-log-service-secrets \
  --from-literal=SERVICELOG_DATABASE_URL="postgresql://servicelog_svc:${slog_pw}@postgres:5432/servicelog" \
  --from-literal=JWT_ACCESS_SECRET="$access" \
  --from-literal=RABBITMQ_URL="amqp://app:${mq_pw}@rabbitmq:5672"
echo "Created: $names (namespace $ns)"
