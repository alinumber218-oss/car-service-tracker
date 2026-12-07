# Roadmap

Last updated: 2026-12-07. The plan lives in GitLab (milestones, work items) and is
generated from `scripts/gitlab/plan.json`. What has already happened is in
`docs/history/` (changelog, commands, one page per step). This page answers two
questions: where are we, and what comes next.

## Where we are

| Milestone | Done when | Tag | Status |
|---|---|---|---|
| 01 GitLab planning | The plan is visible in GitLab | v0.1.0 | Done |
| 02 Nexus | A fresh build downloads through Nexus | v0.2.0 | Done |
| 03 Code fixes and tests | Services build and tests pass | v0.3.0 | Almost: one work item open (mobile fixes) |
| 04 Runner and pipeline | A commit builds and pushes images | v0.4.0 | Not started |
| 05 Helm and Vault | The cluster runs with no secrets in Git | v0.5.0 | Not started |
| 06 Liquibase | An empty database is created automatically | v0.6.0 | Not started |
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
  `shared-types` first (S03-09, `pretest` script).

Both GitLab and GitHub now carry the same work items, comments, tags (v0.1.0 at
`b1b3ade`, v0.2.0 at `7894a89`) and wiki.

## Next steps, in order

### Finish step 3 (milestone 03)
- Mobile: show error text safely, add the missing screens (add vehicle, vehicle
  detail, add service log), store tokens securely and refresh them. This is the
  one open work item; when it closes, tag v0.3.0.
- Add S03-09 to the history and run the sync (see `docs/history/README.md`).

### Step 4, runner and pipeline (milestone 04)
- Register a Kubernetes GitLab runner (runner authentication token, installed with
  Helm from Nexus).
- Repair the pipeline: make test jobs build their dependencies (`shared-types`),
  pin CI images by digest, add unit and integration test stages.
- Add `history.py check` as a pipeline job so the generated files cannot go stale.

### Step 5, Helm and Vault (milestone 05)
- A Helm chart per service, replacing the Kustomize overlays in `k8s/`.
- Choose an ingress or Gateway API controller.
- Move secrets into Vault or OpenBao: choose one, deliver secrets to pods, write
  down unseal and backup.

### Step 6, Liquibase (milestone 06)
- Changelogs for every database, PostgreSQL driver from Nexus, run as a Helm job.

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
| `minio/minio:latest` is not pinned | Step 4, with the image pinning |
| Stale docs: `docs/ARCHITECTURE.md`, `README.md` (mobile native folders), old `ROADMAP.md` | Step 10 |
| `step3a-commits.patch`, `APPLY-*.md` in the repo root | Remove once step 3 is merged |
| Release hashes in the ledger are short; GitHub's release API needs full SHAs | Fix `scripts/github/bootstrap.py` before v0.3.0 |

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
