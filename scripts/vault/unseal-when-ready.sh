#!/bin/bash
# Waits for the Vault pod to be running after a restart (or after the Mac wakes up) and unseals it with
# scripts/vault/unseal.sh. The keys stay on this Mac (~/.car-tracker-vault/init.json); nothing is stored in
# the cluster.
#   ./scripts/vault/unseal-when-ready.sh            wait up to 10 minutes, unseal once, exit
#   ./scripts/vault/unseal-when-ready.sh --watch    keep running; every 30 seconds unseal if Vault is sealed
#                                                   (leave it in a spare terminal tab; stop with Ctrl-C)
set -uo pipefail
cd "$(dirname "$0")/../.."
ns=vault; pod=vault-0
watch=0; [ "${1:-}" = "--watch" ] && watch=1

phase() { kubectl -n "$ns" get pod "$pod" -o jsonpath='{.status.phase}' 2>/dev/null || true; }
sealed() {
  local st; st=$(kubectl -n "$ns" exec "$pod" -- vault status -format=json 2>/dev/null || true)
  [ -n "$st" ] || { echo unknown; return; }
  printf '%s' "$st" | python3 -c "import sys,json; print('yes' if json.load(sys.stdin)['sealed'] else 'no')" 2>/dev/null || echo unknown
}

once() {
  local waited=0
  until [ "$(phase)" = "Running" ] && [ "$(sealed)" != "unknown" ]; do
    [ "$waited" -ge 600 ] && { echo "Vault did not come up within 10 minutes (kubectl -n $ns get pods)." >&2; return 1; }
    [ $((waited % 30)) -eq 0 ] && echo "waiting for $pod ... (${waited}s)"
    sleep 5; waited=$((waited + 5))
  done
  ./scripts/vault/unseal.sh
}

if [ "$watch" -eq 0 ]; then once; exit $?; fi

echo "Watching Vault. Ctrl-C to stop."
while true; do
  if [ "$(phase)" = "Running" ] && [ "$(sealed)" = "yes" ]; then
    echo "$(date '+%H:%M:%S') Vault is sealed; unsealing"
    ./scripts/vault/unseal.sh || echo "unseal failed; will try again"
  fi
  sleep 30
done
