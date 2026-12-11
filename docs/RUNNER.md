# GitLab runner on Kubernetes

How the CI runner for this project is installed and what is special about this
setup (Docker Desktop's three-node Kubernetes on an Apple-silicon Mac, GitLab 19.6.2
in a VM called `ali-devops`). The values live in `infra/gitlab-runner/values.yaml`.

## What is installed

- Chart `gitlab/gitlab-runner` **0.95.2** (app version 19.6.2, matching GitLab).
- Namespace `gitlab-runner`, release `gitlab-runner`, one manager pod.
- A **project runner** that runs untagged jobs, created in GitLab under
  Settings -> CI/CD -> Runners -> New project runner. It uses a runner
  **authentication token** (`glrt-...`), not the old registration token.
- The token is stored only in the Kubernetes secret `gitlab-runner-secret`
  (keys `runner-token` and `runner-registration-token`, the latter empty).
  It is not in Git. Never paste it into a chat or a log.

## Install from scratch

1. In GitLab create the project runner (untagged jobs allowed) and copy the token.
2. Put the token in the cluster:

   ```bash
   read -s RUNNER_TOKEN
   kubectl create namespace gitlab-runner
   kubectl -n gitlab-runner create secret generic gitlab-runner-secret \
     --from-literal=runner-token="$RUNNER_TOKEN" \
     --from-literal=runner-registration-token=""
   ```

3. Install the chart. Use a chart version whose app version matches GitLab:

   ```bash
   helm repo add gitlab https://charts.gitlab.io
   helm repo update
   helm search repo gitlab/gitlab-runner --versions | head -5
   helm install gitlab-runner gitlab/gitlab-runner -n gitlab-runner \
     -f infra/gitlab-runner/values.yaml --version 0.95.2
   ```

4. Change settings later with `helm upgrade` (not `helm install` again; that fails
   with "cannot reuse a name that is still in use").

## Why the values file looks like it does

| Setting | Reason |
|---|---|
| `hostAliases` and `host_aliases` for `ali-devops` -> `192.168.64.2` | Pods do not see your Mac's `/etc/hosts`. The manager needs the name to reach GitLab, and every job pod needs it to clone the repository and reach Nexus. |
| `privileged = true` | Build jobs use Docker-in-Docker. Any job on this runner can then take over its node, which is acceptable only for a private cluster. |
| `request_concurrency = 4` | The runner warned that 1 can delay jobs during long polling. |
| `serviceAccount.create: true` | Silences a chart warning; the chart creates one anyway. |
| `helper_image` pinned to `arm64-v19.6.2` | The nodes are arm64, but the runner asked for an `x86_64` helper image and the pull failed. |
| `pull_policy = ["if-not-present"]` | Nodes reuse an image they already have, so jobs do not depend on a pull succeeding each time. |

## Known problem: nodes cannot pull some images

On this machine the nodes failed to pull the helper image from
`registry.gitlab.com` (`short read: expected 364 bytes but got 0: unexpected EOF`),
while the Mac itself could pull it. The workaround is to pull on the Mac and
import the image into each worker node:

```bash
docker pull --platform linux/arm64 <image>
for n in desktop-worker desktop-worker2; do
  docker save <image> | docker exec -i $n ctr -n k8s.io images import -
done
```

Done so far for: the runner helper image, `node:24-alpine`, `python:3.12-alpine`
and `postgres:16-alpine`. Check what a node has with
`docker exec desktop-worker ctr -n k8s.io images ls -q`.
Images imported this way are lost if Docker Desktop's Kubernetes is reset.
Any new image a job needs (gitleaks, trivy, docker, docker:dind, kubectl,
sonar-scanner) may need the same treatment if its download fails.

## Images come from Nexus

Every image a pipeline job uses (job images, tools, the build's base image and the
Docker-in-Docker daemon) is pulled through the Nexus Docker group with path-based
routing: `ali-devops:8081/docker-group/<Docker Hub name>`, for example
`ali-devops:8081/docker-group/library/node:24-alpine` or
`ali-devops:8081/docker-group/aquasec/trivy:latest`. The address is the
`NEXUS_DOCKER_HOST` variable in `.gitlab-ci.yml`.

- The Kubernetes nodes need to trust the plain-HTTP registry and resolve
  `ali-devops`: run `NEXUS_DOCKER_PORTS=8081 ./scripts/nexus/kind-nodes-registry.sh`
  after Docker Desktop's cluster is created or reset, and check
  `docker exec desktop-worker crictl pull ali-devops:8081/docker-group/library/alpine:3.20`.
- The Docker-in-Docker daemon in build jobs is started with
  `--insecure-registry` for `ali-devops:5050` (GitLab registry) and
  `ali-devops:8081` (Nexus).
- Your Mac's Docker Desktop also needs `ali-devops:8081` in `insecure-registries`.
- Still not from Nexus: the runner helper image (`registry.gitlab.com`, imported by
  hand) and the Trivy vulnerability database (`mirror.gcr.io`, kept in `/trivy-cache`
  on each node). `scripts/ci/preload-images.sh` pulls from Docker Hub and is no longer
  needed for job images.

## Checks

- GitLab: Settings -> CI/CD -> Runners shows the runner with a green dot.
- Cluster: `kubectl -n gitlab-runner get pods` shows the manager `1/1 Running`.
- Manager log: `kubectl -n gitlab-runner logs deploy/gitlab-runner | tail`.

## Not done yet

- The plan asks for the chart to come from Nexus. It was installed from
  `https://charts.gitlab.io` because Nexus has no Helm repository yet (step 5).
