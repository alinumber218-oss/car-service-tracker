#!/bin/bash
# End-to-end check of one environment through the Gateway: register a user, log in,
# create a vehicle and list it. Opens a temporary port-forward and closes it again.
#   ./scripts/helm/smoke-test.sh staging
# It leaves one test user and one vehicle in that environment's database.
set -uo pipefail
env="${1:-staging}"
case "$env" in staging|production) ;; *) echo "usage: $0 staging|production" >&2; exit 1;; esac
ns="car-tracker-$env"
host="staging.car-tracker.local"; [ "$env" = production ] && host="car-tracker.local"
port=18888; base="http://localhost:$port"

svc=$(kubectl -n envoy-gateway-system get svc \
  -l "gateway.envoyproxy.io/owning-gateway-namespace=$ns" -o jsonpath='{.items[0].metadata.name}')
[ -n "$svc" ] || { echo "no Gateway proxy service found for $ns"; exit 1; }
kubectl -n envoy-gateway-system port-forward "service/$svc" "$port:80" >/dev/null 2>&1 &
pf=$!
trap 'kill $pf 2>/dev/null || true' EXIT
for _ in $(seq 1 20); do curl -s -o /dev/null "$base/" && break; sleep 1; done

fail=0
# call METHOD PATH [TOKEN] [JSON]  ->  sets $status and $body
call() {
  local method=$1 path=$2 token=${3:-} data=${4:-}
  local args=(-s -w '\n%{http_code}' -X "$method" -H "Host: $host" -H "Content-Type: application/json")
  [ -n "$token" ] && args+=(-H "Authorization: Bearer $token")
  [ -n "$data" ] && args+=(-d "$data")
  local out; out=$(curl "${args[@]}" "$base$path")
  status=$(printf '%s' "$out" | tail -n1); body=$(printf '%s' "$out" | sed '$d')
}
expect() { # label expected
  if [ "$status" = "$2" ]; then echo "PASS  $1 ($status)"; else echo "FAIL  $1: expected $2, got $status"; echo "      $body" | cut -c1-300; fail=1; fi
}

email="smoke-$(date +%s)@example.com"; pw="smoke-test-$RANDOM$RANDOM"
call POST /auth/register "" "{\"email\":\"$email\",\"password\":\"$pw\",\"displayName\":\"Smoke test\"}"
expect "register a user through the gateway" 201

call POST /auth/login "" "{\"email\":\"$email\",\"password\":\"$pw\"}"
expect "log in" 200
token=$(printf '%s' "$body" | python3 -c "import sys,json; print(json.load(sys.stdin)['tokens']['accessToken'])" 2>/dev/null || true)
[ -n "$token" ] || { echo "FAIL  no access token in the login response"; exit 1; }

call POST /vehicles "$token" '{"make":"Test","model":"Smoke","year":2020,"currentMileage":1000}'
expect "create a vehicle (core-service accepts auth-service's token)" 201

call GET /vehicles "$token"
expect "list vehicles" 200
count=$(printf '%s' "$body" | python3 -c "import sys,json; print(len(json.load(sys.stdin)['vehicles']))" 2>/dev/null || echo "?")
echo "      vehicles returned: $count"

call GET /vehicles ""
expect "no token is refused" 401

[ "$fail" -eq 0 ] && echo "All checks passed for $env." || { echo "Some checks failed for $env."; exit 1; }
