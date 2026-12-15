#!/bin/bash
# Initializes a new Vault ONCE and unseals it. The unseal keys and the root token are saved to
# a file outside the repository (mode 600):
#   ~/.car-tracker-vault/init.json     (override the folder with VAULT_KEYS_DIR)
# Without that file a sealed Vault can never be opened again and its data is lost, so copy
# it to a password manager and to an offline place right away. Never put it in Git.
#   ./scripts/vault/init.sh
set -euo pipefail
ns=vault; pod=vault-0
dir="${VAULT_KEYS_DIR:-$HOME/.car-tracker-vault}"; file="$dir/init.json"

status=$(kubectl -n "$ns" exec "$pod" -- vault status -format=json 2>/dev/null || true)
[ -n "$status" ] || { echo "Cannot reach $pod; is the pod Running? (kubectl -n $ns get pods)" >&2; exit 1; }
initialized=$(printf '%s' "$status" | python3 -c "import sys,json; print(json.load(sys.stdin)['initialized'])")
if [ "$initialized" = "True" ]; then
  echo "Vault is already initialized. To open it use: ./scripts/vault/unseal.sh" >&2; exit 1
fi
[ ! -e "$file" ] || { echo "$file already exists; refusing to overwrite it." >&2; exit 1; }

umask 077
mkdir -p "$dir"
kubectl -n "$ns" exec "$pod" -- vault operator init -key-shares=5 -key-threshold=3 -format=json > "$file"
echo "Saved the 5 unseal keys and the root token to $file"
echo "Back it up NOW (password manager and an offline copy). Never commit it."
"$(dirname "$0")/unseal.sh"
