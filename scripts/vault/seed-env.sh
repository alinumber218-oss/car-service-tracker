#!/bin/bash
# Creates the secrets of a NEW environment directly in Vault, with random passwords that agree
# with each other (the replacement for scripts/helm/create-env-secrets.sh). The operator then
# writes them into the namespace as Kubernetes Secrets. It refuses if any path exists.
#   ./scripts/vault/seed-env.sh production
set -euo pipefail
env="${1:-}"
case "$env" in staging|production) ;; *) echo "usage: $0 staging|production" >&2; exit 1;; esac
vns=vault; pod=vault-0
names="postgres-credentials rabbitmq-credentials auth-service-secrets vehicle-service-secrets service-log-service-secrets"
keys="${VAULT_KEYS_DIR:-$HOME/.car-tracker-vault}/init.json"
[ -r "$keys" ] || { echo "Cannot read $keys" >&2; exit 1; }
v()   { kubectl -n "$vns" exec "$pod" -- vault "$@"; }
vin() { kubectl -n "$vns" exec -i "$pod" -- vault "$@"; }

status=$(kubectl -n "$vns" exec "$pod" -- vault status -format=json 2>/dev/null || true)
sealed=$(printf '%s' "$status" | python3 -c "import sys,json; print(json.load(sys.stdin)['sealed'])" 2>/dev/null || echo "unknown")
[ "$sealed" = "False" ] || { echo "Vault is not ready (sealed: $sealed). Run ./scripts/vault/unseal.sh" >&2; exit 1; }
trap 'kubectl -n "$vns" exec "$pod" -- rm -f /home/vault/.vault-token >/dev/null 2>&1 || true' EXIT
python3 -c "import json,sys; sys.stdout.write(json.load(open(sys.argv[1]))['root_token'])" "$keys" | vin login -no-print -

for n in $names; do
  if v kv get -format=json "kv/$env/$n" >/dev/null 2>&1; then
    echo "kv/$env/$n already exists; nothing was changed." >&2; exit 1
  fi
done

all=$(python3 - <<'PY'
import json, secrets
r = lambda: secrets.token_hex(24)
pg, auth_pw, veh_pw, slog_pw, mq = r(), r(), r(), r(), r()
access, refresh = secrets.token_hex(32), secrets.token_hex(32)
print(json.dumps({
  "postgres-credentials": {"POSTGRES_PASSWORD": pg, "AUTH_DB_PASSWORD": auth_pw,
                          "VEHICLE_DB_PASSWORD": veh_pw, "SERVICELOG_DB_PASSWORD": slog_pw},
  "rabbitmq-credentials": {"RABBITMQ_DEFAULT_USER": "app", "RABBITMQ_DEFAULT_PASS": mq},
  "auth-service-secrets": {"DATABASE_URL": f"postgresql://auth_svc:{auth_pw}@postgres:5432/auth",
                           "JWT_ACCESS_SECRET": access, "JWT_REFRESH_SECRET": refresh},
  "vehicle-service-secrets": {"VEHICLE_DATABASE_URL": f"postgresql://vehicle_svc:{veh_pw}@postgres:5432/vehicle",
                              "JWT_ACCESS_SECRET": access},
  "service-log-service-secrets": {"SERVICELOG_DATABASE_URL": f"postgresql://servicelog_svc:{slog_pw}@postgres:5432/servicelog",
                                  "JWT_ACCESS_SECRET": access, "RABBITMQ_URL": f"amqp://app:{mq}@rabbitmq:5672"},
}))
PY
)
for n in $names; do
  printf '%s' "$all" | python3 -c "import sys,json; print(json.dumps(json.load(sys.stdin)[sys.argv[1]]))" "$n" | vin kv put "kv/$env/$n" - >/dev/null
  echo "created kv/$env/$n"
done
