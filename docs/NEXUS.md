# Using our Nexus for downloads

Nexus 3.99 Community Edition runs in Docker on the VM `ali-devops`:
web page and repositories on port **8081**, Docker pulls on **8081** (path-based routing, `ali-devops:8081/docker-group/<image>`), Docker
pushes on **8083**. All three are plain HTTP, so use this only inside our own
network. The repository list is in the project wiki (page "Nexus") and in
`scripts/nexus/repos.json`.

Builds ask one **group** repository per ecosystem. A group combines our own
hosted packages with a proxy of the public source; Nexus fetches from the
internet on the first request and keeps a copy.

| Ecosystem | Address | Used by |
|---|---|---|
| npm | `http://ali-devops:8081/repository/npm-group/` | all four `.npmrc` files |
| Maven / Gradle | `http://ali-devops:8081/repository/maven-android/` | `mobile/android` |
| Gradle itself | `http://ali-devops:8081/repository/raw-gradle-dist-proxy/` | `gradle-wrapper.properties` |
| Docker pulls | `ali-devops:8081/docker-group/library/<image>` | Dockerfiles, `docker-compose.yml` |
| Docker pushes | `ali-devops:8083/<name>` | later steps (CI, Helm) |

## Accounts
Day-to-day work uses two service accounts, not `admin`:

| User | Role | For |
|---|---|---|
| `builder` | `project-reader` | builds, npm installs, cluster pulls |
| `publisher` | `project-publisher` | pushing images, charts and packages |

Create them once with `python3 scripts/nexus/bootstrap.py users --apply`.
Passwords are typed in and never stored in this repository.

## npm
1. `python3 scripts/nexus/npm_token.py` saves a token for `builder` to
   `secrets/nexus_npm_token.txt` (ignored by Git).
2. In the shell that runs npm:
   `export NEXUS_NPM_TOKEN="$(cat secrets/nexus_npm_token.txt)"`
   npm fails with "Failed to replace env in config" if this is not set.
3. Docker builds read the same file as a BuildKit secret, so the token never
   ends up in an image layer. A missing or empty token now means Nexus answers
   401, because anonymous access is off.

`@car-tracker/shared-types` must exist in `npm-hosted` for the isolated Docker
builds (`npm run build && npm publish` in `libs/shared-types`, logged in as
`publisher`). That is handled in the code-fix step.

## Android
Set `NEXUS_USERNAME=builder` and `NEXUS_PASSWORD` in the shell that runs
Gradle, or `nexusUsername` / `nexusPassword` in `~/.gradle/gradle.properties`.

`build.gradle` covers the Android Gradle, Kotlin and React Native plugins.
`nexus-init.gradle` covers everything else, including the repositories the
React Native plugin adds by itself, and the plugin portal. Copy it to
`~/.gradle/init.d/` or pass `--init-script nexus-init.gradle`.

The Gradle download itself needs credentials too. Gradle's wrapper does not read
environment variables for this. Put the following in `~/.gradle/gradle.properties`
(Gradle warns that these travel unencrypted over HTTP):

    systemProp.gradle.wrapperUser=builder
    systemProp.gradle.wrapperPassword=<password>

## Docker images
The Dockerfiles must be built from the **repository root** (the services are npm
workspaces sharing one lockfile and `libs/shared-types`):
`docker build -f services/vehicle-service/Dockerfile ... .` - or run
`./scripts/linux/k8s-build-images.sh`. Building inside `services/<name>` fails
with `"/tsconfig.json": not found`-style errors. Images use Node 24 LTS.

Dockerfiles default to `BASE_REGISTRY=ali-devops:8081/docker-group/library`. Needs
`ali-devops:8081` in Docker's insecure-registries list and
`docker login ali-devops:8081` (user `builder`). To bypass Nexus once:
`NEXUS_DOCKER_PROXY=docker.io/library ./scripts/linux/k8s-build-images.sh`.

The `minio/minio` image in `docker-compose.yml` and `k8s/base/minio` has been
removed from Docker Hub by its maintainer, so it cannot be pulled from anywhere
reliable. It is replaced by Ceph in a later step.

## Kubernetes nodes
Docker Desktop's multi-node cluster runs each node as a container with its own
image store, so it must be told that Nexus is a plain-HTTP registry:
`./scripts/nexus/kind-nodes-registry.sh`. Run it again whenever the cluster is
reset. Images built on the Mac may not be visible to those nodes; the plan is to
push them to `ali-devops:8083` and pull them from Nexus (Helm step).

## Not routed through Nexus yet
- **GitLab CI** still uses public registries (changed in the runner step).
- **iOS:** CocoaPods and RubyGems (`Podfile`, `Gemfile`). Sonatype lists
  CocoaPods and RubyGems as supported formats; they will be added and tested
  with a real iOS build in the mobile step. An earlier version of this file said
  Nexus has no CocoaPods format; that was wrong.
- **Android SDK and NDK** downloads (done by Android Studio's SDK manager).
- Operating-system packages (apt, apk) used inside images.
- Everything inside a container that is not a base image or an npm package.

## Limits
Community Edition allows 40,000 components or 100,000 requests per day. Over
either limit, new components cannot be added. Proxied files count. Watch the
Usage Center on the Nexus home page.
