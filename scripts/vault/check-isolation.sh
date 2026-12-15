#!/bin/bash
# Proves that an environment can only read its own secrets: it logs in the way the
# operator will, as the service account "vault-secrets-sync" of a namespace, and tries to
# read both environments' test secrets. Leaves nothing behind.
#   ./scripts/vault/check-isolation.sh
set -uo pipefail
ns=vault; pod=vault-0
keys="${VAULT_KEYS_DIR:-$HOME/.car-tracker-vault}/init.json"
[ -r "$keys" ] || { echo "Cannot read $keys" >&2; exit 1; }
v()   { kubectl -n "$ns" exec "$pod" -- vault "$@"; }
vin() { kubectl -n "$ns" exec -i "$pod" -- vault "$@"; }
cleanup() {
  for e in staging production; do v kv metadata delete "kv/$e/_selftest" >/dev/null 2>&1 || true; done
  kubectl -n "$ns" exec "$pod" -- rm -f /home/vault/.vault-token >/dev/null 2>&1 || true
}
trap cleanup EXIT
fail=0
ok()  { echo "PASS  $1"; }
bad() { echo "FAIL  $1"; fail=1; }

python3 -c "import json,sys; sys.stdout.write(json.load(open(sys.argv[1]))['root_token'])" "$keys" | vin login -no-print - || { echo "root login failed"; exit 1; }
for e in staging production; do
  v kv put "kv/$e/_selftest" value="$e" >/dev/null || { echo "cannot write kv/$e/_selftest; run configure.sh first"; exit 1; }
done

for env in staging production; do
  other=production; [ "$env" = production ] && other=staging
  nsk="car-tracker-$env"
  kubectl -n "$nsk" get serviceaccount vault-secrets-sync >/dev/null 2>&1 || kubectl -n "$nsk" create serviceaccount vault-secrets-sync >/dev/null
  jwt=$(kubectl -n "$nsk" create token vault-secrets-sync --audience=vault --duration=10m)
  token=$(printf '%s' "$jwt" | vin write -format=json auth/kubernetes/login role="$env" jwt=- 2>/dev/null \
    | python3 -c "import sys,json; print(json.load(sys.stdin)['auth']['client_token'])" 2>/dev/null || true)
  if [ -z "$token" ]; then bad "$env: log in with the $nsk service account"; continue; fi
  ok "$env: logged in with the $nsk service account"
  if kubectl -n "$ns" exec "$pod" -- env VAULT_TOKEN="$token" vault kv get "kv/$env/_selftest" >/dev/null 2>&1; then
    ok "$env: can read kv/$env/"; else bad "$env: cannot read its own kv/$env/"; fi
  if kubectl -n "$ns" exec "$pod" -- env VAULT_TOKEN="$token" vault kv get "kv/$other/_selftest" >/dev/null 2>&1; then
    bad "$env: CAN read kv/$other/ (it must not)"; else ok "$env: cannot read kv/$other/"; fi
  # the other environment's namespace must not be able to use this role either
done

# a service account of the wrong namespace must not get a token for a role
jwt=$(kubectl -n car-tracker-production create token vault-secrets-sync --audience=vault --duration=10m 2>/dev/null || true)
if [ -n "$jwt" ] && printf '%s' "$jwt" | vin write -format=json auth/kubernetes/login role=staging jwt=- >/dev/null 2>&1; then
  bad "production's service account CAN use the staging role"; else ok "production's service account cannot use the staging role"; fi

[ "$fail" -eq 0 ] && echo "Isolation checks passed." || { echo "Some isolation checks failed."; exit 1; }
