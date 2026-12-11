# Nexus

Nexus 3.99 Community Edition, http://ali-devops:8081, running in Docker on ali-devops.

## Repositories created by step 2

| Name | Format | Type | Upstream or members | Docker port | Used for |
|---|---|---|---|---|---|
| npmjs-proxy | npm | proxy | https://registry.npmjs.org |  | npm packages |
| npm-hosted | npm | hosted | stored in Nexus |  | our own npm packages, such as shared-types |
| npm-group | npm | group | npm-hosted, npmjs-proxy |  | the one npm address for builds |
| maven-google | maven | proxy | https://dl.google.com/dl/android/maven2/ |  | Android libraries |
| maven-gradle-plugins | maven | proxy | https://plugins.gradle.org/m2/ |  | Gradle plugins |
| maven-android | maven | group | maven-releases, maven-central, maven-google, maven-gradle-plugins |  | the one Maven address for Android builds |
| docker-hub-proxy | docker | proxy | https://registry-1.docker.io |  | Docker Hub images |
| ghcr-proxy | docker | proxy | https://ghcr.io |  | GitHub Container Registry images |
| quay-proxy | docker | proxy | https://quay.io |  | Quay images |
| k8s-registry-proxy | docker | proxy | https://registry.k8s.io |  | Kubernetes images |
| docker-hosted | docker | hosted | stored in Nexus | 8083 | our own images (push here) |
| docker-group | docker | group | docker-hosted, docker-hub-proxy, ghcr-proxy, quay-proxy, k8s-registry-proxy | 8082 | the one Docker address for pulls |
| helm-hosted | helm | hosted | stored in Nexus |  | our own Helm charts |
| helm-hashicorp-proxy | helm | proxy | https://helm.releases.hashicorp.com |  | Vault chart |
| helm-gitlab-proxy | helm | proxy | https://charts.gitlab.io |  | GitLab Runner chart |
| raw-gradle-dist-proxy | raw | proxy | https://services.gradle.org/distributions/ |  | Gradle itself |
| raw-hosted | raw | hosted | stored in Nexus |  | loose files |

Existing repositories we did not create: maven-central, maven-public, maven-releases, maven-snapshots, nuget-group, nuget-hosted, nuget.org-proxy.

## Rules
- Builds and the cluster download only through the group repositories (`npm-group`, `maven-android`, `docker-group`).
- Our own images and charts go to `docker-hosted` (port 8083) and `helm-hosted`.
- Docker pulls go through port 8081 with path-based routing (`ali-devops:8081/docker-group/<image>`); pushes use port 8083. Both are plain HTTP, so Docker Desktop needs them in its insecure-registries list.
- Anonymous pulls are off until Anonymous Access is enabled in Nexus. That is a decision, listed on the Decisions page.

## Limits to watch
- Community Edition allows 40,000 components or 100,000 requests per day. Over either limit, new components cannot be added. Proxied files count. Check the Usage Center on the Nexus home page.

## Accounts
`builder` (read) and `publisher` (read and publish). `admin` is only for setting Nexus up.

## Not routed through Nexus yet
- GitLab CI (runner step).
- iOS: CocoaPods and RubyGems. Sonatype lists both as supported formats; they get added and tested with a real iOS build.
- Android SDK and NDK downloads, and operating-system packages inside images.
- Pushing our own images and charts (Helm step).
