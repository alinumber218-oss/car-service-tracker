#!/bin/bash
# Sets Vault up for the two environments (sub-step 5d-2). Safe to run again.
#   - a key-value store (version 2) mounted at kv/
#   - one read-only policy per environment:  staging-read, production-read
#   - Kubernetes authentication, and one role per environment that only service accounts of
#     that environment's namespace can use, and only with a token meant for Vault (audience "vault")
# Uses the root token from ~/.car-tracker-vault/init.json and removes it from the pod again
# when it finishes.
#   ./scripts/vault/configure.sh
set -euo pipefail
ns=vault; pod=vault-0
keys="${VAULT_KEYS_DIR:-$HOME/.car-tracker-vault}/init.json"
[ -r "$keys" ] || { echo "Cannot read $keys (written by scripts/vault/init.sh)." >&2; exit 1; }

v()   { kubectl -n "$ns" exec "$pod" -- vault "$@"; }
vin() { kubectl -n "$ns" exec -i "$pod" -- vault "$@"; }

status=$(kubectl -n "$ns" exec "$pod" -- vault status -format=json 2>/dev/null || true)
sealed=$(printf '%s' "$status" | python3 -c "import sys,json; print(json.load(sys.stdin)['sealed'])" 2>/dev/null || echo "unknown")
[ "$sealed" = "False" ] || { echo "Vault is not ready (sealed: $sealed). Run ./scripts/vault/unseal.sh first." >&2; exit 1; }

cleanup() { kubectl -n "$ns" exec "$pod" -- rm -f /home/vault/.vault-token >/dev/null 2>&1 || true; }
trap cleanup EXIT

python3 -c "import json,sys; sys.stdout.write(json.load(open(sys.argv[1]))['root_token'])" "$keys" | vin login -no-print -

if v secrets list -format=json | python3 -c "import sys,json; sys.exit(0 if 'kv/' in json.load(sys.stdin) else 1)"; then
  echo "kv/ store exists"
else
  v secrets enable -path=kv -version=2 kv
fi

for env in staging production; do
  vin policy write "$env-read" - <<POLICY
path "kv/data/$env/*" {
  capabilities = ["read"]
}
path "kv/metadata/$env/*" {
  capabilities = ["list", "read"]
}
POLICY
done

if v auth list -format=json | python3 -c "import sys,json; sys.exit(0 if 'kubernetes/' in json.load(sys.stdin) else 1)"; then
  echo "kubernetes auth exists"
else
  v auth enable kubernetes
fi
kubectl -n "$ns" exec "$pod" -- sh -c 'vault write auth/kubernetes/config kubernetes_host="https://$KUBERNETES_PORT_443_TCP_ADDR:443"'

for env in staging production; do
  v write "auth/kubernetes/role/$env" \
    bound_service_account_names=vault-secrets-sync \
    bound_service_account_namespaces="car-tracker-$env" \
    audience=vault token_policies="$env-read" token_ttl=1h
done

# the account each environment's operator logs in with (the namespaces may not exist yet)
for env in staging production; do
  kubectl get namespace "car-tracker-$env" >/dev/null 2>&1 || kubectl create namespace "car-tracker-$env"
  kubectl -n "car-tracker-$env" get serviceaccount vault-secrets-sync >/dev/null 2>&1 || kubectl -n "car-tracker-$env" create serviceaccount vault-secrets-sync
done

echo "--- policies"; v policy list
echo "--- kubernetes roles"; v list auth/kubernetes/role
