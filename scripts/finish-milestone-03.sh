#!/bin/bash
# Closes out milestone 03 (Code fixes and tests): records the mobile fixes, marks the work item done so the sync
# closes it and the milestone, defines release v0.3.0, and updates docs/ROADMAP.md and CHANGELOG.md.
# Safe to run more than once. Run inside the repository, then:
#   git add -A && git commit && push, then ./scripts/history/sync.sh --apply
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

python3 - <<'PY'
import json, os, re
from pathlib import Path
W = "Fix mobile error rendering, missing screens and token storage"

# ---- docs/ROADMAP.md
p = "docs/ROADMAP.md"
if os.path.exists(p):
    s = open(p).read(); o = s
    s = re.sub(r"^\| 03 Code fixes and tests \|.*$", "| 03 Code fixes and tests | Services build and tests pass | v0.3.0 | Done, tagged |", s, count=1, flags=re.M)
    if s != o: open(p, "w").write(s); print("docs: ROADMAP.md")

# ---- CHANGELOG.md
p = "CHANGELOG.md"
if os.path.exists(p):
    s = open(p).read(); o = s
    if "## [0.3.0]" not in s and "## [0.2.0]" in s:
        sec = """## [0.3.0] - 2026-12-30

Tagged when the last open work item (the mobile fixes) was done; `main` by then also contained milestones 04 to 06.

### Fixed
- Async errors no longer crash the services; configuration is checked at start-up; a RabbitMQ outage no longer
  breaks requests; mileage updates are validated; the gateway no longer redirects POST requests.
- Mobile: server error messages are shown as plain text (an object in a `<Text>` crashed the app), the vehicle list
  handles load errors.

### Added
- Mobile: Register, Vehicle detail (with service history) and Add vehicle screens, and a Log out button.
- Mobile: the refresh token is kept in the iOS Keychain / Android Keystore and the access token is renewed
  automatically; the app opens on the vehicle list when the stored login is still valid.
- Jest and supertest test suites, including integration tests against a real PostgreSQL.

### Changed
- Node 24 LTS in images and CI; bcryptjs instead of bcrypt.

"""
        s = s.replace("## [0.2.0]", sec + "## [0.2.0]", 1)
    s = re.sub(r"\n### Pending\n.*?(?=\n## )", "\n", s, count=1, flags=re.S)
    if "Weekly image scan" not in s:
        s = s.replace("- CONTRIBUTING.md and this changelog.", "- CONTRIBUTING.md and this changelog.\n- Weekly image scan: a pipeline schedule (Mondays 10:00 Pacific) scans the images of main's newest commit against\n  a refreshed vulnerability database; scheduled pipelines never build or deploy.", 1)
    if s != o: open(p, "w").write(s); print("docs: CHANGELOG.md")

# ---- ledger
L = Path("docs/history/ledger.json")
d = json.loads(L.read_text())
n = 0
for e in d["entries"]:
    if e.get("issue") == W and not e.get("done"):
        e["done"] = True; n += 1
if not any(r["tag"] == "v0.3.0" for r in d["releases"]):
    d["releases"].append({"tag": "v0.3.0", "milestone": "03 Code fixes and tests", "ref": "main", "prerelease": False,
        "title": "Code fixes and tests",
        "note": "The services handle errors and configuration safely, build from the repository root and have unit and "
                "integration test suites; the mobile app shows server errors as text, has the missing screens and keeps "
                "its login in the Keychain/Keystore. Tagged on 2026-12-30 when the last work item (the mobile fixes) was "
                "done; main already contained milestones 04 to 06 at that point."})
    print("ledger: release v0.3.0 defined")
L.write_text(json.dumps(d, indent=2, ensure_ascii=False) + "\n")
print(f"ledger: {n} earlier entries marked done")
PY

L=docs/history/ledger.json; H="python3 scripts/history/history.py"; M="03 Code fixes and tests"
W="Fix mobile error rendering, missing screens and token storage"
has() { grep -q "$1" "$L"; }

has "Mobile app: safe error text, missing screens, login kept in the Keychain" || $H add --step 03 --milestone "$M" --type bug --date 2026-12-30 \
 --title "Mobile app: safe error text, missing screens, login kept in the Keychain" \
 --summary "Error text: invalid input comes back from the services as an object (zod's flatten()), and rendering an object in a Text crashes React Native; errorMessage() turns every failure (server text, field errors, timeout, no network, 5xx) into plain text and all screens use it. Screens: Register, Vehicle detail with service history, Add vehicle with validation, and a Log out button; the vehicle list now catches load errors. Login: only the refresh token is stored, in the iOS Keychain / Android Keystore (react-native-keychain), the access token stays in memory; a 401 triggers one shared refresh and a retry, a refused refresh token is deleted and the user is sent to the login screen, a missing network keeps the login; at start-up the app opens on the vehicle list when the stored login still works." \
 --why "The app crashed on validation errors, linked to screens that did not exist and lost the login whenever the access token expired." \
 --issue "$W" --done \
 --file mobile/src/utils/errorMessage.ts --file mobile/src/services/tokenStore.ts --file mobile/src/services/api.ts --file mobile/src/services/authApi.ts --file mobile/src/navigation/AppNavigator.tsx --file mobile/src/screens/RegisterScreen.tsx --file mobile/src/screens/AddVehicleScreen.tsx --file mobile/src/screens/VehicleDetailScreen.tsx --file mobile/jest.setup.js \
 --cmd "you|npm install react-native-keychain@^9.2.2 (in mobile/)|dependency added through Nexus" \
 --cmd "you|npm test, npx tsc --noEmit, npm run lint (in mobile/)|14 tests pass, no type errors, no lint findings" \
 --problem "The first npm install failed with 401: the shell had no NEXUS_NPM_TOKEN set." \
 --problem "Not yet tried on a device or emulator: the native Keychain module (pod install on iOS) and the screens were only exercised by tests." \
 --result "Unit tests cover the error text, the token store and the refresh logic; a check on a real Android phone and an iPhone belongs to milestone 09."

$H check && echo "history files are up to date"
python3 - <<'PY'
import json, sys
sys.path.insert(0, "scripts/history")
import history
d = history.load(); st = history.issue_state(d)
plan = json.load(open("scripts/gitlab/plan.json"))
for i in plan["issues"]:
    if i["milestone"].startswith("03"):
        print(("closes     " if st.get(i["title"]) else "STAYS OPEN ") + i["title"])
PY
