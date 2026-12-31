# Roadmap

Last updated: 2026-12-30. The plan lives in GitLab (milestones, work items) and is
generated from `scripts/gitlab/plan.json`. What has already happened is in
`docs/history/` (changelog, commands, one page per step). This page answers two
questions: where are we, and what comes next.

## Where we are

| Milestone | Done when | Tag | Status |
|---|---|---|---|
| 01 GitLab planning | The plan is visible in GitLab | v0.1.0 | Done |
| 02 Nexus | A fresh build downloads through Nexus | v0.2.0 | Done |
| 03 Code fixes and tests | Services build and tests pass | v0.3.0 | Almost: one work item open (mobile fixes) |
| 04 Runner and pipeline | A commit builds and pushes images | v0.4.0 | Done, tagged |
| 05 Helm and Vault | The cluster runs with no secrets in Git | v0.5.0 | Done, tagged |
| 06 Liquibase | An empty database is created automatically | v0.6.0 | Done, tagged |
| 07 Service split and login | Register, add a vehicle and log a service all work | v0.7.0 | Not started |
| 08 Ceph and file service | A receipt photo uploads and downloads | v0.8.0 | Not started |
| 09 Mobile on real phones | The app works on Android and iOS phones | v0.9.0 | Not started |
| 10 Release and documentation | Someone else can follow the docs | v1.0.0 | Not started |

## Done so far

**Step 1, GitLab planning (S01-01).** Script that creates the labels, milestones,
work items and wiki from `plan.json`. Dry run by default, safe to repeat.

**Step 2, Nexus (S02-01 to S02-03).** Repositories for npm, Maven/Gradle and Docker
(proxies, hosted and groups), accounts, Docker login on ports 8082 (pull) and
8083 (push), and npm, Maven and Docker builds pointed at Nexus.

**Step 3, code fixes and tests (S03-01 to S03-09).**
- Async errors no longer crash the services.
- Configuration is loaded and checked before the database pools start.
- A RabbitMQ outage no longer breaks requests.
- Docker images build from the repository root.
- Mileage updates are safe and validated, and the gateway no longer redirects POST.
- Jest, supertest and real-PostgreSQL integration tests: auth-service 26/26,
  core-service 56/56.
- Node 24 LTS in images and CI; bcryptjs replaces the native bcrypt.
- Change ledger with sync to GitLab and GitHub; `core-service` tests build
  `shared-types` first (S03-09, `pretest` script); CI image really on Node 24 (S03-10).

Both GitLab and GitHub now carry the same work items, comments, tags (v0.1.0 at
`b1b3ade`, v0.2.0 at `7894a89`) and wiki.

## Next steps, in order

### Finish step 3 (milestone 03)
- Mobile: show error text safely, add the missing screens (add vehicle, vehicle
  detail, add service log), store tokens securely and refresh them. This is the
  one open work item; when it closes, tag v0.3.0.
- Add S03-09 to the history and run the sync (see `docs/history/README.md`).

### Step 4, runner and pipeline (milestone 04): done, v0.4.0
- Kubernetes GitLab runner installed with Helm (`infra/gitlab-runner/`, `docs/RUNNER.md`).
- Pipeline rewritten and green on `main`: lint, test (against a throwaway PostgreSQL),
  build, scan. The GitLab container registry runs on the VM (port 5050).
- Every image comes through the Nexus Docker group
  (`ali-devops:8081/docker-group/<image>`) and the tool images are pinned by digest
  (`scripts/ci/pin-digests.py`).
- Security findings fixed (Express 4.22.3, npm removed from the production images).
- Deploy jobs wait for a cluster context, so `main` is green before step 5.
- Work items #26 to #30 on GitLab record the problems fixed on the way.

### Step 5, Helm and Vault (milestone 05): done, v0.5.0
- Three charts (`car-service` for each service, `car-infra`, `car-vault-sync`), published to the Nexus Helm
  repository; staging and production in separate namespaces with their own Gateway, databases and Vault paths.
- Gateway API with Envoy Gateway v1.10.1 instead of an Ingress.
- Vault 2.0.3 in the cluster; the Vault Secrets Operator writes the Kubernetes Secrets; no secrets in Git.
- The pipeline deploys with Helm: staging automatically, production by a click.
- Vault snapshots with a restore that was tested (`docs/VAULT.md`).
- Still to do from this step: Vault needs unsealing by hand after every restart; no automatic snapshots;
  MinIO and the old Kustomize files remain until step 8.

### Step 6, Liquibase (milestone 06): done, v0.6.0
- Formatted-SQL changelogs for all three databases (auth, vehicle, servicelog); databases made by the old runner are adopted without changes.
- One small migration image per service on the vendor Liquibase image (all pulled through Nexus); the PostgreSQL
  driver comes from the Nexus Maven proxy, checksum-pinned, fetched before the build (`scripts/liquibase/fetch-driver.sh`).
- Runs as a Helm pre-upgrade hook in the same chart as the service (chart 0.2.x); finished jobs are kept for their logs.
- `scripts/liquibase/test.sh` proves: empty database, repeat run, adoption of an old database.
- The old Node runner and its SQL are gone (`scripts/migrate.sh` now runs the same images for docker-compose).
- Also fixed on the way: image tags made only of digits were read by Helm as numbers (chart 0.2.1, `--set-string`).
- Still to do: production gets this on the next manual `deploy-production`; the Trivy exception for busybox
  (`.trivyignore`) expires 2027-01-30 and must be removed when the vendor image is rebuilt.

### Step 7, service split and login (milestone 07)
- Split vehicle and service-log into separate services, with a defined ownership
  check API and contract tests.
- Refresh token rotation, logout and rate limiting.
- SMS as a secondary login (fake provider first, expiry and rate limits, then pick
  a real provider).
- Face ID and fingerprint unlock that protects the stored refresh token, with a
  password fallback.

### Step 8, Ceph and file service (milestone 08)
- Ceph VM with an S3 gateway (check arm64 images; document that one VM has no
  real redundancy).
- File service for receipts: signed upload and download, credentials from Vault.

### Step 9, mobile on real phones (milestone 09)
- Android: target API 36 or higher, release signing, configurable API address.
- iPhone: upgrade React Native for Xcode 26, a Mac runner, signing and app icon.

### Step 10, release (milestone 10)
- Follow the documentation on a clean setup, fix what is wrong, create v1.0.0.

## Found in review, not yet in a work item

These came out of the project review. Each should become a work item (or a task on
an existing one) before it is forgotten.

| Item | Suggested home |
|---|---|
| Registration answers 409 for an existing email, which lets anyone test which emails are registered | Step 7, auth hardening |
| `CORS_ORIGIN` defaults to `*` | Step 5, with the Helm values |
| Dev secrets are hardcoded in `docker-compose.yml` and docs | Step 5, Vault |
| No update or delete for vehicles and service logs; no pagination; no endpoint for `service_log_attachments` | Step 7 |
| A service log does not update `vehicles.current_mileage` or `mileage_history`, so the two can drift | Step 7 |
| `service_log.created` events do not carry `userId` | Before any Reminder service |
| `minio/minio:latest` is not pinned | Step 5, with the Helm values |
| Stale docs: `docs/ARCHITECTURE.md`, `README.md` (mobile native folders) | Step 10 |
| GitHub's release API rejects short commit hashes (releases now use the branch name `main`) | Use a full SHA or `main` in the ledger's `releases` |
| Docker Desktop node settings (`kind-nodes-registry.sh`, the `ali-devops` hosts entry, `/var/lib/trivy-cache`, imported helper image) are lost if the cluster is recreated | Step 5, document or automate |
| Build jobs depend on a local copy of the base image (pre-pull and tag) because the build's registry client ignores the daemon's insecure-registry setting; the runner is privileged | Step 5, replace with TLS on Nexus or a rootless builder |
| The runner helper image (`registry.gitlab.com`) and the Trivy database (`mirror.gcr.io`) do not come through Nexus | Step 5 |

## Not scheduled yet

These services were in the original design and are not part of milestones 04 to 10.
Decide after v1.0.0, or move them into the plan.

1. Reminder service: consume `service_log.created`, compute next due date and
   mileage, daily check, publish `reminder.due`.
2. Notification service: device tokens, push through FCM and APNs.
3. PDF/export service: shareable service history report.

## Deferred (phase 2)

OCR receipt scanning, OBD-II mileage sync, family or shared accounts, predictive
maintenance suggestions.

## How to keep this page honest

Change the plan in `scripts/gitlab/plan.json`, record what was done with
`scripts/history/history.py add`, and update the status table above when a
milestone closes.
