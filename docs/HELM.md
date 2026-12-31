# Helm charts and environments

How the services are deployed to Kubernetes. This replaces the Kustomize files in
`k8s/` step by step (step 5 of the roadmap). Nothing here has been installed yet.

## Decisions

| Topic | Choice |
|---|---|
| Packaging | Helm. One reusable chart, `charts/car-service`, installed once per service and environment |
| Environments | Two, separate namespaces: `car-tracker-staging` and `car-tracker-production`, each with its own Gateway, Secrets and database |
| Routing | Gateway API (`HTTPRoute` per service, one `Gateway` per environment), not Ingress |
| Secrets | HashiCorp Vault. The chart never holds secrets; it reads an existing Secret |
| Images | `ali-devops:5050/mygroup/car-service/<service>:<commit sha>` from the GitLab registry |

## Layout

```
charts/car-service/            the chart (deployment, service, configmap, migrate hook, HTTPRoute, HPA)
deploy/auth-service/
  values.yaml                  settings shared by every environment
  values-staging.yaml          replicas, hostname, CORS origin
  values-production.yaml
deploy/vehicle-service/        same three files
deploy/service-log-service/    same three files
scripts/helm/check.sh          lint and render every service and environment
```

Values are layered: chart defaults, then `deploy/<service>/values.yaml`, then
`values-<environment>.yaml`, then `--set image.tag=<sha>` at deploy time.

## Check the chart (no cluster needed)

```bash
brew install helm        # once
./scripts/helm/check.sh
./scripts/helm/check.sh show     # also prints the rendered auth-service manifest for staging
```

## Install a service

```bash
helm upgrade --install auth-service charts/car-service \
  -n car-tracker-staging --create-namespace \
  -f deploy/auth-service/values.yaml -f deploy/auth-service/values-staging.yaml \
  --set image.tag=<commit sha>
```

Use `-n car-tracker-production` and `values-production.yaml` for production. The
release is named after the service, so the Kubernetes objects are `auth-service`
`vehicle-service` and `service-log-service`.

## What must exist first, per namespace

1. **The Gateway** named `car-tracker-gateway` (step 5b). Without it the HTTPRoute is
   accepted but not attached. Set `route.enabled=false` to install without it.
2. **The databases and RabbitMQ** (step 5c). The migrate hook and the services need them.
3. **The Secrets** `auth-service-secrets`, `vehicle-service-secrets` and `service-log-service-secrets`. Until Vault
   delivers them (step 5d), create them by hand and never commit them:

   | Secret | Keys |
   |---|---|
   | `auth-service-secrets` | `DATABASE_URL`, `JWT_ACCESS_SECRET`, `JWT_REFRESH_SECRET` |
   | `vehicle-service-secrets` | `VEHICLE_DATABASE_URL`, `JWT_ACCESS_SECRET` |
   | `service-log-service-secrets` | `SERVICELOG_DATABASE_URL`, `JWT_ACCESS_SECRET`, `RABBITMQ_URL` |

   `JWT_ACCESS_SECRET` must be identical in all three. `RABBITMQ_URL` is in the Secret
   (it contains the password); the old ConfigMap held it in plain text.

   ```bash
   kubectl -n car-tracker-staging create secret generic auth-service-secrets \
     --from-literal=DATABASE_URL='postgresql://USER:PASSWORD@postgres:5432/auth' \
     --from-literal=JWT_ACCESS_SECRET="$(openssl rand -hex 32)" \
     --from-literal=JWT_REFRESH_SECRET="$(openssl rand -hex 32)"
   ```
4. **A pull secret for the GitLab registry**, because the project is private. Create a
   deploy token with the `read_registry` scope (Settings, Repository, Deploy tokens), then:

   ```bash
   kubectl -n car-tracker-staging create secret docker-registry gitlab-registry \
     --docker-server=ali-devops:5050 --docker-username=<token name> --docker-password=<token>
   ```

   and add `imagePullSecrets: [{ name: gitlab-registry }]` to the values. The nodes also
   need to trust the plain-HTTP registry: `NEXUS_DOCKER_PORTS="8081 5050" ./scripts/nexus/kind-nodes-registry.sh`.

## How the migration hook works

`templates/migrate-job.yaml` is a Helm hook (`pre-install`, `pre-upgrade`): the
migrations run, and must succeed, before a new version starts. A hook runs before the
chart's other objects exist, so it uses only the Secret. If it fails the release fails
and the old pods keep running.

## Plan for the rest of step 5

| Sub-step | What | Notes |
|---|---|---|
| 5a | This chart and the values | done, needs `helm lint` on your machine |
| 5b | Gateway API controller and one Gateway per environment | Envoy Gateway is the candidate; check the compatibility matrix against the cluster's Kubernetes version before installing |
| 5c | Infrastructure per environment: PostgreSQL, RabbitMQ, MinIO | converts `k8s/base/postgres`, `rabbitmq`, `minio`; passwords from Secrets |
| 5d | Vault, with the Vault Secrets Operator syncing Vault paths into the Secrets above | chart from `helm-hashicorp-proxy` in Nexus; separate Vault paths per environment |
| 5e | Publish the chart to `helm-hosted`, replace the deploy jobs with `helm upgrade`, reinstall the runner from `helm-gitlab-proxy` | closes the work item "Create Helm charts and publish them to Nexus" |

## Not done yet

- No NetworkPolicy, PodDisruptionBudget or autoscaling (the HPA template exists but is
  off: Docker Desktop has no metrics-server).
- The root filesystem is read-only with `/tmp` writable; if a service needs another
  writable path, add an `emptyDir` for it.
- The staging and production hostnames (`staging.car-tracker.local`, `car-tracker.local`)
  are local placeholders.
