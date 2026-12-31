# Car Service Tracker

A cross-platform (iOS + Android) app for logging vehicle service history, tracking
costs, and getting smart maintenance reminders. Backend built as Docker-based
microservices, deployed to Kubernetes, with a self-managed GitLab CE CI/CD pipeline.

This repo is the **starting scaffold**: two working backend services (Auth,
Core), shared types, local dev infrastructure, and a mobile app skeleton —
all wired together and verified to build/run. Everything else in the full
proposal (Reminder Service, Notification Service, File Service, PDF export,
Kubernetes manifests, Terraform) builds on top of this foundation.

---

## What's actually running right now

| Component | Status |
|---|---|
| **Auth Service** | ✅ Built, tested, boots and serves `/health`. Register/login/refresh/me routes wired to PostgreSQL. |
| **Vehicle Service** | ✅ Built, tested. Vehicle CRUD + mileage history, and the ownership check that the Service Log Service calls. |
| **Service Log Service** | ✅ Built, tested. Service log CRUD; asks the Vehicle Service who owns a vehicle; publishes `service_log.created` events to RabbitMQ. (Both replaced the former Core Service in step 7.) |
| **shared-types** | ✅ Builds. Shared TypeScript interfaces used by both services (and importable by the mobile app). |
| **Deployment** | ✅ Helm charts in `charts/`, deployed by the pipeline: staging automatically, production by a manual job. Gateway API (Envoy Gateway), secrets from Vault, migrations with Liquibase. See `docs/HELM.md`, `docs/ENVIRONMENTS.md`, `docs/DEPLOY.md`. |
| **docker-compose.yml** | 🟡 Kept only as a fallback/reference for people without a cluster handy — Kubernetes is now the primary path. |
| **Mobile app (React Native)** | ✅ Real native Android + iOS projects (Gradle/Kotlin and Xcode), both fully renamed and verified: installs, type-checks, lints, and passes its render test. Opens directly in Android Studio or Xcode. See `mobile/README.md`, and `mobile/ANDROID_STUDIO_TROUBLESHOOTING.md` if Android Studio shows sync errors on first import. |
| **Reminder Service, Notification Service, File Service** | ⬜ Not yet built — next in line, see `docs/ROADMAP.md`. |
| **Terraform (cluster provisioning), GitLab CE VM setup** | ⬜ Design covered in earlier proposal docs; not yet turned into files in this repo — `k8s/` assumes you already have a cluster (local `kind` or a real one). |

---

## Folder structure

```
car-service-tracker/
├── package.json                # npm workspaces root
├── docker-compose.yml          # fallback/reference - Kubernetes (k8s/) is the primary path now
├── .gitlab-ci.yml              # GitLab CE pipeline (lint, test, SonarQube, build, scan, deploy to k8s)
├── .gitignore
├── scripts/
│   ├── windows/                 # PowerShell (.ps1) scripts - Docker Desktop Kubernetes
│   │   ├── k8s-start-cluster.ps1 / k8s-stop-cluster.ps1
│   │   └── k8s-build-images.ps1
│   ├── linux/                   # bash equivalents of the above (also works on macOS)
│   │   └── (same script names, .sh)
│   ├── dev-up.sh / dev-down.sh  # docker-compose fallback
│   └── migrate.sh               # docker-compose fallback migrations
├── k8s/
│   ├── kind-cluster.yaml         # local test cluster config (kind alternative)
│   └── base/                    # MinIO only, until Ceph replaces it (step 8)
├── libs/
│   └── shared-types/            # shared TS interfaces (User, Vehicle, ServiceLog, events)
├── services/
│   ├── auth-service/            # signup/login/JWT/refresh tokens
│   ├── vehicle-service/         # vehicles + mileage + the ownership check
│   └── service-log-service/     # service logs + events (asks vehicle-service about ownership)
├── mobile/                      # React Native app - real native android/ + ios/ projects included
├── infra/
│   ├── postgres-init/           # docker-compose fallback: creates one DB per service
│   └── gateway/                 # docker-compose fallback: NGINX config
└── docs/
    ├── ARCHITECTURE.md
    ├── ROADMAP.md
    └── CI_CD.md
```

---

## Prerequisites

- **Node.js 24 LTS** (22 works) and **npm 10+** (for local development without Docker)
- **Docker Desktop** with Kubernetes enabled (Settings → Kubernetes → Enable Kubernetes) — works the same way on Windows, macOS, and Linux; this is the recommended way to run the cluster locally (see `k8s/README.md` for the `kind` alternative)
- **kubectl** and **helm**
- **Android Studio** with the Android SDK, and/or **Xcode** (macOS only) — to run the mobile app, see `mobile/README.md`
- A **GitLab CE self-managed instance** (only needed once you push this to a real Git remote and want CI/CD running — see `docs/CI_CD.md`)

---

## Quick start (Kubernetes on Docker Desktop, deployed with Helm)

```bash
./scripts/linux/k8s-start-cluster.sh      # or .\scripts\windows\k8s-start-cluster.ps1 on Windows
```

Everything runs from Helm charts (`charts/`) with per-environment values (`deploy/`): staging in the namespace
`car-tracker-staging`, production in `car-tracker-production`, secrets from Vault, migrations by Liquibase, traffic
through the Gateway API.

- **Installing on a new cluster (once):** follow docs/ENVIRONMENTS.md and docs/HELM.md (Gateway API and Envoy
  Gateway, Vault, then the `infra`, `vault-sync` and service charts).
- **Deploying a change:** merge to `main`. The pipeline builds, scans and deploys to staging; production is a manual
  job (docs/DEPLOY.md).
- **Checking an environment:** `./scripts/helm/smoke-test.sh staging` (registers a user, logs in, adds a vehicle).
- **Vault after a restart:** `./scripts/vault/unseal-when-ready.sh` (docs/VAULT.md).
- **Stopping:** `./scripts/linux/k8s-stop-cluster.sh` stops Docker Desktop entirely. To remove an environment run
  `helm -n car-tracker-staging uninstall auth-service vehicle-service service-log-service vault-sync infra`; the database volumes stay until
  you delete the PersistentVolumeClaims.

`k8s/` now holds only MinIO (until Ceph replaces it in step 8); see `k8s/README.md`.

---

## Quick start (docker-compose — fallback, if you don't have a cluster handy)

```bash
./scripts/dev-up.sh
./scripts/migrate.sh
curl http://localhost:8080/health/auth
curl http://localhost:8080/health/vehicle
curl http://localhost:8080/health/service-log
./scripts/dev-down.sh
```

---

## Running the mobile app (Android Studio)

```bash
cd mobile
npm install
```

Then open the **`mobile/android`** folder in Android Studio, run `npm start`
in a terminal to start Metro, and hit Run in Android Studio (or `npm run
android`). Full walkthrough — including the `10.0.2.2` networking gotcha for
reaching your backend from the emulator — is in **`mobile/README.md`**.

---

## Quick start (without Docker — running services directly with Node)

Useful for faster iteration while actively coding a service.

```bash
# Install all workspace dependencies once, from the repo root:
npm install
npm run build   # builds shared-types + both services

# Start Postgres/RabbitMQ some other way (e.g. just the infra via Docker):
docker compose up -d postgres rabbitmq minio

# In one terminal:
cp services/auth-service/.env.example services/auth-service/.env
npm run dev:auth

# In another terminal:
cp services/vehicle-service/.env.example services/vehicle-service/.env
cp services/service-log-service/.env.example services/service-log-service/.env
npm run dev:vehicle        # in one terminal
npm run dev:service-log    # in another
```

Each service auto-reloads on file changes (via `tsx watch`).

---

## Project history

Every change, with the commands that were run, is recorded in `docs/history/` and copied to GitLab and GitHub. See `docs/history/README.md`.

---

## Running tests

Full run including database tests: `./scripts/test.sh` (see `docs/TESTING.md`).

```bash
# All services (database tests are skipped without TEST_DATABASE_URL):
npm run test

# Just one service:
npm run test --workspace=auth-service
npm run test --workspace=vehicle-service --workspace=service-log-service
```

Current coverage is intentionally focused on pure logic (token helpers,
mileage conversion) that doesn't need a live database — route-level
integration tests against a real Postgres instance are a good next addition
(e.g. via `testcontainers` or a docker-compose-based test DB).

---

## Linting

```bash
npm run lint   # runs eslint across every service workspace
```

---

## Database migrations

Schema changes are made with [Liquibase](https://www.liquibase.com/) (Community 5.x), one small image per
service (`db/liquibase/Dockerfile`). Each service keeps its changelogs in `services/<service>/db/changelog/`
as formatted-SQL files (`NNN-description.sql`, each starting with `--liquibase formatted sql` and a
`--changeset car-tracker:<id>` line). Liquibase records what it has run in `databasechangelog`, so a file is
never run twice and an edited, already-applied changeset is refused.

To add a migration: add a new `NNN-description.sql` file with its own changeset id and list it in that
folder's `changelog.xml`. Never edit a changeset that has been applied anywhere.

In Kubernetes the migration image runs as a Helm hook before every deploy. For docker-compose development
run `./scripts/migrate.sh`. See `docs/LIQUIBASE.md`.

## Environment variables

Each service has a `.env.example` documenting what it needs. Copy to `.env`
for local (non-Docker) runs — docker-compose already injects the equivalent
values directly as container environment variables, so you don't need `.env`
files when running via `dev-up.sh`.

| Service | Key vars |
|---|---|
| `auth-service` | `DATABASE_URL`, `JWT_ACCESS_SECRET`, `JWT_REFRESH_SECRET` |
| `vehicle-service` | `VEHICLE_DATABASE_URL`, `JWT_ACCESS_SECRET` (must match auth-service's) |
| `service-log-service` | `SERVICELOG_DATABASE_URL`, `JWT_ACCESS_SECRET` (same), `VEHICLE_SERVICE_URL` (where the ownership check goes), `RABBITMQ_URL` |

**`JWT_ACCESS_SECRET` must be identical across `auth-service` and
`vehicle-service` and `service-log-service`** — they don't issue tokens, they only verify ones
signed by Auth Service.

**Dependency sources (npm/Gradle/Docker) are separate from the above** —
this project is wired to pull all of those through a self-hosted Nexus
Repository instead of public registries. See **`docs/NEXUS.md`** for the
full setup and exactly which files (`.npmrc`, `mobile/android/build.gradle`,
both Dockerfiles, `.gitlab-ci.yml`) need your real Nexus hostname/credentials.

---

## API surface (current)

### Auth Service (`:4001`, or `/auth/*` via gateway `:8080`)
| Method | Path | Description |
|---|---|---|
| POST | `/auth/register` | Create an account, returns user + tokens |
| POST | `/auth/login` | Log in, returns user + tokens |
| POST | `/auth/refresh` | Exchange a refresh token for a new access token **and a new refresh token** (each refresh token works once) |
| POST | `/auth/logout` | End this session: revokes the refresh token in the body (always 204) |
| POST | `/auth/logout-all` | End every session of the signed-in user (requires a bearer token) |
| GET | `/auth/me` | Get the current user (requires `Authorization: Bearer <accessToken>`) |
| GET | `/health` | Health check |

Rate limits (per pod, 15-minute window, answered with `429` and `Retry-After`): 30 register/login requests per client address, 5 failed logins per e-mail address, 60 refresh requests per client address. Tune with `RATE_LIMIT_AUTH_PER_IP`, `RATE_LIMIT_LOGIN_FAILURES_PER_EMAIL`, `RATE_LIMIT_REFRESH_PER_IP`, `RATE_LIMIT_WINDOW_MS`. If a rotated refresh token is replayed more than 30 seconds after its rotation, every session of that user is ended.

### Vehicle Service (`:4002`, or `/vehicles` via gateway `:8080`)
| Method | Path | Description |
|---|---|---|
| GET | `/vehicles` | List the authenticated user's vehicles |
| POST | `/vehicles` | Create a vehicle |
| GET | `/vehicles/:id` | Get one vehicle |
| GET | `/vehicles/:id/ownership` | `200 {"owned": true}` if the vehicle is the caller's, otherwise `404`. Used by the Service Log Service (the contract is in `libs/shared-types/src/ownership.ts`) |
| POST | `/vehicles/:id/mileage` | Log a new mileage reading |
| GET | `/health` | Health check |

### Service Log Service (`:4003`, or `/service-logs` via gateway `:8080`)
| Method | Path | Description |
|---|---|---|
| GET | `/service-logs?vehicleId=...` | List service logs for a vehicle |
| GET | `/service-logs/types` | List predefined service type presets |
| POST | `/service-logs` | Create a service log entry (publishes `service_log.created` event) |
| GET | `/health` | Health check |

Creating or listing logs asks the Vehicle Service (`VEHICLE_SERVICE_URL`) whether the vehicle belongs to the caller, passing on the caller's own access token. If the Vehicle Service cannot answer, the request fails with `503` and nothing is saved.

All routes except `/health` and `/service-logs/types` require
`Authorization: Bearer <accessToken>`.

---

## Further documentation

- **`docs/ARCHITECTURE.md`** — service boundaries, data ownership, event flow
- **`docs/ROADMAP.md`** — what's built vs. what's next (Reminder Service, Notification Service, File Service, Kubernetes manifests, Terraform)
- **`docs/CI_CD.md`** — how `.gitlab-ci.yml` maps to a self-managed GitLab CE + Kubernetes setup
- **`docs/NEXUS.md`** — routing npm, Gradle/Android, and Docker base-image dependencies through a self-hosted Nexus Repository instead of public registries
- **`mobile/README.md`** — mobile app: Android Studio + Xcode setup steps, project structure
- **`mobile/ANDROID_STUDIO_TROUBLESHOOTING.md`** — fixes for the common Gradle-sync-cascade errors on first import
