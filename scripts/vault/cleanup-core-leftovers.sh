#!/bin/bash
# Step 7, last part: removes what the old core-service left behind in one environment.
#   - the PostgreSQL role core_svc (only if nothing owns, uses or is connected as it any more)
#   - CORE_DB_PASSWORD in kv/<env>/postgres-credentials
#   - kv/<env>/core-service-secrets (every version) and the Kubernetes Secret of the same name
# Run it after ./scripts/vault/split-db-roles.sh and after "helm upgrade vault-sync" with the new values, and
# when ./scripts/helm/smoke-test.sh passes. It checks those conditions and stops if one is not met.
#   ./scripts/vault/cleanup-core-leftovers.sh staging
set -euo pipefail
cd "$(dirname "$0")/../.."
env="${1:-}"
case "$env" in staging|production) ;; *) echo "usage: $0 staging|production" >&2; exit 1;; esac
ns="car-tracker-$env"; vns=vault; pod=vault-0
keys="${VAULT_KEYS_DIR:-$HOME/.car-tracker-vault}/init.json"
[ -r "$keys" ] || { echo "Cannot read $keys" >&2; exit 1; }
v()   { kubectl -n "$vns" exec "$pod" -- vault "$@"; }
vin() { kubectl -n "$vns" exec -i "$pod" -- vault "$@"; }
pg()  { kubectl -n "$ns" exec -i postgres-0 -- psql -U postgres -v ON_ERROR_STOP=1 -q "$@"; }   # reads SQL from stdin
pgq() { kubectl -n "$ns" exec postgres-0 -- psql -U postgres -d postgres -Atq -c "$1" </dev/null; }   # one query, prints the answer

echo "checks before removing anything"
for pair in vehicle-service-secrets:VEHICLE_DATABASE_URL service-log-service-secrets:SERVICELOG_DATABASE_URL; do
  url=$(kubectl -n "$ns" get secret "${pair%%:*}" -o jsonpath="{.data.${pair#*:}}" | base64 -d)
  case "$url" in postgresql://core_svc:*) echo "${pair%%:*} still uses core_svc: run ./scripts/vault/split-db-roles.sh $env first" >&2; exit 1;; esac
done; unset url
echo "PASS  the services no longer use core_svc"
if kubectl -n "$ns" get vaultstaticsecret core-service-secrets >/dev/null 2>&1; then
  echo "vault-sync still syncs core-service-secrets: run  helm upgrade --install vault-sync charts/car-vault-sync -n $ns -f deploy/vault-sync/values-$env.yaml  first" >&2; exit 1
fi
echo "PASS  vault-sync no longer lists core-service-secrets"
conns=$(pgq "select count(*) from pg_stat_activity where usename='core_svc'")
[ "$conns" = "0" ] || { echo "$conns connection(s) are still open as core_svc; wait for them to close" >&2; exit 1; }
echo "PASS  nothing is connected as core_svc"

status=$(kubectl -n "$vns" exec "$pod" -- vault status -format=json 2>/dev/null || true)
sealed=$(printf '%s' "$status" | python3 -c "import sys,json; print(json.load(sys.stdin)['sealed'])" 2>/dev/null || echo "unknown")
[ "$sealed" = "False" ] || { echo "Vault is not ready (sealed: $sealed). Run ./scripts/vault/unseal.sh" >&2; exit 1; }
trap 'kubectl -n "$vns" exec "$pod" -- rm -f /home/vault/.vault-token >/dev/null 2>&1 || true' EXIT
python3 -c "import json,sys; sys.stdout.write(json.load(open(sys.argv[1]))['root_token'])" "$keys" | vin login -no-print -

echo "removing"
if pgq "select 1 from pg_roles where rolname='core_svc'" | grep -q 1; then
  sh scripts/db/roles-sql.sh drop-core | pg -d postgres
  echo "dropped  PostgreSQL role core_svc"
else
  echo "skip     role core_svc does not exist"
fi
creds=$(v kv get -format=json "kv/$env/postgres-credentials" | python3 -c "import sys,json; print(json.dumps(json.load(sys.stdin)['data']['data']))")
if printf '%s' "$creds" | python3 -c "import sys,json; sys.exit(0 if 'CORE_DB_PASSWORD' in json.load(sys.stdin) else 1)"; then
  printf '%s' "$creds" | python3 -c "import sys,json; d=json.load(sys.stdin); d.pop('CORE_DB_PASSWORD'); print(json.dumps(d))" | vin kv put "kv/$env/postgres-credentials" - >/dev/null
  echo "removed  CORE_DB_PASSWORD from kv/$env/postgres-credentials"
else
  echo "skip     CORE_DB_PASSWORD is not in kv/$env/postgres-credentials"
fi
unset creds
if v kv get "kv/$env/core-service-secrets" >/dev/null 2>&1; then
  v kv metadata delete "kv/$env/core-service-secrets" >/dev/null
  echo "deleted  kv/$env/core-service-secrets"
else
  echo "skip     kv/$env/core-service-secrets does not exist"
fi
kubectl -n "$ns" delete secret core-service-secrets --ignore-not-found
echo "Done. Run ./scripts/helm/smoke-test.sh $env"
