#!/bin/bash
# Unseals Vault with the keys saved by init.sh. Run it after every restart of the Vault
# pod (a sealed Vault serves nothing).
#   ./scripts/vault/unseal.sh
set -euo pipefail
ns=vault; pod=vault-0
file="${VAULT_KEYS_DIR:-$HOME/.car-tracker-vault}/init.json"
[ -r "$file" ] || { echo "Cannot read $file (written by scripts/vault/init.sh)." >&2; exit 1; }

# "vault status" exits with code 2 while Vault is sealed, so its exit code is ignored and
# only its output is read.
status=$(kubectl -n "$ns" exec "$pod" -- vault status -format=json 2>/dev/null || true)
[ -n "$status" ] || { echo "Cannot reach $pod; is the pod Running? (kubectl -n $ns get pods)" >&2; exit 1; }
sealed=$(printf '%s' "$status" | python3 -c "import sys,json; print(json.load(sys.stdin)['sealed'])")
if [ "$sealed" = "False" ]; then echo "Vault is already unsealed."; exit 0; fi

keys=$(python3 -c "import json,sys; print('\n'.join(json.load(open(sys.argv[1]))['unseal_keys_b64'][:3]))" "$file")
for k in $keys; do
  kubectl -n "$ns" exec "$pod" -- vault operator unseal "$k" >/dev/null
done
kubectl -n "$ns" exec "$pod" -- vault status 2>/dev/null | grep -E "Initialized|Sealed|Version" || true
