#!/bin/bash
# Copies the five Secrets an environment already has into Vault, with the SAME values, so the
# running database keeps working (its role passwords cannot change by writing to Vault).
# After this, Vault is the source of truth; the operator keeps the Secrets in step with it.
#   ./scripts/vault/import-from-k8s.sh staging
# A path that already exists in Vault is skipped; --force overwrites it with the Secret's
# current value (careful: that undoes later changes made in Vault). Only key names are printed.
set -euo pipefail
env="${1:-}"; force=0; [ "${2:-}" = "--force" ] && force=1
case "$env" in staging|production) ;; *) echo "usage: $0 staging|production [--force]" >&2; exit 1;; esac
ns="car-tracker-$env"; vns=vault; pod=vault-0
names="postgres-credentials rabbitmq-credentials auth-service-secrets vehicle-service-secrets service-log-service-secrets"
keys="${VAULT_KEYS_DIR:-$HOME/.car-tracker-vault}/init.json"
[ -r "$keys" ] || { echo "Cannot read $keys" >&2; exit 1; }
v()   { kubectl -n "$vns" exec "$pod" -- vault "$@"; }
vin() { kubectl -n "$vns" exec -i "$pod" -- vault "$@"; }

for n in $names; do
  kubectl -n "$ns" get secret "$n" >/dev/null 2>&1 || { echo "Secret $n does not exist in $ns; nothing to import (new environment? use seed-env.sh)." >&2; exit 1; }
done
status=$(kubectl -n "$vns" exec "$pod" -- vault status -format=json 2>/dev/null || true)
sealed=$(printf '%s' "$status" | python3 -c "import sys,json; print(json.load(sys.stdin)['sealed'])" 2>/dev/null || echo "unknown")
[ "$sealed" = "False" ] || { echo "Vault is not ready (sealed: $sealed). Run ./scripts/vault/unseal.sh" >&2; exit 1; }
trap 'kubectl -n "$vns" exec "$pod" -- rm -f /home/vault/.vault-token >/dev/null 2>&1 || true' EXIT
python3 -c "import json,sys; sys.stdout.write(json.load(open(sys.argv[1]))['root_token'])" "$keys" | vin login -no-print -

for n in $names; do
  if [ "$force" -eq 0 ] && v kv get -format=json "kv/$env/$n" >/dev/null 2>&1; then
    echo "skip    kv/$env/$n already exists (--force overwrites it)"; continue
  fi
  json=$(kubectl -n "$ns" get secret "$n" -o json | python3 -c "import sys,json,base64; d=json.load(sys.stdin).get('data') or {}; print(json.dumps({k: base64.b64decode(v).decode() for k, v in d.items()}))")
  names_only=$(printf '%s' "$json" | python3 -c "import sys,json; print(', '.join(sorted(json.load(sys.stdin))))")
  [ -n "$names_only" ] || { echo "Secret $n has no data" >&2; exit 1; }
  printf '%s' "$json" | vin kv put "kv/$env/$n" - >/dev/null
  echo "import  kv/$env/$n  keys: $names_only"
done
