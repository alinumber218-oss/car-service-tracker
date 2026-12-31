#!/bin/bash
# Records the work since v0.6.0 in the history ledger: weekly scan, Vault snapshot schedule and unseal helper,
# the Kustomize removal, CONTRIBUTING / changelog / feature flags. Safe to run twice. Run inside the repository,
# then: git add -A && git commit, push, ./scripts/history/sync.sh --apply
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
L=docs/history/ledger.json; H="python3 scripts/history/history.py"
has() { grep -q "$1" "$L"; }

has "Weekly scan of the images on main" || $H add --step 04 --milestone "04 Runner and pipeline" --type chore --date 2026-12-30 \
 --title "Weekly scan of the images on main" \
 --summary "A pipeline schedule (Mondays 10:00 Pacific, created by scripts/gitlab/create-scan-schedule.sh) scans the four images of main's newest commit after refreshing the vulnerability database; the cached database is used when the refresh fails. Every rule that matched the main branch also excludes scheduled pipelines, so a schedule never builds, publishes or deploys." \
 --why "New vulnerabilities appear in images that have not changed." \
 --file .gitlab-ci.yml --file scripts/gitlab/create-scan-schedule.sh \
 --cmd "you|./scripts/gitlab/create-scan-schedule.sh|schedule created, first run 2027-01-04" \
 --problem "The schedule needs the Mac (the runner) to be awake; jobs wait until it is." \
 --result "Scheduled scan jobs scan:weekly:* exist; push pipelines are unchanged."

has "Vault: unseal helper and daily snapshot" || $H add --step 05 --milestone "05 Helm and Vault" --type chore --date 2026-12-30 \
 --title "Vault: unseal helper and daily snapshot" \
 --summary "unseal-when-ready.sh waits for the Vault pod and unseals it (or, with --watch, unseals whenever Vault is sealed). A macOS LaunchAgent (install-snapshot-schedule.sh) runs scheduled-snapshot.sh daily at 12:15: it takes the usual checksummed snapshot, copies it to the VM, and skips with a log line when the cluster is unreachable or Vault is sealed." \
 --why "Vault needs a manual unseal after every restart and snapshots were only taken by hand." \
 --file scripts/vault/unseal-when-ready.sh --file scripts/vault/scheduled-snapshot.sh --file scripts/vault/install-snapshot-schedule.sh \
 --cmd "you|./scripts/vault/install-snapshot-schedule.sh|LaunchAgent installed" \
 --result "A manual run saved a snapshot and copied it to the VM; the log is ~/.car-tracker-vault/snapshot-schedule.log."

has "The legacy Kustomize deployment is removed" || $H add --step 05 --milestone "05 Helm and Vault" --type chore --date 2026-12-30 \
 --title "The legacy Kustomize deployment is removed" \
 --summary "k8s/ keeps only MinIO (base/minio, base/namespace.yaml, kind-cluster.yaml) until Ceph replaces it in step 8; the Kustomize files for the services, PostgreSQL, RabbitMQ, the Ingress and the staging/production overlays are deleted, together with the scripts that applied them (kubectl apply -k k8s/base). README and the cluster start scripts now point at Helm." \
 --why "Two ways to deploy the same thing drift apart, and the old one no longer matches production." \
 --file k8s/README.md --file k8s/base/kustomization.yaml --file README.md --file scripts/remove-legacy-kustomize.py \
 --cmd "you|python3 scripts/remove-legacy-kustomize.py --apply|Kustomize files and old deploy scripts removed" \
 --result "kubectl apply -k k8s/base deploys MinIO only; the removed files are in Git history."

has "CONTRIBUTING, a changelog and feature flags" || $H add --step 06 --milestone "06 Liquibase" --type docs --date 2026-12-30 \
 --title "CONTRIBUTING, a changelog and feature flags" \
 --summary "CONTRIBUTING.md describes the workflow, history entries, Liquibase and chart rules, secrets handling and feature flags. CHANGELOG.md is a short Keep-a-Changelog summary per release (the detailed one stays generated in docs/history). Feature flags: a features map in the Helm values becomes FEATURE_<NAME> settings in the service ConfigMap and each service has isEnabled('name'); unset means off, and every flag needs an owner and a removal date (chart car-service 0.2.2)." \
 --why "Unfinished work (steps 7 and 8) can reach staging while production stays unchanged, and the working rules are written down." \
 --file CONTRIBUTING.md --file CHANGELOG.md --file charts/car-service/templates/configmap.yaml --file services/auth-service/src/features.ts --file services/core-service/src/features.ts \
 --cmd "you|npm test --workspace=auth-service --workspace=core-service|12 and 35 tests pass" \
 --result "No flag is in use yet."

$H check && echo "history files are up to date"
