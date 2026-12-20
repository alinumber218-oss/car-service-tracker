#!/bin/bash
# Closes out milestone 05 (Helm and Vault) in the project history, the docs and the plan:
#  - records the chart publishing, the Helm deploys and the tested Vault restore
#  - marks every history entry of the two milestone work items done, so the sync closes them,
#    closes the milestone and tags v0.5.0
#  - updates docs/VAULT.md (restore was tested), k8s/README.md (Kustomize is legacy) and docs/ROADMAP.md
# Add --with-runner if you also reinstalled the runner chart from the Nexus proxy.
# Safe to run more than once. Run inside the repository, then:
#   git add -A && git commit && push, then ./scripts/history/sync.sh --apply
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
with_runner=0; [ "${1:-}" = "--with-runner" ] && with_runner=1

python3 - <<'PY'
import os, re
done = []

# ---- docs/VAULT.md: backups and restore
p = "docs/VAULT.md"
if os.path.exists(p):
    s = open(p).read()
    section = """
## Backups (5d-5)

```bash
./scripts/vault/snapshot.sh
```

Saves a Raft snapshot (all of Vault's data, encrypted with Vault's own key) to `~/.car-tracker-vault/snapshots/`
with a `.sha256` checksum next to it, and copies both to the VM (`ali-devops-vm`, over the key
`~/.ssh/id_ed25519_vm`). Every copy in or out of the pod is verified with the checksum, because
`kubectl exec` can cut a binary stream short without an error. The newest 14 are kept in each place.
Nothing runs it automatically yet: run it after any change to the secrets.

A snapshot only holds Vault's data. To use it you also need the **original** `init.json` (the unseal
keys and root token), which must be kept elsewhere (password manager and an offline copy), never next to
the snapshots on the VM.

**Restore, tested on 2026-12-19** with `./scripts/vault/restore-test.sh`: it takes a fresh snapshot,
starts a throwaway second Vault, restores the snapshot into it with `vault operator raft snapshot restore
-force`, unseals it with the original keys and compares all staging and production secrets with the live
Vault by fingerprint (all eight were identical). To restore for real on a new cluster: install Vault as
in step 2, run `vault operator init` once, copy the snapshot into the pod, run the restore command with a
root token, then unseal with the keys of the ORIGINAL `init.json`.
"""
    if "## Backups (5d-5)" not in s:
        open(p, "w").write(s.rstrip("\n") + "\n" + section); done.append("VAULT.md section added")
    elif "Restore, tested" not in s:
        s2 = re.sub(r"\n## Backups \(5d-5\)\n.*?(?=\n## |\Z)", "\n" + section.strip("\n") + "\n", s, count=1, flags=re.S)
        open(p, "w").write(s2); done.append("VAULT.md section replaced")

# ---- k8s/README.md: Kustomize is legacy
p = "k8s/README.md"
if os.path.exists(p):
    s = open(p).read()
    if "Superseded by Helm" not in s:
        banner = ("> **Superseded by Helm (step 5).** The services, PostgreSQL and RabbitMQ are now deployed from\n"
                  "> `charts/` with the values in `deploy/` (see docs/HELM.md and docs/ENVIRONMENTS.md); secrets come from\n"
                  "> Vault. The Kustomize files here are kept only for reference and for MinIO, which has no chart yet\n"
                  "> (file storage comes in step 8). Do not deploy from here.\n\n")
        open(p, "w").write(banner + s); done.append("k8s/README.md banner")

# ---- docs/ROADMAP.md
p = "docs/ROADMAP.md"
if os.path.exists(p):
    s = open(p).read(); o = s
    s = re.sub(r"^\| 05 Helm and Vault \|.*$", "| 05 Helm and Vault | The cluster runs with no secrets in Git | v0.5.0 | Done, tagged |", s, count=1, flags=re.M)
    new = """### Step 5, Helm and Vault (milestone 05): done, v0.5.0
- Three charts (`car-service` for each service, `car-infra`, `car-vault-sync`), published to the Nexus Helm
  repository; staging and production in separate namespaces with their own Gateway, databases and Vault paths.
- Gateway API with Envoy Gateway v1.10.1 instead of an Ingress.
- Vault 2.0.3 in the cluster; the Vault Secrets Operator writes the Kubernetes Secrets; no secrets in Git.
- The pipeline deploys with Helm: staging automatically, production by a click.
- Vault snapshots with a restore that was tested (`docs/VAULT.md`).
- Still to do from this step: Vault needs unsealing by hand after every restart; no automatic snapshots;
  MinIO and the old Kustomize files remain until step 8.

"""
    if "### Step 5, Helm and Vault (milestone 05): done" not in s and "### Step 5, Helm and Vault" in s and "### Step 6" in s:
        a = s.index("### Step 5, Helm and Vault"); b = s.index("### Step 6")
        s = s[:a] + new + s[b:]
    if s != o:
        s = re.sub(r"Last updated: [0-9-]+\.", "Last updated: 2026-12-19.", s, count=1)
        open(p, "w").write(s); done.append("ROADMAP.md")
print("docs: " + (", ".join(done) if done else "already up to date"))
PY

python3 - <<'PY'
import json
from pathlib import Path
L = Path("docs/history/ledger.json")
d = json.loads(L.read_text())
issues = {"Create Helm charts and publish them to Nexus", "Move secrets into Vault"}
n = 0
for e in d["entries"]:
    if e.get("issue") in issues and not e.get("done"):
        e["done"] = True; n += 1
if not any(r["tag"] == "v0.5.0" for r in d["releases"]):
    d["releases"].append({"tag": "v0.5.0", "milestone": "05 Helm and Vault", "ref": "main", "prerelease": False,
        "title": "Helm and Vault",
        "note": "Charts for the services, PostgreSQL/RabbitMQ and the Vault sync, published to Nexus; staging and "
                "production run separately behind Gateway API; secrets live in Vault and reach the pods through the "
                "Vault Secrets Operator; the pipeline deploys with Helm (staging automatic, production manual); Vault "
                "snapshots with a tested restore."})
    print("ledger: release v0.5.0 defined")
L.write_text(json.dumps(d, indent=2, ensure_ascii=False) + "\n")
print(f"ledger: {n} earlier entries marked done")
PY

L=docs/history/ledger.json; H="python3 scripts/history/history.py"; M="05 Helm and Vault"
W1="Create Helm charts and publish them to Nexus"; W2="Move secrets into Vault"
has() { grep -q "$1" "$L"; }

has "Charts are packaged and published to Nexus" || $H add --step 05 --milestone "$M" --type feature --date 2026-12-17 \
 --title "Charts are packaged and published to Nexus" \
 --summary "package:charts packages car-service, car-infra and car-vault-sync with helm, and publish:charts uploads them to the Nexus Helm repository helm-hosted with the publisher account (masked CI variable NEXUS_PUBLISHER_PASSWORD). A version is uploaded once: raise version in Chart.yaml to publish a change. The job reports the HTTP code of every request, stops at the first 401, 403 or 429 and may fail without blocking the deploy jobs, which use the charts in the repository. All three charts at 0.1.0 are in Nexus." \
 --why "Charts should be available from the same place as the packages and images." \
 --issue "$W1" --done \
 --file .gitlab-ci.yml --file scripts/nexus/reset-publisher-password.sh --file scripts/ci/pin-digests.py \
 --cmd "you|python3 scripts/ci/pin-digests.py --apply|pins for node, python, postgres, helm and curl images" \
 --cmd "you|./scripts/nexus/reset-publisher-password.sh|new random publisher password in Nexus and GitLab" \
 --problem "The publisher password was typed once at creation and never stored; it had to be reset." \
 --problem "Nexus answered 429 (too many failed logins) after diagnostic requests with an empty password; the first version of the job tried every chart and said nothing about the status, so it failed silently with exit code 22. It now prints the codes and stops at the first refusal." \
 --problem "New digest pins pulled through Nexus timed out until the layers were cached by pulling them once from the Mac." \
 --result "package:charts and publish:charts pass; the three charts are in helm-hosted."

has "The pipeline deploys with Helm" || $H add --step 05 --milestone "$M" --type feature --date 2026-12-17 \
 --title "The pipeline deploys with Helm" \
 --summary "The kubectl deploy jobs (which never ran: they waited for a cluster context variable) are replaced by Helm: deploy-staging runs on main after the scans, deploy-production is a manual job. Both run helm upgrade --install for auth-service and core-service from the commit's own charts, with image.tag set to the commit's short id and a rollback if the migration hook or the rollout fails. scripts/deploy/setup-deployer.sh creates, per environment, a service account ci-deployer with a Role in that namespace only and stores its kubeconfig as the protected, environment-scoped file variable KUBECONFIG_DEPLOY; main is a protected branch. Infrastructure, Vault sync and Gateways stay manual." \
 --why "A commit on main should reach staging without hand-typed helm commands, and production should need a click." \
 --issue "$W1" --done \
 --file .gitlab-ci.yml --file scripts/deploy/setup-deployer.sh --file docs/DEPLOY.md \
 --cmd "you|./scripts/deploy/setup-deployer.sh staging|six permission checks pass" \
 --cmd "you|./scripts/deploy/setup-deployer.sh production|six permission checks pass" \
 --problem "A failing publish job stopped the deploy stage after it; publish:charts may now fail without blocking." \
 --result "deploy-staging and deploy-production both ran from the pipeline and worked."

has "Vault backups, with a restore that was tested" || $H add --step 05 --milestone "$M" --type feature --date 2026-12-19 \
 --title "Vault backups, with a restore that was tested" \
 --summary "scripts/vault/snapshot.sh saves a Raft snapshot with a checksum to the Mac and to the VM over a dedicated ssh key (alias ali-devops-vm: the name ali-devops goes to GitLab's ssh on port 2222). lib-transfer.sh verifies every copy in or out of a pod with sha256 and falls back to base64 and kubectl cp. restore-test.sh restores a fresh snapshot into a throwaway second Vault, unseals it with the original keys from init.json and compares all eight staging and production secrets with the live Vault by fingerprint: all identical. init.json must be kept elsewhere, never next to the snapshots." \
 --why "Vault's data lives in a Docker Desktop volume that a cluster reset would remove." \
 --issue "$W2" --done \
 --file scripts/vault/snapshot.sh --file scripts/vault/lib-transfer.sh --file scripts/vault/restore-test.sh --file docs/VAULT.md \
 --cmd "you|./scripts/vault/snapshot.sh|snapshot on the Mac and the VM" \
 --cmd "you|./scripts/vault/restore-test.sh|restore test passed, 8 of 8 secrets identical" \
 --problem "The first restore test failed with 'unexpected EOF': the snapshot arrived incomplete in the test Vault, because kubectl exec can cut a binary stream short. Copies are now verified by checksum." \
 --problem "Two scripts misread 'vault status' (exit code 2 while sealed) and could never see a sealed Vault; fixed and tested for sealed, open and unreachable." \
 --problem "ssh to ali-devops reached GitLab's ssh (port 2222), which only takes keys; the VM needed its own alias and key." \
 --result "A snapshot plus init.json brings every secret back; backups are manual and Vault must be unsealed by hand after each restart."

if [ "$with_runner" -eq 1 ]; then
has "Runner chart comes from the Nexus proxy" || $H add --step 05 --milestone "$M" --type chore --date 2026-12-19 \
 --title "Runner chart comes from the Nexus proxy" \
 --summary "The GitLab runner release was upgraded from the chart in the Nexus Helm proxy (helm-gitlab-proxy) instead of charts.gitlab.io, same version and values, so every chart now comes through Nexus. The runner's own images (manager and helper) still come from registry.gitlab.com." \
 --why "The plan asked for the runner chart to be installed from Nexus." \
 --issue "$W1" --done \
 --cmd "you|helm upgrade gitlab-runner from the helm-gitlab-proxy repository|same chart version, no pod restart" \
 --result "Runner chart source is Nexus."
fi

$H check && echo "history files are up to date"
python3 - <<'PY'
import json, sys
sys.path.insert(0, "scripts/history")
import history
d = history.load(); st = history.issue_state(d)
plan = json.load(open("scripts/gitlab/plan.json"))
items = [i["title"] for i in plan["issues"] if i["milestone"].startswith("05")]
for t in items: print(("closes     " if st.get(t) else "STAYS OPEN ") + t)
PY
