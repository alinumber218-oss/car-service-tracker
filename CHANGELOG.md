# Changelog

All notable changes to Car Service Tracker, one section per tagged release, newest first. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the versions follow the milestones in
[docs/ROADMAP.md](docs/ROADMAP.md).

This page is the short, hand-written summary. The detailed record (every change, the commands run, the problems
met) is generated from `docs/history/ledger.json` and lives in [docs/history/CHANGELOG.md](docs/history/CHANGELOG.md)
and `docs/history/steps/`. Do not copy details here: link to them.

## [Unreleased]

### Added
- SMS login (feature flag `sms_login`, on in staging only): link a phone number to an account, then sign in with a
  six-digit code. The SMS provider is a setting (`SMS_PROVIDER`): `fake` for development and staging, `http` for any
  provider with an HTTP API, or a new provider as one small file. See [docs/SMS.md](docs/SMS.md).
- Refresh tokens rotate: every refresh returns a new refresh token and retires the old one; replaying an old one ends
  all sessions of that user. `POST /auth/logout` and `/auth/logout-all`. Rate limits on register, login (also per
  e-mail address) and refresh. The mobile app keeps the new token and logs out on the server too.
- Feature flags: a `features` map in the Helm values becomes `FEATURE_<NAME>` settings, and each service has an
  `isEnabled()` helper. See CONTRIBUTING.md.
- CONTRIBUTING.md and this changelog.
- `smoke:staging` pipeline job: after every staging deploy it registers a user, logs in, creates a vehicle and a
  service log, refreshes and logs out through the Gateway.
- Weekly image scan: a pipeline schedule (Mondays 10:00 Pacific) scans the images of main's newest commit against
  a refreshed vulnerability database; scheduled pipelines never build or deploy.

### Changed
- core-service is split into **vehicle-service** (`/vehicles`, plus the new `GET /vehicles/:id/ownership`) and
  **service-log-service** (`/service-logs`, port 4003). The Service Log Service no longer reads the vehicle database:
  it asks the Vehicle Service, passing on the user's token, and answers 503 if it gets no answer. The contract is in
  `libs/shared-types/src/ownership.ts` and is tested on both sides. Vault paths, Helm releases, migration images and
  pipeline jobs are split the same way; the pipeline removes the old `core-service` release on its next deploy.
- Each service has its own PostgreSQL role (`vehicle_svc`, `servicelog_svc`) instead of the shared `core_svc`, and only
  the owner can connect to a database. `scripts/vault/split-db-roles.sh` converts an existing environment without
  downtime; `scripts/vault/cleanup-core-leftovers.sh` then removes `core_svc`, `CORE_DB_PASSWORD` and the old
  `core-service-secrets` path. New environments get the new roles from the start.


## [0.6.0] - 2026-12-30

### Added
- Liquibase migrations: formatted-SQL changelogs for the auth, vehicle and servicelog databases, one small migration
  image per service, run as a Helm pre-upgrade hook before every deploy.
- `scripts/liquibase/test.sh`: proves that an empty database is created, a repeat run changes nothing and a database
  made by the old runner is adopted.
- `scripts/trivy/seed-java-db.sh`: downloads Trivy's Java database once onto the nodes.
- `scripts/vault/unseal-when-ready.sh`: unseals Vault after a restart.

### Changed
- `scripts/migrate.sh` (docker-compose development) runs the same migration images.
- The migration images are scanned by the pipeline; scans no longer download the Java database themselves.
- Chart `car-service` 0.2.1.

### Fixed
- A commit id made only of digits was read by Helm as a number and broke the deploy; the tag is now always text.

### Removed
- The custom Node migration runner and its SQL files.

## [0.5.0] - 2026-12-19

### Added
- Helm charts for the services, PostgreSQL and RabbitMQ, and the Vault sync, published to the Nexus Helm repository.
- Staging and production in separate namespaces, each with its own Gateway (Gateway API, Envoy Gateway).
- Vault in the cluster with the Vault Secrets Operator: no secrets in Git. Snapshots with a tested restore.
- Pipeline deploys with Helm: staging automatically on `main`, production by a manual job.

### Changed
- The Kustomize files in `k8s/` are legacy (kept for MinIO until step 8).

## [0.4.0] - 2026-12-11

### Added
- GitLab runner on Kubernetes, a rewritten pipeline (lint, test, build, scan), the GitLab container registry.
- Every image is pulled through Nexus and pinned by digest (`scripts/ci/pin-digests.py`).
- Trivy scans with a cached database and a dated, expiring `.trivyignore`.

### Fixed
- Express and base-image vulnerabilities found by the first scans.

## [0.3.0] - 2026-12-30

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

## [0.2.0] - 2026-12

### Added
- Nexus repositories for npm, Maven/Gradle and Docker; builds download through Nexus.

## [0.1.0] - 2026-12

### Added
- GitLab planning: labels, milestones, work items and wiki created from `scripts/gitlab/plan.json`.

[Unreleased]: http://ali-devops:8080/mygroup/car-service/-/compare/v0.6.0...main
[0.6.0]: http://ali-devops:8080/mygroup/car-service/-/compare/v0.5.0...v0.6.0
[0.5.0]: http://ali-devops:8080/mygroup/car-service/-/compare/v0.4.0...v0.5.0
[0.4.0]: http://ali-devops:8080/mygroup/car-service/-/compare/v0.2.0...v0.4.0
