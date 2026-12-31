# History

What changed, why, and which commands were run. The full text is in `docs/history/` in the repository.

## 07 Service split and login (in progress)

### S07-01 Rotate refresh tokens, add logout and rate limiting

*2026-12-30 · Added · milestone 07 Service split and login · work item: Rotate refresh tokens, add logout and rate limiting*

Each refresh token now works once and /auth/refresh returns a new pair. Replaying a retired token after 30 seconds ends all sessions of that user. Added POST /auth/logout and /auth/logout-all, and in-memory rate limits per pod (register/login per address, failed logins per e-mail, refresh per address). The mobile app stores the new refresh token and tells the server on logout. The smoke test now covers refresh and logout, and a smoke:staging job runs it after every staging deploy.

**Why:** A stolen refresh token used to stay valid for 30 days, and there was no logout or brute-force protection.

**Files**

- `services/auth-service/src/routes/auth.ts`
- `services/auth-service/src/rateLimits.ts`
- `mobile/src/services/api.ts`
- `scripts/helm/smoke-test.sh`
- `.gitlab-ci.yml`

**Commands**

you ran: auth 43 and core 59 tests pass

```
./scripts/test.sh
```

you ran: all checks passed, including refresh and logout

```
./scripts/helm/smoke-test.sh production
```

**Result:** Staging and production pass the smoke test; smoke:staging added to the pipeline

### S07-02 Split vehicle and service-log services

*2026-12-31 · Added · milestone 07 Service split and login · work item: Split vehicle and service-log services*

core-service is now two services: vehicle-service (/vehicles, GET /vehicles/:id/ownership) and service-log-service (/service-logs). The service-log-service asks the vehicle-service who owns a vehicle, passing on the user's token, and answers 503 if it gets no answer. Each has its own Helm release, migration image, Vault path and pipeline jobs. The deploy job removed the old core-service release after the new ones were healthy.

**Why:** One service owned two databases and read the vehicle tables directly. The split gives each service one database and one API, so the vehicle data can only be reached through its own service.

**Files**

- `libs/shared-types/src/ownership.ts`
- `services/vehicle-service/src/routes/vehicles.ts`
- `services/service-log-service/src/clients/vehicleClient.ts`
- `.gitlab-ci.yml`

**Commands**

you ran: all checks passed, including service logs

```
./scripts/helm/smoke-test.sh staging
```

you ran: all checks passed, including service logs

```
./scripts/helm/smoke-test.sh production
```

**Result:** Staging and production run vehicle-service and service-log-service; core-service is removed

### S07-03 Give each service its own database role

*2026-12-31 · Added · milestone 07 Service split and login*

vehicle-service and service-log-service no longer share the PostgreSQL role core_svc. vehicle_svc owns the vehicle database and servicelog_svc owns servicelog; only the owner can connect to each database, and auth_svc is locked out of the other two. scripts/vault/split-db-roles.sh converted staging and production without downtime: it created the roles, moved ownership, wrote new passwords and URLs to Vault and restarted the services one pod at a time. New environments get the roles from the start (infra chart, seed-env.sh, create-env-secrets.sh).

**Why:** A compromised service pod could have used the shared role to read the other service's database.

**Files**

- `scripts/db/roles-sql.sh`
- `scripts/vault/split-db-roles.sh`
- `charts/car-infra/values.yaml`

**Commands**

you ran: six checks passed

```
./scripts/vault/split-db-roles.sh staging
```

you ran: six checks passed

```
./scripts/vault/split-db-roles.sh production
```

**Result:** Both environments run with vehicle_svc and servicelog_svc; smoke tests pass

### S07-04 Remove the core-service leftovers

*2026-12-31 · Changed · milestone 07 Service split and login*

After the split, scripts/vault/cleanup-core-leftovers.sh dropped the PostgreSQL role core_svc, removed CORE_DB_PASSWORD from kv/<env>/postgres-credentials and deleted kv/<env>/core-service-secrets in staging and production. It checks first that no service uses core_svc, that vault-sync no longer lists the old secret and that nothing is connected as core_svc. car-vault-sync is at 0.1.2 and car-infra at 0.1.1.

**Why:** Unused credentials and an unused role are attack surface and confusing to the next person.

**Files**

- `scripts/vault/cleanup-core-leftovers.sh`
- `charts/car-vault-sync/values.yaml`

**Commands**

you ran: role, key and Vault path removed

```
./scripts/vault/cleanup-core-leftovers.sh production
```

**Result:** No trace of core-service remains in Vault, PostgreSQL or the charts

## 06 Liquibase (v0.6.0)

### S06-01 Liquibase changelogs for all three databases

*2026-12-27 · Added · milestone 06 Liquibase · work item: Replace custom migrations with Liquibase*

The SQL of the old runner became formatted-SQL changesets, byte for byte: services/auth-service/db/changelog (auth-001-init) and services/core-service/db/changelog/{vehicle,servicelog} (vehicle-001-init, servicelog-001-init). Every statement was already repeatable (IF NOT EXISTS, ON CONFLICT), so Liquibase can run the first changeset on a database the old runner created and simply record it: nothing is changed or lost.

**Why:** Migrations need a record of what ran, protection against edited history, and one tool for every environment.

**Files**

- `services/auth-service/db/changelog`
- `services/core-service/db/changelog`

**Result:** Three databases, one changeset each.

### S06-02 Migrations run from a Liquibase image as a Helm hook

*2026-12-29 · Added · milestone 06 Liquibase · work item: Replace custom migrations with Liquibase*

db/liquibase/Dockerfile builds one image per service on the vendor image liquibase/liquibase:5.0.5-alpine (pulled through the Nexus Docker group), with the changelogs and the PostgreSQL driver 42.7.15. Liquibase 5 ships no drivers: scripts/liquibase/fetch-driver.sh downloads the jar from the Nexus Maven proxy and checks its sha256 (pinned in db/liquibase/versions.env) BEFORE the build, so the build needs no network. run-migrations.sh turns postgresql:// URLs into Liquibase settings. The chart (0.2.0) runs the image as the pre-upgrade hook with the commit's tag, as uid 1001, and keeps finished jobs for their logs. CI builds and scans both migration images.

**Why:** The database must be brought up to date automatically and identically before each new version starts.

**Files**

- `db/liquibase/Dockerfile`
- `db/liquibase/run-migrations.sh`
- `scripts/liquibase/fetch-driver.sh`
- `scripts/liquibase/pin-versions.sh`
- `scripts/liquibase/test.sh`
- `charts/car-service/templates/migrate-job.yaml`
- `.gitlab-ci.yml`
- `docs/LIQUIBASE.md`

**Commands**

you ran: empty database, repeat run and adoption of an old database all pass

```
./scripts/liquibase/test.sh
```

you ran: all checks pass after the first Liquibase deploy

```
./scripts/helm/smoke-test.sh staging
```

**Problems and fixes**

- The image is liquibase/liquibase in Nexus, not library/liquibase; the wrong path gave empty tag lists and 'invalid reference format'.
- Downloading the driver inside the image build failed with '404 Repository not found' for a reason that was never found; the download moved out of the build into fetch-driver.sh.
- test.sh had a broken line continuation that made docker buildx report one argument too many.

**Result:** Staging ran the hook on both services: 'Database is up to date', one recorded changeset per database.

### S06-03 Scanning the migration images

*2026-12-30 · Changed · milestone 06 Liquibase · work item: Replace custom migrations with Liquibase*

The two migration images are scanned like the service images. The scan found four HIGH CVEs in the Go runtime of lpm (Liquibase's package manager, never used here), which the Dockerfile now deletes, and a busybox CVE-2026-38754 fixed in Alpine but not yet in the vendor image, handled with a dated .trivyignore entry that expires 2027-01-30. Scanning also loads Trivy's 1 GB Java database: scripts/trivy/seed-java-db.sh downloads it once onto both nodes and the scan jobs run with --skip-java-db-update.

**Why:** The migration images carry a JVM and an Alpine base; they get the same checks as the services.

**Files**

- `db/liquibase/Dockerfile`
- `.trivyignore`
- `scripts/trivy/seed-java-db.sh`
- `.gitlab-ci.yml`

**Commands**

you ran: Java database on every node

```
./scripts/trivy/seed-java-db.sh
```

**Problems and fixes**

- Scan jobs downloaded the Java database themselves: 20 minutes, blocking every other scan through the trivy-db resource group, and failing with 'unexpected EOF' when the connection dropped.
- The first version of the patch checked for the skip flag anywhere in the file, so a commented-out line made it do nothing; it now looks only at active lines.

**Result:** Migration image scans pass; the Java database is cached for the scans.

### S06-04 Image tags made of digits broke the deploy

*2026-12-30 · Fixed · milestone 06 Liquibase · work item: Replace custom migrations with Liquibase*

A commit whose short id is all digits (20021346) was read by Helm as a number, so the Deployment's image became auth-service:%!s(int64=20021346) and Kubernetes refused it; the release rolled back to the previous version. The pipeline now passes --set-string image.tag and the chart's image helper converts the tag with toString (chart 0.2.1).

**Why:** About one commit id in 40 contains only digits; the deploy must not depend on luck.

**Files**

- `.gitlab-ci.yml`
- `charts/car-service/templates/_helpers.tpl`
- `charts/car-service/Chart.yaml`

**Problems and fixes**

- The migration hook built its tag differently and worked, so only the Deployment failed.

**Result:** deploy-staging passes with chart 0.2.1.

### S06-05 The custom migration runner is removed

*2026-12-30 · Changed · milestone 06 Liquibase · work item: Replace custom migrations with Liquibase*

services/*/src/db/migrate.ts and services/*/src/db/migrations are deleted: the changelogs are the only copy of the schema. Integration tests build their throw-away databases from the changelog .sql files, the migrate npm script and the Dockerfile step that copied the old SQL are gone, and scripts/migrate.sh (docker-compose development) builds and runs the same migration images on the compose network.

**Why:** Two migration paths would drift apart.

**Files**

- `scripts/migrate.sh`
- `services/auth-service/src/app.integration.test.ts`
- `services/core-service/src/app.integration.test.ts`
- `README.md`

**Commands**

you ran: old runner, SQL, npm script and Dockerfile step removed

```
python3 remove-old-runner.py
```

you ran: 9 and 32 tests pass; integration suites skipped without TEST_DATABASE_URL

```
npm test --workspace=auth-service --workspace=core-service
```

**Result:** deploy-staging passes after the removal; Liquibase is the only migration path.

### S06-06 CONTRIBUTING, a changelog and feature flags

*2026-12-30 · Documentation · milestone 06 Liquibase*

CONTRIBUTING.md describes the workflow, history entries, Liquibase and chart rules, secrets handling and feature flags. CHANGELOG.md is a short Keep-a-Changelog summary per release (the detailed one stays generated in docs/history). Feature flags: a features map in the Helm values becomes FEATURE_<NAME> settings in the service ConfigMap and each service has isEnabled('name'); unset means off, and every flag needs an owner and a removal date (chart car-service 0.2.2).

**Why:** Unfinished work (steps 7 and 8) can reach staging while production stays unchanged, and the working rules are written down.

**Files**

- `CONTRIBUTING.md`
- `CHANGELOG.md`
- `charts/car-service/templates/configmap.yaml`
- `services/auth-service/src/features.ts`
- `services/core-service/src/features.ts`

**Commands**

you ran: 12 and 35 tests pass

```
npm test --workspace=auth-service --workspace=core-service
```

**Result:** No flag is in use yet.

## 05 Helm and Vault (v0.5.0)

### S05-01 Helm chart for the services, per environment

*2026-12-11 · Added · milestone 05 Helm and Vault · work item: Create Helm charts and publish them to Nexus*

One reusable chart, charts/car-service, installed once per service and environment (auth-service, core-service; staging and production in separate namespaces), with values in deploy/<service>/. It renders a Deployment, Service, ConfigMap, ServiceAccount, a pre-install/pre-upgrade migration hook and a Gateway API HTTPRoute; secrets are read from an existing Secret, never held in the chart. RABBITMQ_URL moved from the ConfigMap into the Secret, CORS_ORIGIN is the environment hostname, and containers run as uid 1000 with a read-only root filesystem.

**Why:** Replace the Kustomize files with per-environment Helm releases, ready for Gateway API and Vault.

**Files**

- `charts/car-service/Chart.yaml`
- `deploy/auth-service/values.yaml`
- `deploy/core-service/values.yaml`
- `docs/HELM.md`
- `scripts/helm/check.sh`

**Commands**

you ran: 4 of 4 lint and render, 6 objects each

```
./scripts/helm/check.sh
```

**Problems and fixes**

- Written without Helm in my sandbox; verified only by your helm lint and helm template.

**Result:** Chart renders for every service and environment; nothing is installed in the cluster yet.

### S05-02 Gateway API with Envoy Gateway

*2026-12-12 · Added · milestone 05 Helm and Vault · work item: Create Helm charts and publish them to Nexus*

Envoy Gateway v1.10.1 (chart gateway-helm-v1.10.1, controller image from the Nexus Docker group) implements the Gateway API. One GatewayClass eg, an EnvoyProxy settings object (proxy image from Nexus, ClusterIP service because Docker Desktop has no load balancer) and one Gateway car-tracker-gateway per environment namespace, which accepts routes only from its own namespace. Chosen from the project's compatibility matrix: v1.10 supports Kubernetes 1.34 to 1.37 and the cluster runs 1.36.4.

**Why:** The services are exposed through HTTPRoute objects instead of an Ingress.

**Files**

- `infra/gateway-api/gatewayclass.yaml`
- `infra/gateway-api/envoyproxy.yaml`
- `infra/gateway-api/gateway-staging.yaml`
- `infra/gateway-api/gateway-production.yaml`
- `docs/GATEWAY.md`

**Commands**

you ran: controller rolled out

```
helm install eg gateway-helm -n envoy-gateway-system --create-namespace
```

you ran: GatewayClass accepted, both Gateways programmed

```
kubectl apply -f infra/gateway-api/
```

**Problems and fixes**

- The chart values key and the EnvoyProxy field names were guesses checked with kubectl explain and a server-side dry run before applying.

**Result:** GatewayClass eg accepted; both Gateways programmed, each with its own proxy pod. Not yet tested with a route and a real service.

### S05-03 Infrastructure chart and environment bootstrap

*2026-12-12 · Added · milestone 05 Helm and Vault · work item: Create Helm charts and publish them to Nexus*

charts/car-infra installs PostgreSQL and RabbitMQ in an environment's namespace. PostgreSQL now has a login role per service (auth_svc for the auth database, core_svc for vehicle and servicelog) instead of one shared all-powerful user, with passwords from a Secret. MinIO and the reminder and notification databases are left out until those services exist (Ceph in step 8). scripts/helm/create-env-secrets.sh creates the four Secrets with matching random passwords until Vault replaces it, and docs/ENVIRONMENTS.md lists the order to bring an environment up.

**Why:** Each environment needs its own database and message broker, with no shared credentials.

**Files**

- `charts/car-infra/Chart.yaml`
- `deploy/infra/values-staging.yaml`
- `scripts/helm/create-env-secrets.sh`
- `docs/ENVIRONMENTS.md`

**Commands**

you ran: infra renders 5 objects in both environments

```
./scripts/helm/check.sh
```

you ran: four Secrets created

```
./scripts/helm/create-env-secrets.sh staging
```

**Problems and fixes**

- Nothing from this chart has been installed yet; the first install is the real test.

**Result:** Chart lints and renders; staging Secrets exist.

### S05-04 Staging runs from the Helm charts

*2026-12-12 · Added · milestone 05 Helm and Vault · work item: Create Helm charts and publish them to Nexus*

The staging namespace runs entirely from the charts: car-infra (PostgreSQL with a role per service, RabbitMQ), then auth-service and core-service with their migration hooks, behind the staging Gateway. scripts/helm/smoke-test.sh goes through the Gateway: it registers a user, logs in, creates a vehicle in core-service with the token auth-service issued, lists it and checks that a request without a token gets 401. All checks pass.

**Why:** Prove the charts, the Gateway API route, the per-service database roles and the shared JWT secret work together before Vault and production.

**Files**

- `scripts/helm/smoke-test.sh`
- `docs/ENVIRONMENTS.md`
- `charts/car-infra/templates/rabbitmq.yaml`
- `.gitignore`

**Commands**

you ran: PostgreSQL and RabbitMQ up

```
helm upgrade --install infra charts/car-infra -n car-tracker-staging
```

you ran: migration hook passed, 2 pods ready

```
helm upgrade --install auth-service charts/car-service -n car-tracker-staging
```

you ran: all checks passed

```
./scripts/helm/smoke-test.sh staging
```

**Problems and fixes**

- RabbitMQ was never ready: the readiness probe runs rabbitmq-diagnostics, which starts an Erlang VM, and Kubernetes allowed it 1 second. timeoutSeconds is now 10.
- Image pulls from the GitLab registry failed with 403: the deploy token only had read_repository. A new token with read_registry was created through the API.
- git add -A committed the downloaded Envoy Gateway chart (about 69000 lines); it was removed and ignored, but stays in the history (about 1 MiB).
- The start-over block in the guide stopped at the first release that did not exist, and my first smoke test used /auth/health, which the Gateway route does not expose; both were corrected.

**Result:** Staging works end to end. Production has not been brought up.

### S05-05 Vault runs in the cluster

*2026-12-13 · Added · milestone 05 Helm and Vault · work item: Move secrets into Vault*

Vault 2.0.3 (chart hashicorp/vault 0.34.0 from the Nexus proxy, image from the Nexus Docker group) in the namespace vault, one server with Raft storage on a volume. scripts/vault/init.sh initializes it once and saves the five unseal keys and the root token to ~/.car-tracker-vault/init.json outside the repository; unseal.sh opens it after a restart. configure.sh creates a version-2 key-value store at kv/, a read-only policy per environment, and Kubernetes authentication with a role per environment that only the vault-secrets-sync service account of that environment's namespace can use, with the audience vault. check-isolation.sh proves it: staging can read kv/staging but not kv/production, the other way round, and production's service account cannot use the staging role.

**Why:** Passwords and keys must not live only in Kubernetes Secrets created by hand.

**Files**

- `infra/vault/values.yaml`
- `scripts/vault/init.sh`
- `scripts/vault/unseal.sh`
- `scripts/vault/configure.sh`
- `scripts/vault/check-isolation.sh`
- `docs/VAULT.md`

**Commands**

you ran: Vault running, sealed

```
helm upgrade --install vault hashicorp/vault -n vault --version 0.34.0
```

you ran: keys saved outside the repository

```
./scripts/vault/init.sh
```

you ran: store, policies, roles

```
./scripts/vault/configure.sh
```

you ran: 7 of 7 pass

```
./scripts/vault/check-isolation.sh
```

**Problems and fixes**

- unseal.sh could never unseal: vault status exits with code 2 while sealed, and the script's pipeline treated that as an error, so Vault stayed sealed for a day. Fixed and tested for sealed, open and unreachable.
- Vault starts sealed after every cluster restart and must be unsealed by hand (no automatic unseal in a lab cluster); the Vault volume survives restarts.

**Result:** Vault is initialized, unsealed and configured; one Vault serves both environments with separate paths, policies and roles.

### S05-06 Staging secrets come from Vault

*2026-12-14 · Added · milestone 05 Helm and Vault · work item: Move secrets into Vault*

The Vault Secrets Operator 2.0.0 (chart from the Nexus proxy) syncs kv/staging/<name> into the four Kubernetes Secrets the charts already read (postgres-credentials, rabbitmq-credentials, auth-service-secrets, core-service-secrets); the charts did not change. charts/car-vault-sync defines the connection, the login (role staging, service account vault-secrets-sync, audience vault) and one VaultStaticSecret per Secret. scripts/vault/import-from-k8s.sh copied the existing values into Vault unchanged, so the running database kept working: the fingerprints of all four Secrets were identical before the import and after the sync. scripts/vault/seed-env.sh creates a new environment's secrets in Vault with matching random passwords.

**Why:** Vault becomes the source of truth for secrets; changes there reach the cluster without touching the charts.

**Files**

- `charts/car-vault-sync/Chart.yaml`
- `deploy/vault-sync/values-staging.yaml`
- `infra/vault/vso-values.yaml`
- `scripts/vault/import-from-k8s.sh`
- `scripts/vault/seed-env.sh`
- `docs/VAULT.md`
- `docs/ENVIRONMENTS.md`

**Commands**

you ran: operator running

```
helm upgrade --install vault-secrets-operator hashicorp/vault-secrets-operator --version 2.0.0
```

you ran: 4 paths imported, key names only

```
./scripts/vault/import-from-k8s.sh staging
```

you ran: 4 VaultStaticSecrets synced and healthy

```
helm upgrade --install vault-sync charts/car-vault-sync -n car-tracker-staging
```

**Problems and fixes**

- My chart set destination.excludeRaw, which the installed operator does not have (it is under destination.transformation); kubectl explain showed it before anything was applied, and a server-side dry run validated the corrected chart.

**Result:** Staging Secrets are managed by the operator from Vault, values unchanged. Production and Raft snapshot backups are still to do.

### S05-07 Production runs from Helm and Vault

*2026-12-14 · Added · milestone 05 Helm and Vault · work item: Create Helm charts and publish them to Nexus*

The production namespace was brought up Vault-first: scripts/vault/seed-env.sh created kv/production/* with random matching passwords, charts/car-vault-sync wrote them into the namespace as the four Secrets, then the infra chart (PostgreSQL with a role per service, RabbitMQ) and auth-service and core-service (3 replicas each) were installed from the charts. The smoke test passes through the production Gateway: register, log in, create and list a vehicle with the token auth-service issued, and a request without a token gets 401.

**Why:** Prove the whole chain on a fresh environment with no Secrets created by hand.

**Commands**

you ran: four paths created in Vault

```
./scripts/vault/seed-env.sh production
```

you ran: four Secrets synced

```
helm upgrade --install vault-sync charts/car-vault-sync -n car-tracker-production
```

you ran: all checks passed

```
./scripts/helm/smoke-test.sh production
```

**Problems and fixes**

- The registry pull token could not be created at first: GITLAB_TOKEN held a wrong token (401) until it was set again.

**Result:** Production works end to end, separate from staging.

### S05-08 Charts are packaged and published to Nexus

*2026-12-17 · Added · milestone 05 Helm and Vault · work item: Create Helm charts and publish them to Nexus*

package:charts packages car-service, car-infra and car-vault-sync with helm, and publish:charts uploads them to the Nexus Helm repository helm-hosted with the publisher account (masked CI variable NEXUS_PUBLISHER_PASSWORD). A version is uploaded once: raise version in Chart.yaml to publish a change. The job reports the HTTP code of every request, stops at the first 401, 403 or 429 and may fail without blocking the deploy jobs, which use the charts in the repository. All three charts at 0.1.0 are in Nexus.

**Why:** Charts should be available from the same place as the packages and images.

**Files**

- `.gitlab-ci.yml`
- `scripts/nexus/reset-publisher-password.sh`
- `scripts/ci/pin-digests.py`

**Commands**

you ran: pins for node, python, postgres, helm and curl images

```
python3 scripts/ci/pin-digests.py --apply
```

you ran: new random publisher password in Nexus and GitLab

```
./scripts/nexus/reset-publisher-password.sh
```

**Problems and fixes**

- The publisher password was typed once at creation and never stored; it had to be reset.
- Nexus answered 429 (too many failed logins) after diagnostic requests with an empty password; the first version of the job tried every chart and said nothing about the status, so it failed silently with exit code 22. It now prints the codes and stops at the first refusal.
- New digest pins pulled through Nexus timed out until the layers were cached by pulling them once from the Mac.

**Result:** package:charts and publish:charts pass; the three charts are in helm-hosted.

### S05-09 The pipeline deploys with Helm

*2026-12-17 · Added · milestone 05 Helm and Vault · work item: Create Helm charts and publish them to Nexus*

The kubectl deploy jobs (which never ran: they waited for a cluster context variable) are replaced by Helm: deploy-staging runs on main after the scans, deploy-production is a manual job. Both run helm upgrade --install for auth-service and core-service from the commit's own charts, with image.tag set to the commit's short id and a rollback if the migration hook or the rollout fails. scripts/deploy/setup-deployer.sh creates, per environment, a service account ci-deployer with a Role in that namespace only and stores its kubeconfig as the protected, environment-scoped file variable KUBECONFIG_DEPLOY; main is a protected branch. Infrastructure, Vault sync and Gateways stay manual.

**Why:** A commit on main should reach staging without hand-typed helm commands, and production should need a click.

**Files**

- `.gitlab-ci.yml`
- `scripts/deploy/setup-deployer.sh`
- `docs/DEPLOY.md`

**Commands**

you ran: six permission checks pass

```
./scripts/deploy/setup-deployer.sh staging
```

you ran: six permission checks pass

```
./scripts/deploy/setup-deployer.sh production
```

**Problems and fixes**

- A failing publish job stopped the deploy stage after it; publish:charts may now fail without blocking.

**Result:** deploy-staging and deploy-production both ran from the pipeline and worked.

### S05-10 Vault backups, with a restore that was tested

*2026-12-19 · Added · milestone 05 Helm and Vault · work item: Move secrets into Vault*

scripts/vault/snapshot.sh saves a Raft snapshot with a checksum to the Mac and to the VM over a dedicated ssh key (alias ali-devops-vm: the name ali-devops goes to GitLab's ssh on port 2222). lib-transfer.sh verifies every copy in or out of a pod with sha256 and falls back to base64 and kubectl cp. restore-test.sh restores a fresh snapshot into a throwaway second Vault, unseals it with the original keys from init.json and compares all eight staging and production secrets with the live Vault by fingerprint: all identical. init.json must be kept elsewhere, never next to the snapshots.

**Why:** Vault's data lives in a Docker Desktop volume that a cluster reset would remove.

**Files**

- `scripts/vault/snapshot.sh`
- `scripts/vault/lib-transfer.sh`
- `scripts/vault/restore-test.sh`
- `docs/VAULT.md`

**Commands**

you ran: snapshot on the Mac and the VM

```
./scripts/vault/snapshot.sh
```

you ran: restore test passed, 8 of 8 secrets identical

```
./scripts/vault/restore-test.sh
```

**Problems and fixes**

- The first restore test failed with 'unexpected EOF': the snapshot arrived incomplete in the test Vault, because kubectl exec can cut a binary stream short. Copies are now verified by checksum.
- Two scripts misread 'vault status' (exit code 2 while sealed) and could never see a sealed Vault; fixed and tested for sealed, open and unreachable.
- ssh to ali-devops reached GitLab's ssh (port 2222), which only takes keys; the VM needed its own alias and key.

**Result:** A snapshot plus init.json brings every secret back; backups are manual and Vault must be unsealed by hand after each restart.

### S05-11 Runner chart comes from the Nexus proxy

*2026-12-19 · Changed · milestone 05 Helm and Vault · work item: Create Helm charts and publish them to Nexus*

The GitLab runner release was upgraded from the chart in the Nexus Helm proxy (helm-gitlab-proxy) instead of charts.gitlab.io, same version and values, so every chart now comes through Nexus. The runner's own images (manager and helper) still come from registry.gitlab.com.

**Why:** The plan asked for the runner chart to be installed from Nexus.

**Commands**

you ran: same chart version, no pod restart

```
helm upgrade gitlab-runner from the helm-gitlab-proxy repository
```

**Result:** Runner chart source is Nexus.

### S05-12 Temporary Trivy exception for a busybox finding

*2026-12-20 · Changed · milestone 05 Helm and Vault*

The scan failed on CVE-2026-124747 (busybox wget FTP resume, HIGH, fixed in busybox 1.38.0-r12) in the pinned node:24-alpine base image, which had no newer build. .trivyignore carries it until 2027-01-02, with the reason; the containers run only node, never busybox wget. Remove the entry when a patched base image is pinned.

**Why:** 

**Problems and fixes**

- The base image is rebuilt upstream on its own schedule, so a new finding can appear without any commit of ours.

**Result:** Pipeline green with a dated exception.

### S05-13 Vault: unseal helper and daily snapshot

*2026-12-30 · Changed · milestone 05 Helm and Vault*

unseal-when-ready.sh waits for the Vault pod and unseals it (or, with --watch, unseals whenever Vault is sealed). A macOS LaunchAgent (install-snapshot-schedule.sh) runs scheduled-snapshot.sh daily at 12:15: it takes the usual checksummed snapshot, copies it to the VM, and skips with a log line when the cluster is unreachable or Vault is sealed.

**Why:** Vault needs a manual unseal after every restart and snapshots were only taken by hand.

**Files**

- `scripts/vault/unseal-when-ready.sh`
- `scripts/vault/scheduled-snapshot.sh`
- `scripts/vault/install-snapshot-schedule.sh`

**Commands**

you ran: LaunchAgent installed

```
./scripts/vault/install-snapshot-schedule.sh
```

**Result:** A manual run saved a snapshot and copied it to the VM; the log is ~/.car-tracker-vault/snapshot-schedule.log.

### S05-14 The legacy Kustomize deployment is removed

*2026-12-30 · Changed · milestone 05 Helm and Vault*

k8s/ keeps only MinIO (base/minio, base/namespace.yaml, kind-cluster.yaml) until Ceph replaces it in step 8; the Kustomize files for the services, PostgreSQL, RabbitMQ, the Ingress and the staging/production overlays are deleted, together with the scripts that applied them (kubectl apply -k k8s/base). README and the cluster start scripts now point at Helm.

**Why:** Two ways to deploy the same thing drift apart, and the old one no longer matches production.

**Files**

- `k8s/README.md`
- `k8s/base/kustomization.yaml`
- `README.md`
- `scripts/remove-legacy-kustomize.py`

**Commands**

you ran: Kustomize files and old deploy scripts removed

```
python3 scripts/remove-legacy-kustomize.py --apply
```

**Result:** kubectl apply -k k8s/base deploys MinIO only; the removed files are in Git history.

## 04 Runner and pipeline (v0.4.0)

### S04-01 Pipeline rewritten and validated by GitLab

*2026-12-07 · Changed · milestone 04 Runner and pipeline · work item: Repair the pipeline*

Rewrote .gitlab-ci.yml: Docker builds use the repository root, both images are built on every commit to main, needs are optional where jobs can be skipped, tests run against a throwaway PostgreSQL, tool images have entrypoint overrides and are set through variables, install stage replaced by an npm cache. Added check:node-version and check:history jobs and scripts/ci/check-node-version.sh and print-digests.sh. GitLab's CI lint accepts the file; it has not run on a runner yet.

**Why:** 

**Files**

- `.gitlab-ci.yml`
- `scripts/ci/check-node-version.sh`
- `scripts/ci/print-digests.sh`

**Commands**

you ran: Node 24 in CI, Dockerfiles, engines >=22

```
sh scripts/ci/check-node-version.sh
```

you ran: valid: true, no errors or warnings

```
POST /api/v4/projects/1/ci/lint?dry_run=true
```

**Problems and fixes**

- No runner has executed the pipeline yet, so the executor settings (TEST_DB_HOST, DOCKER_HOST) and Nexus reachability from pods are untested.

**Result:** Pipeline file valid; the work item stays open until a pipeline passes on a runner.

### S04-02 Kubernetes GitLab runner installed with Helm

*2026-12-08 · Added · milestone 04 Runner and pipeline · work item: Register a Kubernetes GitLab runner*

Created a project runner in GitLab (authentication token, untagged jobs allowed). The token is stored only in the Kubernetes secret gitlab-runner-secret in namespace gitlab-runner. Installed chart gitlab/gitlab-runner 0.95.2 (app 19.6.2, same as GitLab) with infra/gitlab-runner/values.yaml: host aliases so the manager and the job pods resolve ali-devops (192.168.64.2), privileged job pods for Docker-in-Docker, request_concurrency 4, a service account, the helper image pinned to arm64 and pull_policy if-not-present. The Docker Desktop nodes could not pull the helper image from registry.gitlab.com, so it and the node, python and postgres images were pulled on the Mac and imported into both worker nodes with ctr. Procedure and reasons are in docs/RUNNER.md.

**Why:** No runner existed, so every pipeline was stuck.

**Files**

- `infra/gitlab-runner/values.yaml`
- `docs/RUNNER.md`
- `docs/CI_CD.md`

**Commands**

you ran: Helm 4.3.3

```
brew install helm
```

you ran: chart repository

```
helm repo add gitlab https://charts.gitlab.io
```

you ran: runner token kept out of Git

```
kubectl -n gitlab-runner create secret generic gitlab-runner-secret
```

you ran: runner registered

```
helm install gitlab-runner gitlab/gitlab-runner -n gitlab-runner --version 0.95.2
```

you ran: three times, to add settings

```
helm upgrade gitlab-runner gitlab/gitlab-runner -n gitlab-runner
```

you ran:  docker exec -i desktop-worker ctr -n k8s.io images import -|image preload, both workers

```
docker save 
```

**Problems and fixes**

- Job pods failed with 'short read: expected 364 bytes but got 0: unexpected EOF' pulling the helper image; the runner also asked for an x86_64 helper on arm64 nodes. Fixed by pinning the arm64 helper and importing images into the nodes.
- Running helm install a second time failed with 'cannot reuse a name that is still in use'; harmless, helm upgrade is the right command.
- The plan says to install the chart from Nexus; it came from charts.gitlab.io because Nexus has no Helm repository yet (step 5).

**Result:** Runner online; jobs are picked up and run.

### S04-03 First pipeline passes on the runner

*2026-12-08 · Tests · milestone 04 Runner and pipeline · work item: Repair the pipeline*

Every job on step3a-fixes-tests succeeded: lint, test (auth-service and core-service against a throwaway PostgreSQL, so the integration tests run), check:node-version, check:history and secret-detection. Build, scan and deploy only run on main and have not run yet. Digest pinning of the tool images is still open.

**Why:** 

**Commands**

you ran: all jobs green

```
GitLab: Retry the failed jobs
```

**Problems and fixes**

- Build, scan and deploy are untested: they need the GitLab container registry, Docker-in-Docker and, for deploy, a cluster context.

**Result:** Branch pipeline green on the Kubernetes runner.

### S04-04 Restore k8s manifests and wiki pages deleted by mistake

*2026-12-10 · Fixed · milestone 04 Runner and pipeline*

The merge of step 3 into main deleted k8s/base, k8s/overlays, k8s/kind-cluster.yaml and four wiki pages (Architecture, Decisions, Environment, Roadmap) that existed on the old main. They were restored from commit 7894a89, and the step 3a patch files were removed from the repository root.

**Why:** 

**Problems and fixes**

- An earlier check (git status on k8s) printed nothing and was read as 'files present'; it also prints nothing when the files were deleted in a commit.

**Result:** Manifests back in the repository; kustomize renders the staging overlay.

### S04-05 GitLab container registry enabled

*2026-12-08 · Added · milestone 04 Runner and pipeline · work item: Enable the GitLab container registry*

The build jobs push images to the GitLab container registry, which was not running: the project reported no image prefix. GitLab runs as a Docker container on the VM, managed by /home/ali/devops-lab/docker-compose.yml (outside this repository). Added registry_external_url 'http://ali-devops:5050' to GITLAB_OMNIBUS_CONFIG and published port 5050, then recreated only the gitlab service. GitLab's data is on bind mounts (config, logs, data), so nothing was lost. The registry speaks plain HTTP.

**Why:** build and scan jobs need a place to push and pull the images they build.

**Commands**

you ran: GitLab recreated, a few minutes offline

```
docker compose up -d gitlab
```

you ran: 401 Unauthorized, the expected answer

```
curl -si http://ali-devops:5050/v2/
```

**Problems and fixes**

- I first assumed a package install (gitlab.rb, gitlab-ctl); GitLab runs in Docker, so the setting belongs in the compose file. A backup of the compose file and a tarball of /etc/gitlab were taken before the change.

**Result:** The project reports the image prefix ali-devops:5050/mygroup/car-service.

### S04-06 Build jobs can push to the registry

*2026-12-10 · Fixed · milestone 04 Runner and pipeline · work item: Make build jobs log in and push to the registry*

The Docker-in-Docker daemon in the build job now accepts the plain-HTTP registry (--insecure-registry), has an explicit dockerd entrypoint so the argument does not replace it, and the job waits for the daemon before the first Docker command. A docker info line prints the daemon's insecure registries.

**Why:** docker login and docker push to ali-devops:5050 failed with 'server gave HTTP response to HTTPS client'.

**Files**

- `.gitlab-ci.yml`

**Problems and fixes**

- The first version of the fix never reached main: an older .gitlab-ci.yml was copied from Downloads. Adding command: alone then stopped the daemon from starting ('Cannot connect to the Docker daemon'); naming the entrypoint explicitly fixed it.

**Result:** Login Succeeded in the build job.

### S04-07 Trivy scans pass: database cache and dependency fixes

*2026-12-11 · Fixed · milestone 04 Runner and pipeline · work item: Make the security scans pass*

The scan jobs keep the vulnerability database in /trivy-cache, a folder on the node mounted into the job pod, try to refresh it for up to 15 minutes and fall back to the stored copy; the two scans run one at a time (resource_group). The scans found 24 HIGH/CRITICAL findings: npm update raised express to 4.22.3 (body-parser 1.20.9, proxy-addr 2.0.8), and the remaining 22 findings were the tar library bundled inside the npm copy that ships in the Node base image, so npm and npx are now removed from the production stage of both Dockerfiles (the images only run node).

**Why:** scan:* failed on real findings and, before that, on the database download.

**Files**

- `.gitlab-ci.yml`
- `infra/gitlab-runner/values.yaml`
- `package-lock.json`
- `services/auth-service/Dockerfile`
- `services/core-service/Dockerfile`

**Commands**

you ran: express 4.22.3

```
npm update --maxsockets 3
```

you ran: auth-service 26/26, core-service 56/56

```
./scripts/test.sh
```

**Problems and fixes**

- My first 120 second limit cut the 147 MiB database download at 70 percent and, with no database stored yet, the fallback had nothing to use; the limit is now 900 seconds.
- Nexus answered 429 Too many authentication attempts to npm, which stalled the first npm update; it cleared after waiting.

**Result:** scan:auth-service and scan:core-service pass.

### S04-08 All pipeline images come from Nexus

*2026-12-11 · Changed · milestone 04 Runner and pipeline · work item: Pull all pipeline images through Nexus*

Job and tool images, the build's base image and the Docker-in-Docker daemon now use ali-devops:8081/docker-group/<image> (path-based routing in Nexus) instead of Docker Hub, which the cluster DNS and the Mac could not reach. The old ali-devops:8082 address stopped answering and was replaced in the Dockerfiles, docker-compose.yml, scripts/test.sh and the k8s-build-images scripts. The Dockerfiles no longer start with a syntax= line, which pulled a BuildKit image from Docker Hub on every build. The nodes were set up for plain-HTTP pulls with scripts/nexus/kind-nodes-registry.sh (NEXUS_DOCKER_PORTS=8081).

**Why:** build jobs failed resolving registry-1.docker.io through the cluster DNS.

**Files**

- `.gitlab-ci.yml`
- `services/auth-service/Dockerfile`
- `services/core-service/Dockerfile`
- `docker-compose.yml`
- `scripts/test.sh`

**Commands**

you ran: nodes trust the HTTP registry

```
NEXUS_DOCKER_PORTS=8081 ./scripts/nexus/kind-nodes-registry.sh
```

**Problems and fixes**

- I first wrote the patch for port 8082; path-based routing had been enabled and 8082 no longer answered, which the probe requests showed (000 on 8082, 200 on 8081).
- The runner helper image still comes from registry.gitlab.com (imported by hand) and the Trivy database from mirror.gcr.io; neither goes through Nexus.

**Result:** build:* and scan:* pass with every image pulled from Nexus.

### S04-09 Deploy jobs wait for a cluster context

*2026-12-11 · Fixed · milestone 04 Runner and pipeline · work item: Keep deploy jobs green until a cluster exists*

deploy-staging and deploy-production only exist when STAGING_KUBE_CONTEXT or PRODUCTION_KUBE_CONTEXT is set. Without a context the job ran kubectl config use-context with an empty argument and failed. Step 5 replaces these jobs with Helm.

**Why:** main should stay green until a cluster context exists.

**Files**

- `.gitlab-ci.yml`

**Problems and fixes**

- The guard was in a file I delivered earlier but not in the one that reached main, because of the same stale download.

**Result:** main pipeline has no failing job.

### S04-10 Tool images pinned by digest

*2026-12-11 · Changed · milestone 04 Runner and pipeline · work item: Repair the pipeline*

scripts/ci/pin-digests.py reads the digest Nexus serves for each image variable in .gitlab-ci.yml (job images and tools) and rewrites the variable as image:tag@sha256:...; it writes nothing unless every lookup works, and running it again moves the pins to the current images. It replaces scripts/ci/print-digests.sh, which asked Docker Hub, unreachable from here. The build's base image in the Dockerfiles (BASE_REGISTRY) is not pinned.

**Why:** A moved tag should not change what the pipeline runs.

**Files**

- `scripts/ci/pin-digests.py`
- `.gitlab-ci.yml`

**Commands**

you ran: dry run lists each digest

```
python3 scripts/ci/pin-digests.py
```

you ran: 9 pins written

```
python3 scripts/ci/pin-digests.py --apply
```

**Problems and fixes**

- print-digests.sh used docker buildx imagetools against Docker Hub, which neither the Mac nor the cluster can reach; the new script asks Nexus over HTTP instead.
- Pinning broke the build job at first: the pre-pull by digest no longer creates the plain tag the Dockerfile uses, and the build's own registry client cannot reach the plain-HTTP Nexus without a local copy. A docker tag after the pre-pull restores it, so CI builds now start from the pinned Node image.

**Result:** All job and tool images are pinned; main pipeline stays green.

### S04-11 Weekly scan of the images on main

*2026-12-30 · Changed · milestone 04 Runner and pipeline*

A pipeline schedule (Mondays 10:00 Pacific, created by scripts/gitlab/create-scan-schedule.sh) scans the four images of main's newest commit after refreshing the vulnerability database; the cached database is used when the refresh fails. Every rule that matched the main branch also excludes scheduled pipelines, so a schedule never builds, publishes or deploys.

**Why:** New vulnerabilities appear in images that have not changed.

**Files**

- `.gitlab-ci.yml`
- `scripts/gitlab/create-scan-schedule.sh`

**Commands**

you ran: schedule created, first run 2027-01-04

```
./scripts/gitlab/create-scan-schedule.sh
```

**Problems and fixes**

- The schedule needs the Mac (the runner) to be awake; jobs wait until it is.

**Result:** Scheduled scan jobs scan:weekly:* exist; push pipelines are unchanged.

## 03 Code fixes and tests (v0.3.0)

### S03-01 Async errors no longer crash the services

*2026-12-06 · Fixed · milestone 03 Code fixes and tests · work item: Catch async errors in all Express routes*

Every route handler is wrapped in asyncHandler. New notFound and errorHandler middleware answer 404, 400 (malformed JSON), 413 (body too large) and 500 without leaking details. createApp() was split out of index.ts so tests can use it. Register returns 409 on a duplicate email.

**Why:** Express 4 does not catch rejected promises: one bad request could kill the process.

**Files**

- `services/*/src/middleware/asyncHandler.ts`
- `services/*/src/middleware/errors.ts`
- `services/*/src/app.ts`
- `services/*/src/index.ts`
- `services/auth-service/src/routes/auth.ts`
- `services/core-service/src/routes/vehicles.ts`
- `services/core-service/src/routes/serviceLogs.ts`

**Result:** Verified by tests and a smoke test of the compiled services.

### S03-02 Configuration is loaded first and checked at start

*2026-12-06 · Fixed · milestone 03 Code fixes and tests · work item: Load .env before database pools are created*

import 'dotenv/config' is the first line of index.ts and migrate.ts in both services. assertConfig() stops the service with a clear message when required variables are missing (core: VEHICLE_DATABASE_URL, SERVICELOG_DATABASE_URL, JWT_ACCESS_SECRET; auth: DATABASE_URL, JWT_ACCESS_SECRET, JWT_REFRESH_SECRET).

**Why:** Pools were created before .env was read, and a missing variable gave an obscure failure later.

**Files**

- `services/*/src/config.ts`
- `services/*/src/index.ts`
- `services/*/src/db/migrate.ts`

**Result:** Smoke test: the compiled service refuses to start without config and prints which variable is missing.

### S03-03 RabbitMQ outage no longer breaks requests

*2026-12-06 · Fixed · milestone 03 Code fixes and tests · work item: Harden the RabbitMQ publisher*

The publisher listens for connection and channel errors and closes, shares one connect attempt, waits 5 seconds between retries, closes half-open connections, and never throws. Creating a service log still returns 201 when RabbitMQ is down.

**Why:** An unhandled amqplib 'error' event crashed the process.

**Files**

- `services/core-service/src/events/publisher.ts`
- `services/core-service/src/events/publisher.test.ts`

**Result:** 8 unit tests; smoke test with RabbitMQ down: 201 returned, service alive, outage logged once.

### S03-04 Docker images build from the repository root

*2026-12-06 · Fixed · milestone 03 Code fixes and tests · work item: Fix shared-types so Docker builds work*

Both Dockerfiles now build from the repo root with npm ci --workspace, build shared-types first, and run on Node 24. One root .dockerignore replaces the per-service ones. docker-compose.yml, both build scripts and the CI build job use context '.' with -f services/<name>/Dockerfile.

**Why:** The services are npm workspaces sharing one lockfile and libs/shared-types. Building inside a service folder failed with: failed to compute cache key ... "/tsconfig.json": not found.

**Files**

- `services/auth-service/Dockerfile`
- `services/core-service/Dockerfile`
- `.dockerignore`
- `docker-compose.yml`
- `scripts/linux/k8s-build-images.sh`
- `scripts/windows/k8s-build-images.ps1`
- `.gitlab-ci.yml`
- `docs/NEXUS.md`

**Commands**

you ran: from the repo root

```
docker build -f services/core-service/Dockerfile --secret id=npm_token,src=secrets/nexus_npm_token.txt -t core-service:local .
```

you ran: builds both images

```
./scripts/linux/k8s-build-images.sh
```

**Problems and fixes**

- The sandbox has no Docker daemon, so the Dockerfiles were not run. Each build step was reproduced with npm in a scratch folder instead (install, build, production install, module load).

**Result:** Simulated layers pass for both services. A real docker build on the Mac is still to be confirmed.

### S03-05 Mileage updates are safe, validated; gateway no longer redirects POST

*2026-12-06 · Fixed · milestone 03 Code fixes and tests · work item: Fix mileage rollback and gateway POST redirect*

The mileage endpoint runs in a transaction with SELECT ... FOR UPDATE and answers 409 when the new reading is lower. Ids must be UUIDs (404 otherwise), dates must be real dates, cost and mileage have limits (mileage at most 10,000,000). DATE columns are returned as 'YYYY-MM-DD'. A foreign-key error becomes 400. nginx uses regex locations so POST /vehicles is not answered with a 301.

**Why:** Two requests at once could save a lower mileage, bad input caused 500s, and the gateway redirected POST requests.

**Files**

- `services/core-service/src/routes/vehicles.ts`
- `services/core-service/src/routes/serviceLogs.ts`
- `services/core-service/src/utils/validation.ts`
- `services/core-service/src/db/pool.ts`
- `infra/gateway/nginx.conf`

**Problems and fixes**

- The nginx change could not be tested here (no nginx in the sandbox).

**Result:** Behaviour changes to know about: DATE format, mileage cap. Check POST /vehicles through the gateway on the Mac.

### S03-06 Test modules: Jest, supertest and real-PostgreSQL integration tests

*2026-12-06 · Tests · milestone 03 Code fixes and tests · work item: Catch async errors in all Express routes*

core-service has 56 tests and auth-service 26. Integration tests build the real app, run the SQL migrations in a throwaway database and call the endpoints. Without TEST_DATABASE_URL they are skipped (core 32 pass and 24 skipped; auth 9 and 17). scripts/test.sh starts a disposable Postgres in Docker. docs/TESTING.md explains it. Tests are excluded from production builds (tsconfig.build.json).

**Why:** Requested 'use test modules'; the old tests covered only token and mileage helpers.

**Files**

- `services/*/jest.config.js`
- `services/*/tsconfig.build.json`
- `services/*/src/test/db.ts`
- `services/*/src/app.integration.test.ts`
- `services/*/src/middleware/errors.test.ts`
- `services/core-service/src/events/publisher.test.ts`
- `services/core-service/src/utils/validation.test.ts`
- `scripts/test.sh`
- `docs/TESTING.md`

**Commands**

you ran: disposable Postgres, all tests

```
./scripts/test.sh
```

you ran: no database

```
./scripts/test.sh --unit
```

I ran (sandbox): sandbox PostgreSQL 16; results 56 and 26 passed

```
TEST_DATABASE_URL=postgresql://app_user:app_password@127.0.0.1:54329/postgres npm test
```

**Problems and fixes**

- A mutation check (breaking asyncHandler on purpose) hung and left the file mutated. Restored from backup and verified.
- Stale compiled test files in dist/ caused phantom failures. Fixed by rebuilding from a clean dist and excluding tests from the build.

**Result:** All tests green against a real PostgreSQL. Mutation checks confirmed the tests fail when the code is broken.

### S03-07 Node 24 LTS in images and CI, bcryptjs instead of bcrypt

*2026-12-06 · Changed · milestone 03 Code fixes and tests · work item: Upgrade Node 20 to a supported version*

Images and the CI job use node:24-alpine; root engines is >=22.0.0 (the sandbox runs 22). bcrypt (native binary downloaded from github.com, so not through Nexus) is replaced by bcryptjs. The lockfile now has only registry.npmjs.org URLs, so it can be rewritten for Nexus. @types/node is ^22 and supertest was added.

**Why:** Node 20 is end of life, and the native download bypassed Nexus.

**Files**

- `package.json`
- `package-lock.json`
- `services/auth-service/package.json`
- `services/auth-service/src/routes/auth.ts`
- `.gitlab-ci.yml`
- `README.md`

**Commands**

you ran: the Mac had no npm ('zsh: command not found: npm')

```
brew install node@24
```

you ran: from the repo root, refreshes node_modules

```
npm install
```

**Problems and fixes**

- esbuild and fsevents (dev tools) still have install scripts; they ship prebuilt binaries inside their npm packages, so nothing else is downloaded.

**Result:** Both services build, lint and pass tests on Node 22 in the sandbox. Node 24 is untested here.

### S03-08 Change ledger, history sync to GitLab and GitHub

*2026-12-06 · Documentation · milestone 03 Code fixes and tests · work item: Keep a change history and copy it to GitLab and GitHub*

docs/history/ledger.json records every change with its commands, problems and result. history.py generates CHANGELOG.md, COMMANDS.md, per-step files and the wiki page History. The 'history' command of scripts/gitlab/bootstrap.py and the new scripts/github/bootstrap.py copy it into work item comments, close finished work items and milestones, create tags and releases, and update the wiki. sync.sh runs it all.

**Why:** Requested: keep labels, wiki, work items, releases, tags and a history of changes and commands for every step, in GitLab and in GitHub. Both servers get the same record, and the files in the repository are the fallback.

**Files**

- `docs/history/ledger.json`
- `scripts/history/history.py`
- `scripts/history/sync.sh`
- `scripts/gitlab/bootstrap.py`
- `scripts/github/bootstrap.py`
- `docs/history/README.md`
- `scripts/github/README.md`

**Commands**

you ran: preview what would be created

```
GITLAB_TOKEN=... GITHUB_TOKEN=... ./scripts/history/sync.sh
```

you ran: copy the history to both servers

```
GITLAB_TOKEN=... GITHUB_TOKEN=... ./scripts/history/sync.sh --apply
```

I ran (sandbox): regenerate the history files

```
python3 scripts/history/history.py render
```

**Problems and fixes**

- The sandbox cannot reach your GitLab or GitHub (and the GitHub push is refused), so both scripts were tested only against stand-in servers: first run creates everything, second run changes nothing but the wiki page.

**Result:** Preview on your servers first; send me any error message (never a token).

### S03-09 core-service tests build shared-types first

*2026-12-07 · Fixed · milestone 03 Code fixes and tests · work item: Fix shared-types so Docker builds work*

services/core-service now has a pretest script that compiles libs/shared-types before Jest runs. shared-types points main and types at dist/, which is gitignored, so on a fresh clone ts-jest could not resolve @car-tracker/shared-types and all 8 publisher tests failed with TS2307. The integration test mocks the publisher, which hid the problem for the other suites.

**Why:** Tests must pass on a fresh clone and in CI without a manual build step.

**Files**

- `services/core-service/package.json`

**Commands**

you ran: before: core-service 8 failed, 48 passed

```
./scripts/test.sh
```

you ran: adds the pretest line

```
git apply 01-core-pretest.patch
```

you ran: after: auth-service 26/26, core-service 56/56

```
./scripts/test.sh
```

**Problems and fixes**

- The first run reported 8 empty failures; the cause (TS2307) was only visible in the coverage output.

**Result:** core-service: 5 suites, 56 tests pass; publisher.ts now appears in coverage (89%).

### S03-10 CI image really on Node 24

*2026-12-07 · Fixed · milestone 03 Code fixes and tests · work item: Upgrade Node 20 to a supported version*

S03-07 recorded CI as node:24-alpine, but .gitlab-ci.yml still had node:20-alpine, so CI tested on Node 20 while the Dockerfiles ship Node 24. NODE_IMAGE is now node:24-alpine.

**Why:** CI should test on the Node version that is shipped.

**Files**

- `.gitlab-ci.yml`

**Commands**

you ran: found node:20-alpine

```
grep -n 'node:' .gitlab-ci.yml
```

**Problems and fixes**

- The change listed in S03-07 was never in the repository; the entry was written from the delivered patch, not checked against the repo.

**Result:** CI and Dockerfiles use the same Node major version.

### S03-11 Mobile app: safe error text, missing screens, login kept in the Keychain

*2026-12-30 · Fixed · milestone 03 Code fixes and tests · work item: Fix mobile error rendering, missing screens and token storage*

Error text: invalid input comes back from the services as an object (zod's flatten()), and rendering an object in a Text crashes React Native; errorMessage() turns every failure (server text, field errors, timeout, no network, 5xx) into plain text and all screens use it. Screens: Register, Vehicle detail with service history, Add vehicle with validation, and a Log out button; the vehicle list now catches load errors. Login: only the refresh token is stored, in the iOS Keychain / Android Keystore (react-native-keychain), the access token stays in memory; a 401 triggers one shared refresh and a retry, a refused refresh token is deleted and the user is sent to the login screen, a missing network keeps the login; at start-up the app opens on the vehicle list when the stored login still works.

**Why:** The app crashed on validation errors, linked to screens that did not exist and lost the login whenever the access token expired.

**Files**

- `mobile/src/utils/errorMessage.ts`
- `mobile/src/services/tokenStore.ts`
- `mobile/src/services/api.ts`
- `mobile/src/services/authApi.ts`
- `mobile/src/navigation/AppNavigator.tsx`
- `mobile/src/screens/RegisterScreen.tsx`
- `mobile/src/screens/AddVehicleScreen.tsx`
- `mobile/src/screens/VehicleDetailScreen.tsx`
- `mobile/jest.setup.js`

**Commands**

you ran: dependency added through Nexus

```
npm install react-native-keychain@^9.2.2 (in mobile/)
```

you ran: 14 tests pass, no type errors, no lint findings

```
npm test, npx tsc --noEmit, npm run lint (in mobile/)
```

**Problems and fixes**

- The first npm install failed with 401: the shell had no NEXUS_NPM_TOKEN set.
- Not yet tried on a device or emulator: the native Keychain module (pod install on iOS) and the screens were only exercised by tests.

**Result:** Unit tests cover the error text, the token store and the refresh logic; a check on a real Android phone and an iPhone belongs to milestone 09.

## 02 Nexus (v0.2.0)

### S02-01 Nexus repositories, realms and accounts

*2026-12-06 · Changed · milestone 02 Nexus · work item: Create Nexus proxy, hosted and group repositories*

scripts/nexus/bootstrap.py creates the repositories listed in scripts/nexus/repos.json (npmjs-proxy, npm-hosted, npm-group; maven-google, maven-gradle-plugins, maven-android group; docker proxies for Docker Hub, ghcr, quay and registry.k8s.io; docker-hosted on port 8083; docker-group on port 8082), turns on the Docker and npm token realms, and creates 'builder' (read) and 'publisher' accounts. 'check' downloads one file through each group.

**Why:** Every download (npm, Maven, Docker images) should come from the local Nexus, as requested.

**Files**

- `scripts/nexus/bootstrap.py`
- `scripts/nexus/repos.json`
- `scripts/nexus/README.md`
- `docs/wiki/Nexus.md`

**Commands**

you ran: create repositories and realms

```
python3 scripts/nexus/bootstrap.py setup --apply
```

you ran: result: all 7 checks ok

```
python3 scripts/nexus/bootstrap.py check
```

you ran: builder and publisher accounts (still to be run by you)

```
python3 scripts/nexus/bootstrap.py users --apply
```

**Problems and fixes**

- bootstrap.py setup failed with a JSON decode error. Cause: my code read only the first 2000 bytes of a reply. Fixed with a 'limit' parameter and re-delivered.
- I wrongly said Nexus has no CocoaPods format. It has. Corrected, and docs/NEXUS.md rewritten.

**Result:** Nexus 3.99 repositories exist and 'check' passed 7 of 7. Community edition limits: 40,000 components and 100,000 requests per day.

### S02-02 Docker registry login through Nexus

*2026-12-06 · Changed · milestone 02 Nexus · work item: Create Nexus proxy, hosted and group repositories*

Docker pulls use ali-devops:8082 (group), pushes use ali-devops:8083 (hosted). Both are plain HTTP, so they must be in insecure-registries on the Mac (Docker Desktop > Settings > Docker Engine) and on the VM (/etc/docker/daemon.json). The Docker Bearer Token realm must be active.

**Why:** Docker refuses plain-HTTP registries unless told otherwise.

**Files**

- `docs/NEXUS.md`

**Commands**

you ran: add to Docker Engine settings on the Mac, and to /etc/docker/daemon.json on the VM, then restart Docker

```
{"insecure-registries": ["ali-devops:8082", "ali-devops:8083"]}
```

you ran: result: Login Succeeded

```
docker login ali-devops:8082
```

**Problems and fixes**

- 'server gave HTTP response to HTTPS client': the VM's daemon.json had no insecure-registries entry.
- 403 on login until the Bearer Token realm was active and the right credentials were used.

**Result:** docker login to ali-devops:8082 succeeds on the Mac.

### S02-03 Point npm, Maven and Docker builds at Nexus

*2026-12-06 · Changed · milestone 02 Nexus · work item: Point builds and the cluster at Nexus*

Four .npmrc files use npm-group with ${NEXUS_NPM_TOKEN}. shared-types publishes to npm-hosted. Dockerfiles take BASE_REGISTRY (default ali-devops:8082/library) and read the npm token from a BuildKit secret, so it is never stored in an image layer. Gradle uses an init script and a wrapper that download from Nexus. kind-nodes-registry.sh lets the Docker Desktop Kubernetes nodes pull from Nexus.

**Why:** Builds must not depend on the public internet and must not leak the token.

**Files**

- `package.json`
- `.npmrc`
- `services/auth-service/.npmrc`
- `services/core-service/.npmrc`
- `mobile/.npmrc`
- `libs/shared-types/package.json`
- `docker-compose.yml`
- `scripts/linux/k8s-build-images.sh`
- `scripts/windows/k8s-build-images.ps1`
- `mobile/android/build.gradle`
- `mobile/android/nexus-init.gradle`
- `mobile/android/gradle/wrapper/gradle-wrapper.properties`
- `scripts/nexus/npm_token.py`
- `scripts/nexus/kind-nodes-registry.sh`
- `docs/NEXUS.md`

**Commands**

you ran: save an npm token in secrets/ (still to be run)

```
python3 scripts/nexus/npm_token.py
```

you ran: needed in the shell that runs npm; npm fails on any command if the variable is unset (an empty value is fine)

```
export NEXUS_NPM_TOKEN="$(cat secrets/nexus_npm_token.txt)"
```

you ran: run again whenever the cluster is reset (still to be run)

```
./scripts/nexus/kind-nodes-registry.sh
```

you ran: proves pulls work through Nexus (still to be run)

```
docker pull ali-devops:8082/library/alpine:3.20
```

**Problems and fixes**

- Gradle wrapper credentials cannot come from environment variables. They must be in ~/.gradle/gradle.properties as systemProp.gradle.wrapperUser and wrapperPassword.
- Not yet routed through Nexus: GitLab CI, CocoaPods, RubyGems, the Android SDK, apt and apk packages.

**Result:** Configuration is in place. Not yet proven end to end: a real docker build and npm install through Nexus on the Mac (step 3a follow-up) and in CI (step 4).

## 01 GitLab planning (v0.1.0)

### S01-01 GitLab planning automation

*2026-12-06 · Changed · milestone 01 GitLab planning · work item: Set up GitLab labels, milestones, work items and wiki*

scripts/gitlab/bootstrap.py creates the project, 13 scoped labels, 10 milestones, 24 work items and 6 wiki pages from scripts/gitlab/plan.json. It is a dry run unless --apply is given and skips items that already exist. The 'release' command tags and releases a milestone.

**Why:** The plan lives in GitLab (board, wiki, milestones) instead of in chat, so it survives and can be reviewed.

**Files**

- `scripts/gitlab/bootstrap.py`
- `scripts/gitlab/plan.json`
- `scripts/gitlab/README.md`
- `docs/wiki/Home.md`
- `docs/wiki/Roadmap.md`
- `docs/wiki/Architecture.md`
- `docs/wiki/Environment.md`
- `docs/wiki/Decisions.md`
- `docs/wiki/Working-Agreement.md`

**Commands**

you ran: check GitLab answers

```
curl -I http://ali-devops:8080
```

you ran: dry run

```
python3 scripts/gitlab/bootstrap.py setup
```

you ran: create everything in the existing group project

```
python3 scripts/gitlab/bootstrap.py setup --apply --project mygroup/car-service
```

you ran: GitLab remote; GitHub stays as origin

```
git remote add localorigin http://ali-devops:8080/mygroup/car-service.git
```

you ran: pushed e73e3e8..b1b3ade

```
git push localorigin main
```

you ran: tag v0.1.0 and release

```
python3 scripts/gitlab/bootstrap.py release --milestone "01 GitLab planning" --apply
```

**Problems and fixes**

- Running the script with no command printed a usage error. The command (setup) is required.
- A project access token cannot create projects: 'namespace is not valid'. Fix: use a personal access token with the api scope.
- The first run created root/car-service-tracker (wrong place). Later runs used --project mygroup/car-service. The duplicate must be deleted by hand.
- First push went to GitHub (origin) instead of GitLab (localorigin). Harmless. Typos 'git push origin min' and 'git git push' did nothing.

**Result:** Board, labels, milestones and wiki exist in GitLab project mygroup/car-service.
