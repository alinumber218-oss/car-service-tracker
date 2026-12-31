# Changelog

Generated from `docs/history/ledger.json` by `scripts/history/history.py render`. Do not edit by hand.

## 07 Service split and login - in progress

### Added

- **S07-01** Rotate refresh tokens, add logout and rate limiting: Staging and production pass the smoke test; smoke:staging added to the pipeline
- **S07-02** Split vehicle and service-log services: Staging and production run vehicle-service and service-log-service; core-service is removed
- **S07-03** Give each service its own database role: Both environments run with vehicle_svc and servicelog_svc; smoke tests pass

### Changed

- **S07-04** Remove the core-service leftovers: No trace of core-service remains in Vault, PostgreSQL or the charts

## 06 Liquibase - v0.6.0

### Added

- **S06-01** Liquibase changelogs for all three databases: Three databases, one changeset each.
- **S06-02** Migrations run from a Liquibase image as a Helm hook: Staging ran the hook on both services: 'Database is up to date', one recorded changeset per database.

### Changed

- **S06-03** Scanning the migration images: Migration image scans pass; the Java database is cached for the scans.
- **S06-05** The custom migration runner is removed: deploy-staging passes after the removal; Liquibase is the only migration path.

### Fixed

- **S06-04** Image tags made of digits broke the deploy: deploy-staging passes with chart 0.2.1.

### Documentation

- **S06-06** CONTRIBUTING, a changelog and feature flags: No flag is in use yet.

## 05 Helm and Vault - v0.5.0

### Added

- **S05-01** Helm chart for the services, per environment: Chart renders for every service and environment; nothing is installed in the cluster yet.
- **S05-02** Gateway API with Envoy Gateway: GatewayClass eg accepted; both Gateways programmed, each with its own proxy pod. Not yet tested with a route and a real service.
- **S05-03** Infrastructure chart and environment bootstrap: Chart lints and renders; staging Secrets exist.
- **S05-04** Staging runs from the Helm charts: Staging works end to end. Production has not been brought up.
- **S05-05** Vault runs in the cluster: Vault is initialized, unsealed and configured; one Vault serves both environments with separate paths, policies and roles.
- **S05-06** Staging secrets come from Vault: Staging Secrets are managed by the operator from Vault, values unchanged. Production and Raft snapshot backups are still to do.
- **S05-07** Production runs from Helm and Vault: Production works end to end, separate from staging.
- **S05-08** Charts are packaged and published to Nexus: package:charts and publish:charts pass; the three charts are in helm-hosted.
- **S05-09** The pipeline deploys with Helm: deploy-staging and deploy-production both ran from the pipeline and worked.
- **S05-10** Vault backups, with a restore that was tested: A snapshot plus init.json brings every secret back; backups are manual and Vault must be unsealed by hand after each restart.

### Changed

- **S05-11** Runner chart comes from the Nexus proxy: Runner chart source is Nexus.
- **S05-12** Temporary Trivy exception for a busybox finding: Pipeline green with a dated exception.
- **S05-13** Vault: unseal helper and daily snapshot: A manual run saved a snapshot and copied it to the VM; the log is ~/.car-tracker-vault/snapshot-schedule.log.
- **S05-14** The legacy Kustomize deployment is removed: kubectl apply -k k8s/base deploys MinIO only; the removed files are in Git history.

## 04 Runner and pipeline - v0.4.0

### Changed

- **S04-01** Pipeline rewritten and validated by GitLab: Pipeline file valid; the work item stays open until a pipeline passes on a runner.
- **S04-08** All pipeline images come from Nexus: build:* and scan:* pass with every image pulled from Nexus.
- **S04-10** Tool images pinned by digest: All job and tool images are pinned; main pipeline stays green.
- **S04-11** Weekly scan of the images on main: Scheduled scan jobs scan:weekly:* exist; push pipelines are unchanged.

### Added

- **S04-02** Kubernetes GitLab runner installed with Helm: Runner online; jobs are picked up and run.
- **S04-05** GitLab container registry enabled: The project reports the image prefix ali-devops:5050/mygroup/car-service.

### Tests

- **S04-03** First pipeline passes on the runner: Branch pipeline green on the Kubernetes runner.

### Fixed

- **S04-04** Restore k8s manifests and wiki pages deleted by mistake: Manifests back in the repository; kustomize renders the staging overlay.
- **S04-06** Build jobs can push to the registry: Login Succeeded in the build job.
- **S04-07** Trivy scans pass: database cache and dependency fixes: scan:auth-service and scan:core-service pass.
- **S04-09** Deploy jobs wait for a cluster context: main pipeline has no failing job.

## 03 Code fixes and tests - v0.3.0

### Fixed

- **S03-01** Async errors no longer crash the services: Verified by tests and a smoke test of the compiled services.
- **S03-02** Configuration is loaded first and checked at start: Smoke test: the compiled service refuses to start without config and prints which variable is missing.
- **S03-03** RabbitMQ outage no longer breaks requests: 8 unit tests; smoke test with RabbitMQ down: 201 returned, service alive, outage logged once.
- **S03-04** Docker images build from the repository root: Simulated layers pass for both services. A real docker build on the Mac is still to be confirmed.
- **S03-05** Mileage updates are safe, validated; gateway no longer redirects POST: Behaviour changes to know about: DATE format, mileage cap. Check POST /vehicles through the gateway on the Mac.
- **S03-09** core-service tests build shared-types first: core-service: 5 suites, 56 tests pass; publisher.ts now appears in coverage (89%).
- **S03-10** CI image really on Node 24: CI and Dockerfiles use the same Node major version.
- **S03-11** Mobile app: safe error text, missing screens, login kept in the Keychain: Unit tests cover the error text, the token store and the refresh logic; a check on a real Android phone and an iPhone belongs to milestone 09.

### Tests

- **S03-06** Test modules: Jest, supertest and real-PostgreSQL integration tests: All tests green against a real PostgreSQL. Mutation checks confirmed the tests fail when the code is broken.

### Changed

- **S03-07** Node 24 LTS in images and CI, bcryptjs instead of bcrypt: Both services build, lint and pass tests on Node 22 in the sandbox. Node 24 is untested here.

### Documentation

- **S03-08** Change ledger, history sync to GitLab and GitHub: Preview on your servers first; send me any error message (never a token).

## 02 Nexus - v0.2.0

### Changed

- **S02-01** Nexus repositories, realms and accounts: Nexus 3.99 repositories exist and 'check' passed 7 of 7. Community edition limits: 40,000 components and 100,000 requests per day.
- **S02-02** Docker registry login through Nexus: docker login to ali-devops:8082 succeeds on the Mac.
- **S02-03** Point npm, Maven and Docker builds at Nexus: Configuration is in place. Not yet proven end to end: a real docker build and npm install through Nexus on the Mac (step 3a follow-up) and in CI (step 4).

## 01 GitLab planning - v0.1.0

### Changed

- **S01-01** GitLab planning automation: Board, labels, milestones and wiki exist in GitLab project mygroup/car-service.
