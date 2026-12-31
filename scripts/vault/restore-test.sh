#!/bin/bash
# Proves that a Vault snapshot can really be restored: it takes a fresh snapshot, starts a THROWAWAY
# second Vault in the namespace vault-restore-test, restores the snapshot into it, unseals it with the
# ORIGINAL keys (from init.json) and compares every staging and production secret with the live Vault
# by fingerprint (no value is printed). It never touches the running Vault, and it removes the
# throwaway Vault when it finishes.
#   ./scripts/vault/restore-test.sh            test, then clean up
#   ./scripts/vault/restore-test.sh --keep     leave the test Vault running to look at it
set -uo pipefail
keep=0; [ "${1:-}" = "--keep" ] && keep=1
cd "$(dirname "$0")/../.."
dir="${VAULT_KEYS_DIR:-$HOME/.car-tracker-vault}"; keys="$dir/init.json"; snaps="${VAULT_SNAP_DIR:-$dir/snapshots}"
tns=vault-restore-test; rel=vault-restore; tpod="$rel-0"; lns=vault; lpod=vault-0
chart_version="${VAULT_CHART_VERSION:-0.34.0}"
[ -r "$keys" ] || { echo "Cannot read $keys" >&2; exit 1; }
command -v helm >/dev/null || { echo "helm is not installed" >&2; exit 1; }

lv()  { kubectl -n "$lns" exec "$lpod" -- vault "$@"; }
lvin(){ kubectl -n "$lns" exec -i "$lpod" -- vault "$@"; }
tv()  { kubectl -n "$tns" exec "$tpod" -- vault "$@"; }
tvin(){ kubectl -n "$tns" exec -i "$tpod" -- vault "$@"; }
. "$(dirname "$0")/lib-transfer.sh"
sealed_state() { # namespace pod -> True | False | unknown
  local out; out=$(kubectl -n "$1" exec "$2" -- vault status -format=json 2>/dev/null || true)
  printf '%s' "$out" | python3 -c "import sys,json; print(json.load(sys.stdin)['sealed'])" 2>/dev/null || echo unknown
}
json_field() { python3 -c "import sys,json; d=json.load(sys.stdin); print(d$1)"; }

cleanup() {
  kubectl -n "$lns" exec "$lpod" -- rm -f /home/vault/.vault-token >/dev/null 2>&1 || true
  if [ "$keep" -eq 0 ]; then
    echo "--- cleaning up"
    helm uninstall "$rel" -n "$tns" >/dev/null 2>&1 || true
    kubectl delete namespace "$tns" --wait=false >/dev/null 2>&1 || true
  else
    echo "--- --keep: the test Vault stays. Remove it with: helm uninstall $rel -n $tns; kubectl delete namespace $tns"
  fi
}
trap cleanup EXIT
fail=0; ok() { echo "PASS  $1"; }; bad() { echo "FAIL  $1"; fail=1; }

echo "--- 1. a fresh snapshot of the live Vault"
./scripts/vault/snapshot.sh || { echo "snapshot failed"; exit 1; }
snap=$(ls -1t "$snaps"/vault-*.snap | head -n 1)
[ -n "$snap" ] || { echo "no snapshot found in $snaps"; exit 1; }
ok "snapshot $(basename "$snap") ($(wc -c < "$snap" | tr -d ' ') bytes)"

echo "--- 2. a throwaway second Vault ($tns)"
kubectl get namespace "$tns" >/dev/null 2>&1 && { echo "Namespace $tns already exists; remove it first: kubectl delete namespace $tns" >&2; exit 1; }
helm upgrade --install "$rel" hashicorp/vault -n "$tns" --create-namespace --version "$chart_version" \
  -f infra/vault/values.yaml >/dev/null || { echo "helm install failed"; exit 1; }
for _ in $(seq 1 60); do
  phase=$(kubectl -n "$tns" get pod "$tpod" -o jsonpath='{.status.phase}' 2>/dev/null || true)
  [ "$phase" = "Running" ] && break; sleep 5
done
[ "$phase" = "Running" ] || { echo "the test Vault pod did not start (kubectl -n $tns describe pod $tpod)"; exit 1; }
sleep 5
init=$(kubectl -n "$tns" exec "$tpod" -- vault operator init -key-shares=1 -key-threshold=1 -format=json) || { echo "init failed"; exit 1; }
tkey=$(printf '%s' "$init" | json_field "['unseal_keys_b64'][0]")
troot=$(printf '%s' "$init" | json_field "['root_token']")
tv operator unseal "$tkey" >/dev/null || { echo "unseal of the test Vault failed"; exit 1; }
ok "test Vault initialized with its own throwaway key and unsealed"

echo "--- 3. restore the snapshot into it"
printf '%s' "$troot" | tvin login -no-print - || { echo "login to the test Vault failed"; exit 1; }
if [ -r "$snap.sha256" ] && [ "$(cut -d' ' -f1 "$snap.sha256")" != "$(shasum -a 256 "$snap" | cut -d' ' -f1)" ]; then
  bad "the snapshot file on this Mac does not match the checksum recorded when it was saved"; exit 1
fi
push_file "$tns" "$tpod" "$snap" /tmp/restore.snap || { bad "could not copy the snapshot into the test Vault intact (three methods tried)"; exit 1; }
ok "snapshot copied into the test Vault, checksum verified"
tv operator raft snapshot restore -force /tmp/restore.snap || { bad "restore command failed"; exit 1; }
ok "restore command accepted"
sleep 8
sealed=$(sealed_state "$tns" "$tpod")
echo "      after the restore the test Vault is sealed: $sealed"
if [ "$sealed" != "False" ]; then
  okeys=$(python3 -c "import json,sys; print('\n'.join(json.load(open(sys.argv[1]))['unseal_keys_b64'][:3]))" "$keys")
  for try in 1 2 3 4 5 6; do
    for k in $okeys; do
      out=$(tv operator unseal "$k" 2>&1) || echo "      unseal attempt $try: $(printf '%s' "$out" | head -3 | tr '\n' ' ')"
    done
    sealed=$(sealed_state "$tns" "$tpod")
    [ "$sealed" = "False" ] && break
    sleep 10
  done
fi
if [ "$sealed" = "False" ]; then
  ok "unsealed with the ORIGINAL keys from init.json"
else
  bad "could not unseal the restored Vault with the original keys (state: $sealed)"
  echo "      status of the test Vault:"; tv status 2>&1 | grep -E "Initialized|Sealed|Total Shares|Threshold|Unseal Progress|Storage Type" | sed 's/^/        /'
  echo "      run again with --keep to look at it: kubectl -n $tns exec $tpod -- vault status"
  exit 1
fi

echo "--- 4. compare the restored secrets with the live Vault (fingerprints only)"
oroot=$(python3 -c "import json,sys; sys.stdout.write(json.load(open(sys.argv[1]))['root_token'])" "$keys")
printf '%s' "$oroot" | lvin login -no-print - || { echo "login to the live Vault failed"; exit 1; }
printf '%s' "$oroot" | tvin login -no-print - || { bad "the ORIGINAL root token does not work in the restored Vault"; exit 1; }
fp() { # kind path
  if [ "$1" = live ]; then lv kv get -format=json "$2" 2>/dev/null; else tv kv get -format=json "$2" 2>/dev/null; fi \
    | python3 -c "import sys,json,hashlib; d=json.load(sys.stdin)['data']['data']; print(hashlib.sha256(json.dumps(d,sort_keys=True).encode()).hexdigest()[:12], len(d))" 2>/dev/null
}
for env in staging production; do
  for n in postgres-credentials rabbitmq-credentials auth-service-secrets vehicle-service-secrets service-log-service-secrets; do
    a=$(fp live "kv/$env/$n"); b=$(fp test "kv/$env/$n")
    if [ -n "$a" ] && [ "$a" = "$b" ]; then ok "kv/$env/$n identical (${a#* } keys)"; else bad "kv/$env/$n differs or is missing (live: ${a:-none}, restored: ${b:-none})"; fi
  done
done

[ "$fail" -eq 0 ] && echo "Restore test passed: a snapshot plus init.json brings every secret back." || { echo "Restore test FAILED."; exit 1; }
