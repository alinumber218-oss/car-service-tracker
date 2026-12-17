#!/bin/bash
# Gives the Nexus user "publisher" a new random password and stores it where the pipeline needs
# it, without ever printing it:
#   1. sets it in Nexus (needs the Nexus admin password)
#   2. creates or updates the masked CI/CD variable NEXUS_PUBLISHER_PASSWORD in GitLab
#   3. saves a copy in your macOS keychain (service "nexus-publisher"), so you can read it back with
#        security find-generic-password -a publisher -s nexus-publisher -w
# Needs GITLAB_TOKEN (a GitLab token with the api scope) in the environment.
#   ./scripts/nexus/reset-publisher-password.sh
# Anything else that uses the old publisher password stops working.
set -euo pipefail
NEXUS="${NEXUS_URL:-http://ali-devops:8081}"
GITLAB="${GITLAB_URL:-http://ali-devops:8080}"
[ -n "${GITLAB_TOKEN:-}" ] || { echo "GITLAB_TOKEN is not set (read -s GITLAB_TOKEN; export GITLAB_TOKEN)" >&2; exit 1; }
if [ -z "${NEXUS_ADMIN_PASSWORD:-}" ]; then read -r -s -p "Nexus admin password: " NEXUS_ADMIN_PASSWORD; echo; fi

NEW=$(python3 -c "import secrets,string; a=string.ascii_letters+string.digits; print(''.join(secrets.choice(a) for _ in range(32)))")
export NEW

code=$(curl -s -o /dev/null -w "%{http_code}" -u "admin:$NEXUS_ADMIN_PASSWORD" -X PUT \
  -H "Content-Type: text/plain" --data-binary "$NEW" "$NEXUS/service/rest/v1/security/users/publisher/change-password")
[ "$code" = "204" ] || { echo "Nexus refused the change (HTTP $code). Wrong admin password, or no user 'publisher'? Nothing else was changed." >&2; exit 1; }
echo "Nexus: publisher password changed"

body=$(python3 -c 'import json,os; print(json.dumps({"key":"NEXUS_PUBLISHER_PASSWORD","value":os.environ["NEW"],"masked":True,"protected":False}))')
code=$(printf '%s' "$body" | curl -s -o /dev/null -w "%{http_code}" -X POST -H "PRIVATE-TOKEN: $GITLAB_TOKEN" \
  -H "Content-Type: application/json" --data @- "$GITLAB/api/v4/projects/1/variables")
if [ "$code" = "400" ]; then   # already exists: update it
  code=$(printf '%s' "$body" | curl -s -o /dev/null -w "%{http_code}" -X PUT -H "PRIVATE-TOKEN: $GITLAB_TOKEN" \
    -H "Content-Type: application/json" --data @- "$GITLAB/api/v4/projects/1/variables/NEXUS_PUBLISHER_PASSWORD")
fi
case "$code" in
  200|201) echo "GitLab: NEXUS_PUBLISHER_PASSWORD set";;
  *) echo "GitLab refused the variable (HTTP $code). Nexus already has the NEW password; run this script again to try once more." >&2; exit 1;;
esac

if command -v security >/dev/null 2>&1; then
  security add-generic-password -U -a publisher -s nexus-publisher -w "$NEW" && echo "Keychain: saved (service nexus-publisher)"
fi
unset NEW
