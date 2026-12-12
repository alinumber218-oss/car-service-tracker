#!/bin/sh
# Lints and renders the chart for every service and environment. Needs only Helm.
#   ./scripts/helm/check.sh            lint and render all four combinations
#   ./scripts/helm/check.sh show       also print one rendered manifest (auth-service, staging)
set -eu
cd "$(dirname "$0")/../.."
command -v helm >/dev/null || { echo "helm is not installed (brew install helm)"; exit 1; }
fail=0
for svc in auth-service core-service; do
  for env in staging production; do
    echo "== $svc / $env"
    vals="-f deploy/$svc/values.yaml -f deploy/$svc/values-$env.yaml --set image.tag=check"
    helm lint charts/car-service $vals || fail=1
    out=$(mktemp)
    if helm template "$svc" charts/car-service -n "car-tracker-$env" $vals > "$out"; then
      kinds=$(grep -c '^kind:' "$out" || true)
      echo "rendered $kinds objects"
      [ "${1:-}" = "show" ] && [ "$svc" = "auth-service" ] && [ "$env" = "staging" ] && cat "$out"
    else
      fail=1
    fi
    rm -f "$out"
  done
done
[ "$fail" -eq 0 ] && echo "All checks passed." || { echo "Some checks failed."; exit 1; }
