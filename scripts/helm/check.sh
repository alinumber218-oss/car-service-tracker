#!/bin/sh
# Lints and renders every chart for every environment. Needs only Helm.
#   ./scripts/helm/check.sh            lint and render all combinations
#   ./scripts/helm/check.sh show       also print the rendered staging manifests of auth-service, infra and vault-sync
set -eu
cd "$(dirname "$0")/../.."
command -v helm >/dev/null || { echo "helm is not installed (brew install helm)"; exit 1; }
fail=0
check() { # name chart namespace values...
  name=$1; chart=$2; ns=$3; shift 3
  echo "== $name / $ns"
  helm lint "$chart" "$@" || fail=1
  out=$(mktemp)
  if helm template "$name" "$chart" -n "$ns" "$@" > "$out"; then
    echo "rendered $(grep -c '^kind:' "$out" || true) objects"
    if [ "${SHOW:-}" = "1" ] && [ "$ns" = "car-tracker-staging" ] && { [ "$name" = "auth-service" ] || [ "$name" = "infra" ] || [ "$name" = "vault-sync" ]; }; then cat "$out"; fi
  else
    fail=1
  fi
  rm -f "$out"
}
[ "${1:-}" = "show" ] && SHOW=1
for env in staging production; do
  for svc in auth-service vehicle-service service-log-service; do
    check "$svc" charts/car-service "car-tracker-$env" \
      -f "deploy/$svc/values.yaml" -f "deploy/$svc/values-$env.yaml" --set image.tag=check
  done
  check infra charts/car-infra "car-tracker-$env" -f "deploy/infra/values-$env.yaml"
  check vault-sync charts/car-vault-sync "car-tracker-$env" -f "deploy/vault-sync/values-$env.yaml"
done
[ "$fail" -eq 0 ] && echo "All checks passed." || { echo "Some checks failed."; exit 1; }
