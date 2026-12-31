# Database migrations with Liquibase (step 6)

Liquibase replaces the small Node runner that executed every `.sql` file on each start. It keeps a table
(`databasechangelog`) in each database that records which changes already ran, with a checksum, so a
schema change after the first one can be applied exactly once. **Sub-step 6a: written, not yet run.**

## Decisions

| Topic | Choice |
|---|---|
| Where it runs | A separate image per service (`car-migrations-<service>`), not the service image: the service images stay small and contain no Java |
| Edition and version | Liquibase Community 5.x, the vendor's Docker image `liquibase/liquibase` (alpine variant), through the Nexus Docker group (`ali-devops:8081/docker-group/liquibase/liquibase`; it is not available as `library/liquibase`) |
| Driver | Liquibase 5 ships no database drivers. The PostgreSQL JDBC driver is fetched through the Nexus Maven proxy by `scripts/liquibase/fetch-driver.sh` before the build (checked against a pinned SHA-256), so the image build itself needs no network |
| Changelogs | Formatted SQL, one folder per database, next to the service: `services/<service>/db/changelog/` |
| Existing databases | No baseline step: the `001` SQL is written to be repeatable (`IF NOT EXISTS`, `ON CONFLICT DO NOTHING`), so the first Liquibase run applies it harmlessly and records it |
| Credentials | The services' existing URLs (`DATABASE_URL`, `VEHICLE_DATABASE_URL`, `SERVICELOG_DATABASE_URL`) from the same Secrets; the wrapper splits them into what Liquibase needs |

## Licence note

Since version 5.0 Liquibase Community is published under the Functional Source License, not an OSI open
source licence: free to use inside your own project, restricted for products that compete with Liquibase.
That is fine for this project. If you ever distribute it, check the terms first; the Flyway or
4.x lines are the alternatives.

## Layout

```
services/auth-service/db/changelog/        changelog.xml, 001-init.sql
services/vehicle-service/db/changelog/vehicle/          changelog.xml, 001-init.sql
services/service-log-service/db/changelog/servicelog/   changelog.xml, 001-init.sql
db/liquibase/Dockerfile                    the migration image (build from the repository root)
db/liquibase/run-migrations.sh             splits the URLs, runs "liquibase update" per database
db/liquibase/versions.env                  image tag, driver version and checksum (pin-versions.sh)
scripts/liquibase/fetch-driver.sh          downloads and verifies the driver into db/liquibase/driver/ (not committed)
scripts/liquibase/pin-versions.sh          chooses and pins those versions through Nexus
scripts/liquibase/test.sh                  tries it all in a throwaway PostgreSQL
```

The old files in `services/*/src/db/migrations/` stay until the Helm hook switches over (6b).

## Add a schema change

1. Create `002-<what>.sql` next to `001-init.sql`, starting with
   `--liquibase formatted sql`, a blank line and `--changeset car-tracker:<service>-002-<what>`.
2. Add `<include file="002-<what>.sql" relativeToChangelogFile="true"/>` to `changelog.xml`.
3. **Never edit a file that has run**: its checksum is stored and Liquibase stops when it changes.

## Pin the versions

```bash
./scripts/liquibase/pin-versions.sh
```

Checks that the image exists in Nexus, downloads the newest PostgreSQL driver the Maven proxy knows,
compares it with the SHA-1 Maven Central publishes next to it, and writes `db/liquibase/versions.env`.
Use `LIQUIBASE_TAG=...` or `PGJDBC_VERSION=...` to choose others.

## Try it without touching an environment

```bash
./scripts/liquibase/test.sh
```

Builds both images, loads them into the cluster nodes and, in a throwaway PostgreSQL, checks that
empty databases are created, a second run changes nothing and databases made by the old runner are
adopted. Every line must say `PASS`. The namespace `liquibase-test` is deleted afterwards.

## Plan

| Sub-step | What |
|---|---|
| 6a | Changelogs, the image, the wrapper, the test (this page) |
| 6b | CI builds and pushes the two migration images; the chart's pre-install/pre-upgrade hook runs them instead of `node dist/db/migrate.js`; the old runner and SQL are removed |
| 6c | Try it on staging, then production; record it; close the milestone |

## Not done yet

- The CI jobs, the Helm hook and the numeric user the hook needs (`runAsNonRoot` requires a number;
  the test prints which user the image runs as).
- No rollback changesets: a failed change is fixed forward with a new file.
