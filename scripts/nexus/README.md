# Nexus scripts

All need Python 3 only. Run from the project root. None of them has been
tried against your real Nexus until you run it; they were tested against a
stand-in server. Send me any error message (never a password).

| Script | What it does |
|---|---|
| `bootstrap.py setup` | creates the repositories and the Docker/npm login realms |
| `bootstrap.py users` | creates the `builder` and `publisher` accounts and their roles |
| `bootstrap.py check` | downloads one file through each group repository |
| `npm_token.py` | gets an npm token for a user and saves it to `secrets/` |
| `kind-nodes-registry.sh` | lets the Docker Desktop Kubernetes nodes pull from Nexus over HTTP |

Every `bootstrap.py` command is a preview unless you add `--apply`, skips what
already exists, and never changes or deletes an existing item.
The admin password is asked for (or read from `NEXUS_PASSWORD`).
Use `--url` or `--user` to change the Nexus address or user.

## Step 2a: repositories (done)
1. Make sure the Nexus container publishes ports 8082 and 8083.
   Check with `docker ps --format '{{.Names}}  {{.Ports}}'` on the VM.
2. `python3 scripts/nexus/bootstrap.py setup --apply`
3. `python3 scripts/nexus/bootstrap.py check`
4. Add `"insecure-registries": ["ali-devops:8081", "ali-devops:8083"]` to Docker
   Desktop's Docker Engine settings, restart, and `docker login ali-devops:8081`.

## Step 2b: use it

**Accounts and tokens**
1. `python3 scripts/nexus/bootstrap.py users` (preview), then add `--apply`.
   It asks for the two new passwords (12+ characters). Use a password manager.
2. `python3 scripts/nexus/npm_token.py` and enter the `builder` password.
3. `docker login ali-devops:8081` again, this time as `builder`.

**Try each ecosystem**
- npm:
  `export NEXUS_NPM_TOKEN="$(cat secrets/nexus_npm_token.txt)"`, then in `services/vehicle-service`:
  `npm install --dry-run`. Then look in Nexus: Browse, `npmjs-proxy`.
- Docker builds:
  `./scripts/linux/k8s-build-images.sh`. If the build says `ali-devops` cannot be found, first run
  `docker run --rm ali-devops:8081/docker-group/library/alpine:3.20 nslookup ali-devops` and send me the output.
  The build currently needs `@car-tracker/shared-types` in Nexus; if it fails on that, it is expected
  and fixed in the next step.
- Gradle: set the `systemProp.gradle.wrapper...` lines from `docs/NEXUS.md`, set
  `NEXUS_USERNAME` and `NEXUS_PASSWORD`, then in `mobile/android`: `./gradlew --version`
  (tests the Gradle download) and `./gradlew tasks --init-script nexus-init.gradle`.
- Cluster nodes: `./scripts/nexus/kind-nodes-registry.sh` and read its warnings.

## Limits
Community Edition: 40,000 components or 100,000 requests per day.
