#!/bin/bash
# Run by the macOS scheduler (see install-snapshot-schedule.sh): takes a Vault snapshot if the cluster is up and
# Vault is unsealed, otherwise logs why it skipped and exits 0 (a sleeping Mac or a sealed Vault is not an error).
# Everything it says goes to ~/.car-tracker-vault/snapshot-schedule.log. No secrets are written there.
set -uo pipefail
cd "$(dirname "$0")/../.."
log="${VAULT_KEYS_DIR:-$HOME/.car-tracker-vault}/snapshot-schedule.log"
mkdir -p "$(dirname "$log")"
say() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$log"; }

st=$(kubectl -n vault exec vault-0 -- vault status -format=json 2>/dev/null || true)
if [ -z "$st" ]; then say "skipped: cannot reach vault-0 (cluster down or Mac just woke up)"; exit 0; fi
sealed=$(printf '%s' "$st" | python3 -c "import sys,json; print(json.load(sys.stdin)['sealed'])" 2>/dev/null || echo unknown)
if [ "$sealed" != "False" ]; then say "skipped: Vault is sealed (run ./scripts/vault/unseal.sh, then ./scripts/vault/scheduled-snapshot.sh)"; exit 0; fi

say "starting snapshot"
if out=$(./scripts/vault/snapshot.sh 2>&1); then
  say "ok: $(printf '%s' "$out" | tail -1)"
else
  say "FAILED: $(printf '%s' "$out" | tail -3 | tr '\n' ' ')"
  exit 1
fi
