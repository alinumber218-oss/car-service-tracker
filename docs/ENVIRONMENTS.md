# Bringing up an environment (step 5c)

Staging and production are separate namespaces (`car-tracker-staging`,
`car-tracker-production`), each with its own Gateway, Secrets, PostgreSQL and RabbitMQ.
This page is the order to build one. Replace `staging` with `production` for the other.
Vault will replace step 2 in step 5d. Verified on staging on 2026-12-12 (smoke test passes); production has not been brought up yet.

## What is installed

| Chart | Release | Contains |
|---|---|---|
| `charts/car-infra` | `infra` | PostgreSQL (StatefulSet, one volume), RabbitMQ |
| `charts/car-service` | `auth-service`, `vehicle-service`, `service-log-service` | the services (step 5a) |
| `infra/gateway-api/` | not a chart | the Gateway of the environment (step 5b) |

MinIO is not part of an environment any more: the file service and its storage come in
step 8 (Ceph with an S3 gateway). The `reminder` and `notification` databases are not
created either, because those services do not exist yet.

PostgreSQL has a superuser (`postgres`) used only for administration and one login role
per service: `auth_svc` owns the `auth` database, `vehicle_svc` owns `vehicle` and
`servicelog_svc` owns `servicelog`. Each service connects as its own role, and only the owner
can connect to its database. (Environments built before step 7 had one shared `core_svc` role;
`scripts/vault/split-db-roles.sh` converts them and
`scripts/vault/cleanup-core-leftovers.sh` removes the old role.) The old setup used one all-powerful
`app_user` for everything.

## 1. Check the charts

```bash
./scripts/helm/check.sh
```

## 2. Secrets

**With Vault (step 5d, preferred):** Vault holds the secrets and the Vault
Secrets Operator writes them into the namespace as the Secrets below (docs/VAULT.md). For a
new environment:

```bash
./scripts/vault/seed-env.sh production
helm upgrade --install vault-sync charts/car-vault-sync -n car-tracker-production \
  -f deploy/vault-sync/values-production.yaml
```

Staging was converted with `scripts/vault/import-from-k8s.sh staging`. The rest of this step
(the pull secret and the node settings) is the same. **Without Vault** (a cluster that has none)
use the script below.

```bash
./scripts/helm/create-env-secrets.sh staging
```

Creates `postgres-credentials`, `rabbitmq-credentials`, `auth-service-secrets` and
`vehicle-service-secrets` and `service-log-service-secrets` with random passwords that agree with each other. It stops if
any of them exists. Then the registry pull secret. It needs a deploy token with only the
`read_registry` scope (a token with `read_repository` is refused with 403 when pulling).
`GITLAB_TOKEN` is a personal token with the `api` scope; this creates the deploy token
through the API and puts it straight into the Secret without printing it:

```bash
TOKEN=$(curl -s -X POST -H "PRIVATE-TOKEN: $GITLAB_TOKEN" -H "Content-Type: application/json" \
  -d '{"name":"k8s-registry-pull","scopes":["read_registry"],"username":"k8s-registry-pull"}' \
  http://ali-devops:8080/api/v4/projects/1/deploy_tokens | python3 -c "import sys,json; print(json.load(sys.stdin).get('token',''))")
[ -n "$TOKEN" ] && echo "token created" || echo "FAILED, no token returned"
kubectl -n car-tracker-staging create secret docker-registry gitlab-registry \
  --docker-server=ali-devops:5050 --docker-username=k8s-registry-pull --docker-password="$TOKEN"
unset TOKEN
```

A deploy token's username must be unique in the project, so use a different `name` and
`username` (for example `k8s-registry-pull-production`) when you do this for production.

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
for svc in auth-service vehicle-service service-log-service; do
  helm upgrade --install $svc charts/car-service -n car-tracker-staging \
    -f deploy/$svc/values.yaml -f deploy/$svc/values-staging.yaml --set image.tag=$TAG
done
kubectl -n car-tracker-staging get pods,httproute
```

Each install first runs the migration Job (a Helm hook); if it fails the install stops.
Look at it with `kubectl -n car-tracker-staging logs job/auth-service-migrate`.

## 5. Try it

```bash
./scripts/helm/smoke-test.sh staging
```

It opens a temporary port-forward, registers a user through the Gateway, logs in,
creates a vehicle (vehicle-service accepts auth-service's token), lists it, adds a service log
(service-log-service asks vehicle-service who owns the vehicle), refreshes the token pair, logs out
and checks that requests without a token are refused. Every line must say `PASS`. It leaves one test user
and one vehicle in that environment's database.

## Start over

```bash
for r in service-log-service vehicle-service core-service auth-service infra; do helm uninstall $r -n car-tracker-staging 2>/dev/null || true; done
kubectl -n car-tracker-staging delete pvc postgres-storage-postgres-0 --ignore-not-found
kubectl -n car-tracker-staging delete secret postgres-credentials rabbitmq-credentials auth-service-secrets vehicle-service-secrets service-log-service-secrets core-service-secrets --ignore-not-found
kubectl -n car-tracker-staging get pods,pvc,secret
```

Each release is uninstalled on its own, so one that is already gone does not stop the rest. The database volume is deleted by hand because a Helm uninstall keeps it; the pull secret `gitlab-registry` is kept. The roles and
databases are created only when the volume is empty.

## Known limits

- Secrets live in Kubernetes only; there is no backup of them until Vault (step 5d).
- PostgreSQL has one replica, no backup and a `ReadWriteOnce` volume.
- RabbitMQ keeps its data in `emptyDir`, so queues are lost when the pod restarts.
- The pod security settings of PostgreSQL and RabbitMQ are the images' defaults.
