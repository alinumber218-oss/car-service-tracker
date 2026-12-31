#!/bin/bash
# Installs (or removes) a macOS LaunchAgent that takes a Vault snapshot every day at 12:15 while you are logged
# in. If the Mac was asleep at that time, macOS runs it when it wakes. Snapshots are skipped, with a note in
# ~/.car-tracker-vault/snapshot-schedule.log, when Vault is sealed.
#   ./scripts/vault/install-snapshot-schedule.sh           install
#   ./scripts/vault/install-snapshot-schedule.sh --remove  remove
#   ./scripts/vault/install-snapshot-schedule.sh --status  show whether it is installed and the last log lines
set -euo pipefail
cd "$(dirname "$0")/../.."
repo="$(pwd)"
label="local.car-tracker.vault-snapshot"
plist="$HOME/Library/LaunchAgents/$label.plist"
logdir="${VAULT_KEYS_DIR:-$HOME/.car-tracker-vault}"

case "${1:-}" in
  --remove)
    launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
    rm -f "$plist"; echo "Removed $label."; exit 0;;
  --status)
    if launchctl print "gui/$(id -u)/$label" >/dev/null 2>&1; then echo "Installed: $label"; else echo "Not installed."; fi
    tail -5 "$logdir/snapshot-schedule.log" 2>/dev/null || echo "(no log yet)"; exit 0;;
  "") ;;
  *) echo "usage: $0 [--remove|--status]" >&2; exit 2;;
esac

mkdir -p "$HOME/Library/LaunchAgents" "$logdir"
REPO="$repo" LABEL="$label" PLIST="$plist" LOGDIR="$logdir" python3 - <<'PY'
import os, plistlib
d = {
    "Label": os.environ["LABEL"],
    "ProgramArguments": ["/bin/bash", os.environ["REPO"] + "/scripts/vault/scheduled-snapshot.sh"],
    "WorkingDirectory": os.environ["REPO"],
    "StartCalendarInterval": {"Hour": 12, "Minute": 15},
    "EnvironmentVariables": {"PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin", "HOME": os.path.expanduser("~")},
    "StandardOutPath": os.environ["LOGDIR"] + "/snapshot-launchd.out",
    "StandardErrorPath": os.environ["LOGDIR"] + "/snapshot-launchd.err",
}
with open(os.environ["PLIST"], "wb") as f: plistlib.dump(d, f)
PY
launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$plist"
echo "Installed $label: daily at 12:15, log in $logdir/snapshot-schedule.log"
echo "Try it now: ./scripts/vault/scheduled-snapshot.sh && tail -3 $logdir/snapshot-schedule.log"
