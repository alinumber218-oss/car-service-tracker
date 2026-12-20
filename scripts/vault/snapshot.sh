#!/bin/bash
# Saves a Raft snapshot of Vault (all its data, still encrypted with Vault's own key) to this
# Mac and, if reachable, to the VM, so a reset of the Docker Desktop cluster does not lose the
# secrets. A snapshot is useless without the unseal keys in init.json, so keep init.json
# somewhere else; do not put it next to the snapshots on the VM.
#   ./scripts/vault/snapshot.sh
# Settings (environment variables):
#   VAULT_KEYS_DIR     folder of init.json                       (default ~/.car-tracker-vault)
#   VAULT_SNAP_DIR     where snapshots go on this Mac            (default $VAULT_KEYS_DIR/snapshots)
#   VAULT_BACKUP_HOST  user@host to copy to; "none" to skip      (default ali-devops-vm)
#   VAULT_BACKUP_PATH  folder on that host                       (default /home/ali/devops-lab/backups/vault)
#   VAULT_SNAP_KEEP    how many snapshots to keep in each place  (default 14)
set -euo pipefail
ns=vault; pod=vault-0
dir="${VAULT_KEYS_DIR:-$HOME/.car-tracker-vault}"
keys="$dir/init.json"
snaps="${VAULT_SNAP_DIR:-$dir/snapshots}"
host="${VAULT_BACKUP_HOST:-ali-devops-vm}"
rpath="${VAULT_BACKUP_PATH:-/home/ali/devops-lab/backups/vault}"
keep="${VAULT_SNAP_KEEP:-14}"
[ -r "$keys" ] || { echo "Cannot read $keys" >&2; exit 1; }
vin() { kubectl -n "$ns" exec -i "$pod" -- vault "$@"; }
. "$(dirname "$0")/lib-transfer.sh"

status=$(kubectl -n "$ns" exec "$pod" -- vault status -format=json 2>/dev/null || true)
sealed=$(printf '%s' "$status" | python3 -c "import sys,json; print(json.load(sys.stdin)['sealed'])" 2>/dev/null || echo "unknown")
[ "$sealed" = "False" ] || { echo "Vault is not ready (sealed: $sealed). Run ./scripts/vault/unseal.sh" >&2; exit 1; }

cleanup() { kubectl -n "$ns" exec "$pod" -- rm -f /home/vault/.vault-token /tmp/vault.snap >/dev/null 2>&1 || true; }
trap cleanup EXIT
python3 -c "import json,sys; sys.stdout.write(json.load(open(sys.argv[1]))['root_token'])" "$keys" | vin login -no-print -

umask 077
mkdir -p "$snaps"
name="vault-$(date +%Y%m%d-%H%M%S).snap"
vin operator raft snapshot save /tmp/vault.snap >/dev/null
if ! pull_file "$ns" "$pod" /tmp/vault.snap "$snaps/$name"; then
  echo "Could not copy the snapshot out of the pod intact (three methods tried); nothing was kept." >&2
  rm -f "$snaps/$name"; exit 1
fi
echo "$PULL_SHA  $name" > "$snaps/$name.sha256"
size=$(wc -c < "$snaps/$name" | tr -d ' ')
[ "$size" -gt 1000 ] || { echo "Snapshot is only $size bytes; something went wrong." >&2; rm -f "$snaps/$name"; exit 1; }
echo "saved   $snaps/$name ($size bytes)"

# keep the newest $keep snapshots on this Mac
ls -1t "$snaps"/vault-*.snap 2>/dev/null | tail -n +"$((keep + 1))" | while read -r old; do rm -f "$old" "$old.sha256"; echo "removed $old"; done

if [ "$host" != "none" ]; then
  if ssh -o BatchMode=yes -o ConnectTimeout=8 "$host" "mkdir -p '$rpath'" 2>/dev/null \
     && scp -q -o BatchMode=yes -o ConnectTimeout=8 "$snaps/$name" "$snaps/$name.sha256" "$host:$rpath/" 2>/dev/null; then
    echo "copied  $host:$rpath/$name"
    ssh -o BatchMode=yes "$host" "ls -1t '$rpath'/vault-*.snap | tail -n +$((keep + 1)) | xargs -r rm -f; cd '$rpath' && for c in *.sha256; do [ -e \"\${c%.sha256}\" ] || rm -f \"\$c\"; done" 2>/dev/null || true
  else
    echo "WARNING: could not copy to $host (ssh without a password failed). The snapshot is only on this Mac." >&2
  fi
fi
