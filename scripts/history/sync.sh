#!/bin/bash
# After every change: record it in the ledger (history.py add ...), then run this.
# It regenerates the history files, then copies the history to GitLab and GitHub.
#
#   GITLAB_TOKEN=... GITHUB_TOKEN=... ./scripts/history/sync.sh            # preview
#   GITLAB_TOKEN=... GITHUB_TOKEN=... ./scripts/history/sync.sh --apply    # do it
#
# Set GITLAB_PROJECT (default mygroup/car-service) and GITHUB_REPO
# (default alinumber218-oss/car-service-tracker) to change the targets.
# Leave a token unset to skip that side.
set -euo pipefail
cd "$(dirname "$0")/../.."
APPLY="${1:-}"
python3 scripts/history/history.py render
python3 scripts/history/history.py check
if [ -n "${GITLAB_TOKEN:-}" ]; then
  python3 scripts/gitlab/bootstrap.py setup   --project "${GITLAB_PROJECT:-mygroup/car-service}" $APPLY
  python3 scripts/gitlab/bootstrap.py history --project "${GITLAB_PROJECT:-mygroup/car-service}" $APPLY
else echo "GITLAB_TOKEN not set - skipping GitLab"; fi
if [ -n "${GITHUB_TOKEN:-}" ]; then
  R="${GITHUB_REPO:-alinumber218-oss/car-service-tracker}"
  python3 scripts/github/bootstrap.py setup   --repo "$R" $APPLY
  python3 scripts/github/bootstrap.py history --repo "$R" $APPLY
  python3 scripts/github/bootstrap.py wiki    --repo "$R" $APPLY
else echo "GITHUB_TOKEN not set - skipping GitHub"; fi
