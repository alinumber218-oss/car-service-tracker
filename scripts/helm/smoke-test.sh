#!/bin/sh
# End-to-end check of one environment through the Gateway: register a user, log in,
# create a vehicle and list it, then refresh (rotation) and log out.
#   ./scripts/helm/smoke-test.sh staging          from your Mac: opens a temporary port-forward
#   GATEWAY_URL=http://<proxy-service>.envoy-gateway-system.svc.cluster.local \
#     ./scripts/helm/smoke-test.sh staging        from inside the cluster (the pipeline job): no kubectl
# Needs only sh and curl. It leaves one test user and one vehicle in that environment's database.
set -u
env="${1:-staging}"
case "$env" in staging|production) ;; *) echo "usage: $0 staging|production" >&2; exit 1;; esac
ns="car-tracker-$env"
host="staging.car-tracker.local"; [ "$env" = production ] && host="car-tracker.local"
command -v curl >/dev/null 2>&1 || { echo "curl is not installed in this image" >&2; exit 1; }

pf=""
if [ -n "${GATEWAY_URL:-}" ]; then
  base="${GATEWAY_URL%/}"
else
  port=18888; base="http://localhost:$port"
  svc=$(kubectl -n envoy-gateway-system get svc \
    -l "gateway.envoyproxy.io/owning-gateway-namespace=$ns" -o jsonpath='{.items[0].metadata.name}')
  [ -n "$svc" ] || { echo "no Gateway proxy service found for $ns"; exit 1; }
  kubectl -n envoy-gateway-system port-forward "service/$svc" "$port:80" >/dev/null 2>&1 &
  pf=$!
fi
trap '[ -n "$pf" ] && kill "$pf" 2>/dev/null; true' EXIT
i=0
while [ "$i" -lt 20 ]; do
  curl -s -o /dev/null --max-time 3 "$base/" && break
  i=$((i + 1)); sleep 1
done

fail=0
# call METHOD PATH [TOKEN] [JSON]  ->  sets $status and $body
call() {
  method=$1; path=$2; token=${3:-}; data=${4:-}
  set -- -s --max-time 20 -w '\n%{http_code}' -X "$method" -H "Host: $host" -H "Content-Type: application/json"
  [ -n "$token" ] && set -- "$@" -H "Authorization: Bearer $token"
  [ -n "$data" ] && set -- "$@" -d "$data"
  out=$(curl "$@" "$base$path")
  status=$(printf '%s' "$out" | tail -n1)
  body=$(printf '%s' "$out" | sed '$d')
}
expect() { # label expected
  if [ "$status" = "$2" ]; then echo "PASS  $1 ($status)"; else echo "FAIL  $1: expected $2, got ${status:-no answer}"; echo "      $body" | cut -c1-300; fail=1; fi
}
# json_get KEY -> the first string value of KEY in $body
json_get() { printf '%s' "$body" | sed -n 's/.*"'"$1"'" *: *"\([^"]*\)".*/\1/p' | head -n1; }

email="smoke-$(date +%s)-$$@example.com"; pw="smoke-test-$(date +%s)$$"
call POST /auth/register "" "{\"email\":\"$email\",\"password\":\"$pw\",\"displayName\":\"Smoke test\"}"
expect "register a user through the gateway" 201

call POST /auth/login "" "{\"email\":\"$email\",\"password\":\"$pw\"}"
expect "log in" 200
token=$(json_get accessToken); refresh=$(json_get refreshToken)
[ -n "$token" ] || { echo "FAIL  no access token in the login response"; exit 1; }
[ -n "$refresh" ] || { echo "FAIL  no refresh token in the login response"; exit 1; }

call POST /vehicles "$token" '{"make":"Test","model":"Smoke","year":2020,"currentMileage":1000}'
expect "create a vehicle (core-service accepts auth-service's token)" 201

call GET /vehicles "$token"
expect "list vehicles" 200
count=$(printf '%s' "$body" | grep -o '"make"' | wc -l | tr -d ' ')
echo "      vehicles returned: $count"

call GET /vehicles ""
expect "no token is refused" 401

# refresh-token rotation: a refresh token works once; the new one replaces it
call POST /auth/refresh "" "{\"refreshToken\":\"$refresh\"}"
expect "refresh returns a new token pair" 200
new_refresh=$(json_get refreshToken); new_token=$(json_get accessToken)
[ -n "$new_refresh" ] && [ "$new_refresh" != "$refresh" ] \
  && echo "PASS  the refresh token was replaced" || { echo "FAIL  the refresh token was not replaced"; fail=1; }
call POST /auth/refresh "" "{\"refreshToken\":\"$refresh\"}"
expect "the old refresh token is refused" 401
call GET /vehicles "${new_token:-x}"
expect "the new access token works" 200

call POST /auth/logout "" "{\"refreshToken\":\"${new_refresh:-x}\"}"
expect "log out" 204
call POST /auth/refresh "" "{\"refreshToken\":\"${new_refresh:-x}\"}"
expect "a logged-out refresh token is refused" 401

[ "$fail" -eq 0 ] && echo "All checks passed for $env." || { echo "Some checks failed for $env."; exit 1; }
