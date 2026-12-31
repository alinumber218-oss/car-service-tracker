#!/bin/bash
# Step 7: gives vehicle-service and service-log-service each its own PostgreSQL role (vehicle_svc, servicelog_svc)
# instead of the shared core_svc, and lets only the owner connect to each database. In order:
#   1. creates the two roles in the running PostgreSQL with new random passwords, moves the ownership of the
#      vehicle and servicelog databases to them (scripts/db/roles-sql.sh); core_svc keeps working until step 4
#   2. writes the passwords to Vault (kv/<env>/postgres-credentials) and the new database URLs to
#      kv/<env>/vehicle-service-secrets and kv/<env>/service-log-service-secrets
#   3. waits until the operator has put the new URLs into the Kubernetes Secrets
#   4. restarts the two services one pod at a time and waits for them
#   5. checks that each role can reach only its own database
# Nothing is printed except key names and PASS/FAIL. Refuses to run twice (the Vault key VEHICLE_DB_PASSWORD
# marks it as done).
#   ./scripts/vault/split-db-roles.sh staging
#   ./scripts/vault/split-db-roles.sh production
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

status=$(kubectl -n "$vns" exec "$pod" -- vault status -format=json 2>/dev/null || true)
sealed=$(printf '%s' "$status" | python3 -c "import sys,json; print(json.load(sys.stdin)['sealed'])" 2>/dev/null || echo "unknown")
[ "$sealed" = "False" ] || { echo "Vault is not ready (sealed: $sealed). Run ./scripts/vault/unseal.sh" >&2; exit 1; }
trap 'kubectl -n "$vns" exec "$pod" -- rm -f /home/vault/.vault-token >/dev/null 2>&1 || true' EXIT
python3 -c "import json,sys; sys.stdout.write(json.load(open(sys.argv[1]))['root_token'])" "$keys" | vin login -no-print -

# kvget PATH -> the key/value JSON of a Vault path
kvget() { v kv get -format=json "kv/$env/$1" | python3 -c "import sys,json; print(json.dumps(json.load(sys.stdin)['data']['data']))"; }

creds=$(kvget postgres-credentials)
if printf '%s' "$creds" | python3 -c "import sys,json; sys.exit(0 if 'VEHICLE_DB_PASSWORD' in json.load(sys.stdin) else 1)"; then
  echo "kv/$env/postgres-credentials already has VEHICLE_DB_PASSWORD: the roles are already split. Nothing was changed."; exit 0
fi
vehicle=$(kvget vehicle-service-secrets); servicelog=$(kvget service-log-service-secrets)
kubectl -n "$ns" get pod postgres-0 >/dev/null 2>&1 || { echo "pod postgres-0 not found in $ns" >&2; exit 1; }

vpw=$(python3 -c "import secrets; print(secrets.token_hex(24))")
spw=$(python3 -c "import secrets; print(secrets.token_hex(24))")

echo "1/5 PostgreSQL: creating vehicle_svc and servicelog_svc, moving ownership"
VEHICLE_PW="$vpw" SERVICELOG_PW="$spw" sh scripts/db/roles-sql.sh split | pg -d postgres

echo "2/5 Vault: new passwords and URLs"
export VPW="$vpw" SPW="$spw"
newcreds=$(printf '%s' "$creds" | python3 -c "
import sys, json, os
d = json.load(sys.stdin); d['VEHICLE_DB_PASSWORD'] = os.environ['VPW']; d['SERVICELOG_DB_PASSWORD'] = os.environ['SPW']
print(json.dumps(d))")
newveh=$(printf '%s' "$vehicle" | python3 -c "
import sys, json, os
d = json.load(sys.stdin); u = d['VEHICLE_DATABASE_URL']
assert u.startswith('postgresql://core_svc:'), 'unexpected URL form'
rest = u.split('@', 1)[1]
d['VEHICLE_DATABASE_URL'] = 'postgresql://vehicle_svc:' + os.environ['VPW'] + '@' + rest
print(json.dumps(d))")
newslog=$(printf '%s' "$servicelog" | python3 -c "
import sys, json, os
d = json.load(sys.stdin); u = d['SERVICELOG_DATABASE_URL']
assert u.startswith('postgresql://core_svc:'), 'unexpected URL form'
rest = u.split('@', 1)[1]
d['SERVICELOG_DATABASE_URL'] = 'postgresql://servicelog_svc:' + os.environ['SPW'] + '@' + rest
print(json.dumps(d))")
unset VPW SPW vpw spw
printf '%s' "$newveh"   | vin kv put "kv/$env/vehicle-service-secrets" - >/dev/null; echo "      updated kv/$env/vehicle-service-secrets (VEHICLE_DATABASE_URL)"
printf '%s' "$newslog"  | vin kv put "kv/$env/service-log-service-secrets" - >/dev/null; echo "      updated kv/$env/service-log-service-secrets (SERVICELOG_DATABASE_URL)"
printf '%s' "$newcreds" | vin kv put "kv/$env/postgres-credentials" - >/dev/null; echo "      updated kv/$env/postgres-credentials (VEHICLE_DB_PASSWORD, SERVICELOG_DB_PASSWORD added)"
unset creds vehicle servicelog newveh newslog newcreds

echo "3/5 waiting for the operator to update the Kubernetes Secrets (it re-reads Vault every 60 s)"
secret_has() { kubectl -n "$ns" get secret "$1" -o jsonpath="{.data.$2}" 2>/dev/null | base64 -d 2>/dev/null | grep -q "^postgresql://$3:"; }
for _ in $(seq 1 40); do
  secret_has vehicle-service-secrets VEHICLE_DATABASE_URL vehicle_svc && secret_has service-log-service-secrets SERVICELOG_DATABASE_URL servicelog_svc && break
  sleep 5
done
secret_has vehicle-service-secrets VEHICLE_DATABASE_URL vehicle_svc && secret_has service-log-service-secrets SERVICELOG_DATABASE_URL servicelog_svc \
  || { echo "The Secrets did not change within 200 s. Vault is already updated; check the operator (kubectl -n $ns get vaultstaticsecret), then run: kubectl -n $ns rollout restart deployment/vehicle-service deployment/service-log-service" >&2; exit 1; }

echo "4/5 restarting the services"
for d in vehicle-service service-log-service; do
  kubectl -n "$ns" rollout restart "deployment/$d" >/dev/null
  kubectl -n "$ns" rollout status "deployment/$d" --timeout=180s
done

echo "5/5 checks"
fail=0
chk() { # description expected sql
  got=$(pgq "$3" 2>/dev/null || echo "error")
  if [ "$got" = "$2" ]; then echo "PASS  $1"; else echo "FAIL  $1 (got: $got)"; fail=1; fi
}
chk "vehicle_svc owns the vehicle database"         "vehicle_svc"    "select pg_get_userbyid(datdba) from pg_database where datname='vehicle'"
chk "servicelog_svc owns the servicelog database"   "servicelog_svc" "select pg_get_userbyid(datdba) from pg_database where datname='servicelog'"
chk "vehicle_svc cannot connect to servicelog"      "f" "select has_database_privilege('vehicle_svc','servicelog','CONNECT')"
chk "servicelog_svc cannot connect to vehicle"      "f" "select has_database_privilege('servicelog_svc','vehicle','CONNECT')"
chk "auth_svc cannot connect to vehicle"            "f" "select has_database_privilege('auth_svc','vehicle','CONNECT')"
chk "vehicle_svc cannot connect to auth"            "f" "select has_database_privilege('vehicle_svc','auth','CONNECT')"
[ "$fail" -eq 0 ] || { echo "Some checks failed."; exit 1; }
echo "Done. Now run ./scripts/helm/smoke-test.sh $env"
