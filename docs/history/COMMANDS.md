# Commands

Every command from the ledger, in order. 'you' means it must be run on your machine; 'me' means it was run in my sandbox.

## S01-01 GitLab planning automation

- (you) check GitLab answers

  ```
  curl -I http://ali-devops:8080
  ```

- (you) dry run

  ```
  python3 scripts/gitlab/bootstrap.py setup
  ```

- (you) create everything in the existing group project

  ```
  python3 scripts/gitlab/bootstrap.py setup --apply --project mygroup/car-service
  ```

- (you) GitLab remote; GitHub stays as origin

  ```
  git remote add localorigin http://ali-devops:8080/mygroup/car-service.git
  ```

- (you) pushed e73e3e8..b1b3ade

  ```
  git push localorigin main
  ```

- (you) tag v0.1.0 and release

  ```
  python3 scripts/gitlab/bootstrap.py release --milestone "01 GitLab planning" --apply
  ```

## S02-01 Nexus repositories, realms and accounts

- (you) create repositories and realms

  ```
  python3 scripts/nexus/bootstrap.py setup --apply
  ```

- (you) result: all 7 checks ok

  ```
  python3 scripts/nexus/bootstrap.py check
  ```

- (you) builder and publisher accounts (still to be run by you)

  ```
  python3 scripts/nexus/bootstrap.py users --apply
  ```

## S02-02 Docker registry login through Nexus

- (you) add to Docker Engine settings on the Mac, and to /etc/docker/daemon.json on the VM, then restart Docker

  ```
  {"insecure-registries": ["ali-devops:8082", "ali-devops:8083"]}
  ```

- (you) result: Login Succeeded

  ```
  docker login ali-devops:8082
  ```

## S02-03 Point npm, Maven and Docker builds at Nexus

- (you) save an npm token in secrets/ (still to be run)

  ```
  python3 scripts/nexus/npm_token.py
  ```

- (you) needed in the shell that runs npm; npm fails on any command if the variable is unset (an empty value is fine)

  ```
  export NEXUS_NPM_TOKEN="$(cat secrets/nexus_npm_token.txt)"
  ```

- (you) run again whenever the cluster is reset (still to be run)

  ```
  ./scripts/nexus/kind-nodes-registry.sh
  ```

- (you) proves pulls work through Nexus (still to be run)

  ```
  docker pull ali-devops:8082/library/alpine:3.20
  ```

## S03-04 Docker images build from the repository root

- (you) from the repo root

  ```
  docker build -f services/core-service/Dockerfile --secret id=npm_token,src=secrets/nexus_npm_token.txt -t core-service:local .
  ```

- (you) builds both images

  ```
  ./scripts/linux/k8s-build-images.sh
  ```

## S03-06 Test modules: Jest, supertest and real-PostgreSQL integration tests

- (you) disposable Postgres, all tests

  ```
  ./scripts/test.sh
  ```

- (you) no database

  ```
  ./scripts/test.sh --unit
  ```

- (me) sandbox PostgreSQL 16; results 56 and 26 passed

  ```
  TEST_DATABASE_URL=postgresql://app_user:app_password@127.0.0.1:54329/postgres npm test
  ```

## S03-07 Node 24 LTS in images and CI, bcryptjs instead of bcrypt

- (you) the Mac had no npm ('zsh: command not found: npm')

  ```
  brew install node@24
  ```

- (you) from the repo root, refreshes node_modules

  ```
  npm install
  ```

## S03-08 Change ledger, history sync to GitLab and GitHub

- (you) preview what would be created

  ```
  GITLAB_TOKEN=... GITHUB_TOKEN=... ./scripts/history/sync.sh
  ```

- (you) copy the history to both servers

  ```
  GITLAB_TOKEN=... GITHUB_TOKEN=... ./scripts/history/sync.sh --apply
  ```

- (me) regenerate the history files

  ```
  python3 scripts/history/history.py render
  ```

## S03-09 core-service tests build shared-types first

- (you) before: core-service 8 failed, 48 passed

  ```
  ./scripts/test.sh
  ```

- (you) adds the pretest line

  ```
  git apply 01-core-pretest.patch
  ```

- (you) after: auth-service 26/26, core-service 56/56

  ```
  ./scripts/test.sh
  ```

## S03-10 CI image really on Node 24

- (you) found node:20-alpine

  ```
  grep -n 'node:' .gitlab-ci.yml
  ```

## S04-01 Pipeline rewritten and validated by GitLab

- (you) Node 24 in CI, Dockerfiles, engines >=22

  ```
  sh scripts/ci/check-node-version.sh
  ```

- (you) valid: true, no errors or warnings

  ```
  POST /api/v4/projects/1/ci/lint?dry_run=true
  ```

## S04-02 Kubernetes GitLab runner installed with Helm

- (you) Helm 4.3.3

  ```
  brew install helm
  ```

- (you) chart repository

  ```
  helm repo add gitlab https://charts.gitlab.io
  ```

- (you) runner token kept out of Git

  ```
  kubectl -n gitlab-runner create secret generic gitlab-runner-secret
  ```

- (you) runner registered

  ```
  helm install gitlab-runner gitlab/gitlab-runner -n gitlab-runner --version 0.95.2
  ```

- (you) three times, to add settings

  ```
  helm upgrade gitlab-runner gitlab/gitlab-runner -n gitlab-runner
  ```

- (you)  docker exec -i desktop-worker ctr -n k8s.io images import -|image preload, both workers

  ```
  docker save 
  ```

## S04-03 First pipeline passes on the runner

- (you) all jobs green

  ```
  GitLab: Retry the failed jobs
  ```

## S04-05 GitLab container registry enabled

- (you) GitLab recreated, a few minutes offline

  ```
  docker compose up -d gitlab
  ```

- (you) 401 Unauthorized, the expected answer

  ```
  curl -si http://ali-devops:5050/v2/
  ```

## S04-07 Trivy scans pass: database cache and dependency fixes

- (you) express 4.22.3

  ```
  npm update --maxsockets 3
  ```

- (you) auth-service 26/26, core-service 56/56

  ```
  ./scripts/test.sh
  ```

## S04-08 All pipeline images come from Nexus

- (you) nodes trust the HTTP registry

  ```
  NEXUS_DOCKER_PORTS=8081 ./scripts/nexus/kind-nodes-registry.sh
  ```

## S04-10 Tool images pinned by digest

- (you) dry run lists each digest

  ```
  python3 scripts/ci/pin-digests.py
  ```

- (you) 9 pins written

  ```
  python3 scripts/ci/pin-digests.py --apply
  ```

## S05-01 Helm chart for the services, per environment

- (you) 4 of 4 lint and render, 6 objects each

  ```
  ./scripts/helm/check.sh
  ```

## S05-02 Gateway API with Envoy Gateway

- (you) controller rolled out

  ```
  helm install eg gateway-helm -n envoy-gateway-system --create-namespace
  ```

- (you) GatewayClass accepted, both Gateways programmed

  ```
  kubectl apply -f infra/gateway-api/
  ```

## S05-03 Infrastructure chart and environment bootstrap

- (you) infra renders 5 objects in both environments

  ```
  ./scripts/helm/check.sh
  ```

- (you) four Secrets created

  ```
  ./scripts/helm/create-env-secrets.sh staging
  ```

## S05-04 Staging runs from the Helm charts

- (you) PostgreSQL and RabbitMQ up

  ```
  helm upgrade --install infra charts/car-infra -n car-tracker-staging
  ```

- (you) migration hook passed, 2 pods ready

  ```
  helm upgrade --install auth-service charts/car-service -n car-tracker-staging
  ```

- (you) all checks passed

  ```
  ./scripts/helm/smoke-test.sh staging
  ```

## S05-05 Vault runs in the cluster

- (you) Vault running, sealed

  ```
  helm upgrade --install vault hashicorp/vault -n vault --version 0.34.0
  ```

- (you) keys saved outside the repository

  ```
  ./scripts/vault/init.sh
  ```

- (you) store, policies, roles

  ```
  ./scripts/vault/configure.sh
  ```

- (you) 7 of 7 pass

  ```
  ./scripts/vault/check-isolation.sh
  ```

## S05-06 Staging secrets come from Vault

- (you) operator running

  ```
  helm upgrade --install vault-secrets-operator hashicorp/vault-secrets-operator --version 2.0.0
  ```

- (you) 4 paths imported, key names only

  ```
  ./scripts/vault/import-from-k8s.sh staging
  ```

- (you) 4 VaultStaticSecrets synced and healthy

  ```
  helm upgrade --install vault-sync charts/car-vault-sync -n car-tracker-staging
  ```

## S05-07 Production runs from Helm and Vault

- (you) four paths created in Vault

  ```
  ./scripts/vault/seed-env.sh production
  ```

- (you) four Secrets synced

  ```
  helm upgrade --install vault-sync charts/car-vault-sync -n car-tracker-production
  ```

- (you) all checks passed

  ```
  ./scripts/helm/smoke-test.sh production
  ```

## S05-08 Charts are packaged and published to Nexus

- (you) pins for node, python, postgres, helm and curl images

  ```
  python3 scripts/ci/pin-digests.py --apply
  ```

- (you) new random publisher password in Nexus and GitLab

  ```
  ./scripts/nexus/reset-publisher-password.sh
  ```

## S05-09 The pipeline deploys with Helm

- (you) six permission checks pass

  ```
  ./scripts/deploy/setup-deployer.sh staging
  ```

- (you) six permission checks pass

  ```
  ./scripts/deploy/setup-deployer.sh production
  ```

## S05-10 Vault backups, with a restore that was tested

- (you) snapshot on the Mac and the VM

  ```
  ./scripts/vault/snapshot.sh
  ```

- (you) restore test passed, 8 of 8 secrets identical

  ```
  ./scripts/vault/restore-test.sh
  ```

## S05-11 Runner chart comes from the Nexus proxy

- (you) same chart version, no pod restart

  ```
  helm upgrade gitlab-runner from the helm-gitlab-proxy repository
  ```

## S06-02 Migrations run from a Liquibase image as a Helm hook

- (you) empty database, repeat run and adoption of an old database all pass

  ```
  ./scripts/liquibase/test.sh
  ```

- (you) all checks pass after the first Liquibase deploy

  ```
  ./scripts/helm/smoke-test.sh staging
  ```

## S06-03 Scanning the migration images

- (you) Java database on every node

  ```
  ./scripts/trivy/seed-java-db.sh
  ```

## S06-05 The custom migration runner is removed

- (you) old runner, SQL, npm script and Dockerfile step removed

  ```
  python3 remove-old-runner.py
  ```

- (you) 9 and 32 tests pass; integration suites skipped without TEST_DATABASE_URL

  ```
  npm test --workspace=auth-service --workspace=core-service
  ```

## S03-11 Mobile app: safe error text, missing screens, login kept in the Keychain

- (you) dependency added through Nexus

  ```
  npm install react-native-keychain@^9.2.2 (in mobile/)
  ```

- (you) 14 tests pass, no type errors, no lint findings

  ```
  npm test, npx tsc --noEmit, npm run lint (in mobile/)
  ```

## S04-11 Weekly scan of the images on main

- (you) schedule created, first run 2027-01-04

  ```
  ./scripts/gitlab/create-scan-schedule.sh
  ```

## S05-13 Vault: unseal helper and daily snapshot

- (you) LaunchAgent installed

  ```
  ./scripts/vault/install-snapshot-schedule.sh
  ```

## S05-14 The legacy Kustomize deployment is removed

- (you) Kustomize files and old deploy scripts removed

  ```
  python3 scripts/remove-legacy-kustomize.py --apply
  ```

## S06-06 CONTRIBUTING, a changelog and feature flags

- (you) 12 and 35 tests pass

  ```
  npm test --workspace=auth-service --workspace=core-service
  ```

## S07-01 Rotate refresh tokens, add logout and rate limiting

- (you) auth 43 and core 59 tests pass

  ```
  ./scripts/test.sh
  ```

- (you) all checks passed, including refresh and logout

  ```
  ./scripts/helm/smoke-test.sh production
  ```

## S07-02 Split vehicle and service-log services

- (you) all checks passed, including service logs

  ```
  ./scripts/helm/smoke-test.sh staging
  ```

- (you) all checks passed, including service logs

  ```
  ./scripts/helm/smoke-test.sh production
  ```

## S07-03 Give each service its own database role

- (you) six checks passed

  ```
  ./scripts/vault/split-db-roles.sh staging
  ```

- (you) six checks passed

  ```
  ./scripts/vault/split-db-roles.sh production
  ```

## S07-04 Remove the core-service leftovers

- (you) role, key and Vault path removed

  ```
  ./scripts/vault/cleanup-core-leftovers.sh production
  ```
