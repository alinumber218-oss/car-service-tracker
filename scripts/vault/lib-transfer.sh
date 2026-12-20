# Copies files in and out of a pod and VERIFIES them with a checksum, because "kubectl exec" can
# cut a binary stream short without reporting an error. Sourced by snapshot.sh and restore-test.sh.
#   pull_file NAMESPACE POD REMOTE_PATH LOCAL_PATH   copy out of the pod; sets PULL_SHA
#   push_file NAMESPACE POD LOCAL_PATH REMOTE_PATH   copy into the pod
# Each tries: plain exec, then base64 over exec, then kubectl cp; a method counts only if the
# checksum on the other side matches. Returns 1 if none does.

_sha_local()  { shasum -a 256 "$1" 2>/dev/null | cut -d' ' -f1; }
_sha_remote() { kubectl -n "$1" exec "$2" -- sha256sum "$3" 2>/dev/null | cut -d' ' -f1; }

pull_file() {
  local ns=$1 pod=$2 remote=$3 dest=$4 want got
  want=$(_sha_remote "$ns" "$pod" "$remote"); [ -n "$want" ] || { echo "cannot read $remote in $pod" >&2; return 1; }
  kubectl -n "$ns" exec "$pod" -- cat "$remote" > "$dest" 2>/dev/null || true
  got=$(_sha_local "$dest"); [ "$got" = "$want" ] && { PULL_SHA=$want; return 0; }
  echo "      copy out (exec cat) was incomplete, trying base64" >&2
  kubectl -n "$ns" exec "$pod" -- base64 "$remote" 2>/dev/null | base64 --decode > "$dest" 2>/dev/null || true
  got=$(_sha_local "$dest"); [ "$got" = "$want" ] && { PULL_SHA=$want; return 0; }
  echo "      base64 copy was incomplete, trying kubectl cp" >&2
  kubectl cp "$ns/$pod:$remote" "$dest" >/dev/null 2>&1 || true
  got=$(_sha_local "$dest"); [ "$got" = "$want" ] && { PULL_SHA=$want; return 0; }
  return 1
}

push_file() {
  local ns=$1 pod=$2 src=$3 remote=$4 want got
  want=$(_sha_local "$src"); [ -n "$want" ] || { echo "cannot read $src" >&2; return 1; }
  kubectl -n "$ns" exec -i "$pod" -- sh -c "cat > '$remote'" < "$src" 2>/dev/null || true
  got=$(_sha_remote "$ns" "$pod" "$remote"); [ "$got" = "$want" ] && return 0
  echo "      copy in (exec cat) was incomplete, trying base64" >&2
  base64 < "$src" | kubectl -n "$ns" exec -i "$pod" -- sh -c "base64 -d > '$remote'" 2>/dev/null || true
  got=$(_sha_remote "$ns" "$pod" "$remote"); [ "$got" = "$want" ] && return 0
  echo "      base64 copy was incomplete, trying kubectl cp" >&2
  kubectl cp "$src" "$ns/$pod:$remote" >/dev/null 2>&1 || true
  got=$(_sha_remote "$ns" "$pod" "$remote"); [ "$got" = "$want" ] && return 0
  return 1
}
