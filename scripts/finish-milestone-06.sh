#!/bin/bash
# Closes out milestone 06 (Liquibase) in the project history, the docs and the plan:
#  - records the Liquibase work as history entries on the work item "Replace custom migrations with Liquibase"
#  - marks them done (the sync then closes the work item), defines release v0.6.0 and updates docs/ROADMAP.md
# Safe to run more than once. Run inside the repository, then:
#   git add -A && git commit && push, then ./scripts/history/sync.sh --apply
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

python3 - <<'PY'
import json, re, os
from pathlib import Path
# ---- docs/ROADMAP.md
p = "docs/ROADMAP.md"
if os.path.exists(p):
    s = open(p).read(); o = s
    s = re.sub(r"^\| 06 Liquibase \|.*$", "| 06 Liquibase | An empty database is created automatically | v0.6.0 | Done, tagged |", s, count=1, flags=re.M)
    new = """### Step 6, Liquibase (milestone 06): done, v0.6.0
- Formatted-SQL changelogs for all three databases (auth, vehicle, servicelog); databases made by the old runner are adopted without changes.
- One small migration image per service on the vendor Liquibase image (all pulled through Nexus); the PostgreSQL
  driver comes from the Nexus Maven proxy, checksum-pinned, fetched before the build (`scripts/liquibase/fetch-driver.sh`).
- Runs as a Helm pre-upgrade hook in the same chart as the service (chart 0.2.x); finished jobs are kept for their logs.
- `scripts/liquibase/test.sh` proves: empty database, repeat run, adoption of an old database.
- The old Node runner and its SQL are gone (`scripts/migrate.sh` now runs the same images for docker-compose).
- Also fixed on the way: image tags made only of digits were read by Helm as numbers (chart 0.2.1, `--set-string`).
- Still to do: production gets this on the next manual `deploy-production`; the Trivy exception for busybox
  (`.trivyignore`) expires 2027-01-30 and must be removed when the vendor image is rebuilt.

"""
    if "### Step 6, Liquibase (milestone 06): done" not in s and "### Step 6, Liquibase" in s and "### Step 7" in s:
        a = s.index("### Step 6, Liquibase"); b = s.index("### Step 7")
        s = s[:a] + new + s[b:]
    if s != o:
        s = re.sub(r"Last updated: [0-9-]+\.", "Last updated: 2026-12-30.", s, count=1)
        open(p, "w").write(s); print("docs: ROADMAP.md")
    else: print("docs: already up to date")

L = Path("docs/history/ledger.json")
d = json.loads(L.read_text())
n = 0
for e in d["entries"]:
    if e.get("issue") == "Replace custom migrations with Liquibase" and not e.get("done"):
        e["done"] = True; n += 1
if not any(r["tag"] == "v0.6.0" for r in d["releases"]):
    d["releases"].append({"tag": "v0.6.0", "milestone": "06 Liquibase", "ref": "main", "prerelease": False,
        "title": "Liquibase",
        "note": "Database migrations are made with Liquibase: changelogs for all three databases, one migration image "
                "per service built from the vendor image through Nexus, run as a Helm hook before every deploy, "
                "adopting databases made by the old runner. The custom Node migration runner is removed."})
    print("ledger: release v0.6.0 defined")
L.write_text(json.dumps(d, indent=2, ensure_ascii=False) + "\n")
print(f"ledger: {n} earlier entries marked done")
PY

L=docs/history/ledger.json; H="python3 scripts/history/history.py"; M="06 Liquibase"
W="Replace custom migrations with Liquibase"
has() { grep -q "$1" "$L"; }

has "Liquibase changelogs for all three databases" || $H add --step 06 --milestone "$M" --type feature --date 2026-12-27 \
 --title "Liquibase changelogs for all three databases" \
 --summary "The SQL of the old runner became formatted-SQL changesets, byte for byte: services/auth-service/db/changelog (auth-001-init) and services/core-service/db/changelog/{vehicle,servicelog} (vehicle-001-init, servicelog-001-init). Every statement was already repeatable (IF NOT EXISTS, ON CONFLICT), so Liquibase can run the first changeset on a database the old runner created and simply record it: nothing is changed or lost." \
 --why "Migrations need a record of what ran, protection against edited history, and one tool for every environment." \
 --issue "$W" --done \
 --file services/auth-service/db/changelog --file services/core-service/db/changelog \
 --result "Three databases, one changeset each."

has "Migrations run from a Liquibase image as a Helm hook" || $H add --step 06 --milestone "$M" --type feature --date 2026-12-29 \
 --title "Migrations run from a Liquibase image as a Helm hook" \
 --summary "db/liquibase/Dockerfile builds one image per service on the vendor image liquibase/liquibase:5.0.5-alpine (pulled through the Nexus Docker group), with the changelogs and the PostgreSQL driver 42.7.15. Liquibase 5 ships no drivers: scripts/liquibase/fetch-driver.sh downloads the jar from the Nexus Maven proxy and checks its sha256 (pinned in db/liquibase/versions.env) BEFORE the build, so the build needs no network. run-migrations.sh turns postgresql:// URLs into Liquibase settings. The chart (0.2.0) runs the image as the pre-upgrade hook with the commit's tag, as uid 1001, and keeps finished jobs for their logs. CI builds and scans both migration images." \
 --why "The database must be brought up to date automatically and identically before each new version starts." \
 --issue "$W" --done \
 --file db/liquibase/Dockerfile --file db/liquibase/run-migrations.sh --file scripts/liquibase/fetch-driver.sh --file scripts/liquibase/pin-versions.sh --file scripts/liquibase/test.sh --file charts/car-service/templates/migrate-job.yaml --file .gitlab-ci.yml --file docs/LIQUIBASE.md \
 --cmd "you|./scripts/liquibase/test.sh|empty database, repeat run and adoption of an old database all pass" \
 --cmd "you|./scripts/helm/smoke-test.sh staging|all checks pass after the first Liquibase deploy" \
 --problem "The image is liquibase/liquibase in Nexus, not library/liquibase; the wrong path gave empty tag lists and 'invalid reference format'." \
 --problem "Downloading the driver inside the image build failed with '404 Repository not found' for a reason that was never found; the download moved out of the build into fetch-driver.sh." \
 --problem "test.sh had a broken line continuation that made docker buildx report one argument too many." \
 --result "Staging ran the hook on both services: 'Database is up to date', one recorded changeset per database."

has "Scanning the migration images" || $H add --step 06 --milestone "$M" --type chore --date 2026-12-30 \
 --title "Scanning the migration images" \
 --summary "The two migration images are scanned like the service images. The scan found four HIGH CVEs in the Go runtime of lpm (Liquibase's package manager, never used here), which the Dockerfile now deletes, and a busybox CVE-2026-38754 fixed in Alpine but not yet in the vendor image, handled with a dated .trivyignore entry that expires 2027-01-30. Scanning also loads Trivy's 1 GB Java database: scripts/trivy/seed-java-db.sh downloads it once onto both nodes and the scan jobs run with --skip-java-db-update." \
 --why "The migration images carry a JVM and an Alpine base; they get the same checks as the services." \
 --issue "$W" --done \
 --file db/liquibase/Dockerfile --file .trivyignore --file scripts/trivy/seed-java-db.sh --file .gitlab-ci.yml \
 --cmd "you|./scripts/trivy/seed-java-db.sh|Java database on every node" \
 --problem "Scan jobs downloaded the Java database themselves: 20 minutes, blocking every other scan through the trivy-db resource group, and failing with 'unexpected EOF' when the connection dropped." \
 --problem "The first version of the patch checked for the skip flag anywhere in the file, so a commented-out line made it do nothing; it now looks only at active lines." \
 --result "Migration image scans pass; the Java database is cached for the scans."

has "Image tags made of digits broke the deploy" || $H add --step 06 --milestone "$M" --type bug --date 2026-12-30 \
 --title "Image tags made of digits broke the deploy" \
 --summary "A commit whose short id is all digits (20021346) was read by Helm as a number, so the Deployment's image became auth-service:%!s(int64=20021346) and Kubernetes refused it; the release rolled back to the previous version. The pipeline now passes --set-string image.tag and the chart's image helper converts the tag with toString (chart 0.2.1)." \
 --why "About one commit id in 40 contains only digits; the deploy must not depend on luck." \
 --issue "$W" --done \
 --file .gitlab-ci.yml --file charts/car-service/templates/_helpers.tpl --file charts/car-service/Chart.yaml \
 --problem "The migration hook built its tag differently and worked, so only the Deployment failed." \
 --result "deploy-staging passes with chart 0.2.1."

has "The custom migration runner is removed" || $H add --step 06 --milestone "$M" --type chore --date 2026-12-30 \
 --title "The custom migration runner is removed" \
 --summary "services/*/src/db/migrate.ts and services/*/src/db/migrations are deleted: the changelogs are the only copy of the schema. Integration tests build their throw-away databases from the changelog .sql files, the migrate npm script and the Dockerfile step that copied the old SQL are gone, and scripts/migrate.sh (docker-compose development) builds and runs the same migration images on the compose network." \
 --why "Two migration paths would drift apart." \
 --issue "$W" --done \
 --file scripts/migrate.sh --file services/auth-service/src/app.integration.test.ts --file services/core-service/src/app.integration.test.ts --file README.md \
 --cmd "you|python3 remove-old-runner.py|old runner, SQL, npm script and Dockerfile step removed" \
 --cmd "you|npm test --workspace=auth-service --workspace=core-service|9 and 32 tests pass; integration suites skipped without TEST_DATABASE_URL" \
 --result "deploy-staging passes after the removal; Liquibase is the only migration path."

$H check && echo "history files are up to date"
python3 - <<'PY'
import json, sys
sys.path.insert(0, "scripts/history")
import history
d = history.load(); st = history.issue_state(d)
plan = json.load(open("scripts/gitlab/plan.json"))
for i in plan["issues"]:
    if i["milestone"].startswith("06"):
        print(("closes     " if st.get(i["title"]) else "STAYS OPEN ") + i["title"])
PY
