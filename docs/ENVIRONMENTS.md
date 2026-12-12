# Bringing up an environment (step 5c)

Staging and production are separate namespaces (`car-tracker-staging`,
`car-tracker-production`), each with its own Gateway, Secrets, PostgreSQL and RabbitMQ.
This page is the order to build one. Replace `staging` with `production` for the other.
Vault will replace step 2 in step 5d. **Nothing on this page has been run yet.**

## What is installed

| Chart | Release | Contains |
|---|---|---|
| `charts/car-infra` | `infra` | PostgreSQL (StatefulSet, one volume), RabbitMQ |
| `charts/car-service` | `auth-service`, `core-service` | the services (step 5a) |
| `infra/gateway-api/` | not a chart | the Gateway of the environment (step 5b) |

MinIO is not part of an environment any more: the file service and its storage come in
step 8 (Ceph with an S3 gateway). The `reminder` and `notification` databases are not
created either, because those services do not exist yet.

PostgreSQL has a superuser (`postgres`) used only for administration and one login role
per service: `auth_svc` owns the `auth` database, `core_svc` owns `vehicle` and
`servicelog`. The services connect as their own role. The old setup used one all-powerful
`app_user` for everything.

## 1. Check the charts

```bash
./scripts/helm/check.sh
```

## 2. Secrets

```bash
./scripts/helm/create-env-secrets.sh staging
```

Creates `postgres-credentials`, `rabbitmq-credentials`, `auth-service-secrets` and
`core-service-secrets` with random passwords that agree with each other. It stops if
any of them exists. Then the registry pull secret, from a deploy token with the
`read_registry` scope (GitLab: Settings, Repository, Deploy tokens):

```bash
kubectl -n car-tracker-staging create secret docker-registry gitlab-registry \
  --docker-server=ali-devops:5050 --docker-username=<token name> --docker-password=<token>
```

The cluster nodes must also trust the plain-HTTP GitLab registry:

```bash
NEXUS_DOCKER_PORTS="8081 5050" ./scripts/nexus/kind-nodes-registry.sh
```

## 3. Infrastructure

```bash
helm upgrade --install infra charts/car-infra -n car-tracker-staging \
  -f deploy/infra/values-staging.yaml
kubectl -n car-tracker-staging rollout status statefulset/postgres --timeout=5m
kubectl -n car-tracker-staging rollout status deployment/rabbitmq --timeout=5m
kubectl -n car-tracker-staging exec statefulset/postgres -- psql -U postgres -c '\l'
```

`\l` must list `auth`, `vehicle` and `servicelog`.

## 4. The services

The image tag is the 8-character commit id of a commit whose `main` pipeline built the
images (GitLab: Deploy, Container registry):

```bash
TAG=$(git rev-parse --short=8 main)
for svc in auth-service core-service; do
  helm upgrade --install $svc charts/car-service -n car-tracker-staging \
    -f deploy/$svc/values.yaml -f deploy/$svc/values-staging.yaml --set image.tag=$TAG
done
kubectl -n car-tracker-staging get pods,httproute
```

Each install first runs the migration Job (a Helm hook); if it fails the install stops.
Look at it with `kubectl -n car-tracker-staging logs job/auth-service-migrate`.

## 5. Try it

```bash
SVC=$(kubectl -n envoy-gateway-system get svc -l gateway.envoyproxy.io/owning-gateway-namespace=car-tracker-staging -o jsonpath='{.items[0].metadata.name}')
kubectl -n envoy-gateway-system port-forward service/$SVC 8888:80
```

In a second terminal:

```bash
curl -si -H "Host: staging.car-tracker.local" http://localhost:8888/auth/health
```

## Start over

```bash
helm uninstall core-service auth-service infra -n car-tracker-staging
kubectl -n car-tracker-staging delete pvc postgres-storage-postgres-0
kubectl -n car-tracker-staging delete secret postgres-credentials rabbitmq-credentials auth-service-secrets core-service-secrets
```

The database volume is deleted by hand because a Helm uninstall keeps it. The roles and
databases are created only when the volume is empty.

## Known limits

- Secrets live in Kubernetes only; there is no backup of them until Vault (step 5d).
- PostgreSQL has one replica, no backup and a `ReadWriteOnce` volume.
- RabbitMQ keeps its data in `emptyDir`, so queues are lost when the pod restarts.
- The pod security settings of PostgreSQL and RabbitMQ are the images' defaults.
