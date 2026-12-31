#!/bin/bash
# Step 7 (service split): core-service becomes vehicle-service and service-log-service, each with its own
# Vault path holding only what it needs. This copies the values out of kv/<env>/core-service-secrets, so
# the database passwords stay exactly as they are (the database roles cannot change by writing to Vault):
#   kv/<env>/vehicle-service-secrets      VEHICLE_DATABASE_URL, JWT_ACCESS_SECRET
#   kv/<env>/service-log-service-secrets  SERVICELOG_DATABASE_URL, JWT_ACCESS_SECRET, RABBITMQ_URL
# The old path is left alone (the old core-service keeps running until the pipeline removes it). A path that
# already exists is skipped. Only key names are printed, never values.
#   ./scripts/vault/split-core-secrets.sh staging
#   ./scripts/vault/split-core-secrets.sh production
set -euo pipefail
env="${1:-}"
case "$env" in staging|production) ;; *) echo "usage: $0 staging|production" >&2; exit 1;; esac
vns=vault; pod=vault-0
keys="${VAULT_KEYS_DIR:-$HOME/.car-tracker-vault}/init.json"
[ -r "$keys" ] || { echo "Cannot read $keys" >&2; exit 1; }
v()   { kubectl -n "$vns" exec "$pod" -- vault "$@"; }
vin() { kubectl -n "$vns" exec -i "$pod" -- vault "$@"; }

status=$(kubectl -n "$vns" exec "$pod" -- vault status -format=json 2>/dev/null || true)
sealed=$(printf '%s' "$status" | python3 -c "import sys,json; print(json.load(sys.stdin)['sealed'])" 2>/dev/null || echo "unknown")
[ "$sealed" = "False" ] || { echo "Vault is not ready (sealed: $sealed). Run ./scripts/vault/unseal.sh" >&2; exit 1; }
trap 'kubectl -n "$vns" exec "$pod" -- rm -f /home/vault/.vault-token >/dev/null 2>&1 || true' EXIT
python3 -c "import json,sys; sys.stdout.write(json.load(open(sys.argv[1]))['root_token'])" "$keys" | vin login -no-print -

old=$(v kv get -format=json "kv/$env/core-service-secrets" 2>/dev/null) \
  || { echo "kv/$env/core-service-secrets does not exist; nothing to split (a new environment: seed-env.sh already creates the new paths)." >&2; exit 1; }

split() { # target-name key...
  local target=$1; shift
  if v kv get -format=json "kv/$env/$target" >/dev/null 2>&1; then
    echo "skip    kv/$env/$target already exists"; return 0
  fi
  local json
  json=$(printf '%s' "$old" | python3 -c "
import sys, json
data = json.load(sys.stdin)['data']['data']
want = sys.argv[1:]
missing = [k for k in want if k not in data]
if missing:
    sys.exit('core-service-secrets lacks: ' + ', '.join(missing))
print(json.dumps({k: data[k] for k in want}))" "$@")
  printf '%s' "$json" | vin kv put "kv/$env/$target" - >/dev/null
  echo "created kv/$env/$target  keys: $*"
}

split vehicle-service-secrets VEHICLE_DATABASE_URL JWT_ACCESS_SECRET
split service-log-service-secrets SERVICELOG_DATABASE_URL JWT_ACCESS_SECRET RABBITMQ_URL
echo "Next: helm upgrade --install vault-sync charts/car-vault-sync -n car-tracker-$env -f deploy/vault-sync/values-$env.yaml"
