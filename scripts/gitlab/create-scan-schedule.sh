#!/bin/bash
# Creates the pipeline schedule that runs the weekly scan: Mondays 10:00, Pacific time, on main.
# Needs a GitLab token with the api scope (read here, never printed or stored). Safe to run twice: it does
# nothing if the schedule exists. Change the cron line and time zone below to move it.
#   ./scripts/gitlab/create-scan-schedule.sh
set -euo pipefail
GITLAB_URL="${GITLAB_URL:-http://ali-devops:8080}"
PROJECT="${GITLAB_PROJECT:-mygroup/car-service}"
CRON="${SCAN_CRON:-0 10 * * 1}"
TZ_NAME="${SCAN_TZ:-Pacific Time (US & Canada)}"
DESC="Weekly image scan"
if [ -z "${GITLAB_TOKEN:-}" ]; then read -r -s -p "GitLab token (api scope): " GITLAB_TOKEN; echo; export GITLAB_TOKEN; fi
GITLAB_URL="$GITLAB_URL" PROJECT="$PROJECT" CRON="$CRON" TZ_NAME="$TZ_NAME" DESC="$DESC" python3 - <<'PY'
import json, os, sys, urllib.parse, urllib.request, urllib.error
base = os.environ["GITLAB_URL"].rstrip("/") + "/api/v4"
tok = os.environ["GITLAB_TOKEN"]
def call(method, path, data=None):
    req = urllib.request.Request(base + path, method=method,
        data=None if data is None else urllib.parse.urlencode(data).encode(),
        headers={"PRIVATE-TOKEN": tok})
    try:
        with urllib.request.urlopen(req, timeout=30) as r: return json.load(r)
    except urllib.error.HTTPError as e:
        sys.exit(f"{method} {path} failed: HTTP {e.code} {e.read().decode()[:200]}")
pid = call("GET", "/projects/" + urllib.parse.quote(os.environ["PROJECT"], safe=""))["id"]
for sch in call("GET", f"/projects/{pid}/pipeline_schedules"):
    if sch["description"] == os.environ["DESC"]:
        print(f"exists  schedule '{sch['description']}' ({sch['cron']} {sch['cron_timezone']}), next run {sch.get('next_run_at')}")
        sys.exit(0)
sch = call("POST", f"/projects/{pid}/pipeline_schedules", {"description": os.environ["DESC"], "ref": "main",
    "cron": os.environ["CRON"], "cron_timezone": os.environ["TZ_NAME"], "active": "true"})
print(f"created schedule '{sch['description']}' ({sch['cron']} {sch['cron_timezone']}), next run {sch.get('next_run_at')}")
PY
