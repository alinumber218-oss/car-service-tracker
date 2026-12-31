# Kubernetes manifests (legacy)

> **Superseded by Helm (step 5).** The services, PostgreSQL and RabbitMQ are deployed from `charts/` with the
> values in `deploy/` (see docs/HELM.md and docs/ENVIRONMENTS.md); secrets come from Vault (docs/VAULT.md).
> Database migrations are Liquibase (docs/LIQUIBASE.md). Do not deploy the application from here.

## What is left

- `base/minio/minio.yaml` - MinIO for file storage, in the namespace `car-tracker`. It has no chart and is replaced
  by Ceph in step 8.
- `base/namespace.yaml` - creates that namespace.
- `kind-cluster.yaml` - an example `kind` cluster definition, for anyone who prefers `kind` to Docker Desktop's
  built-in Kubernetes.

```bash
kubectl apply -k k8s/base      # MinIO only
kubectl delete -k k8s/base     # remove it again
```

The old Kustomize files for the services, PostgreSQL, RabbitMQ, the Ingress, the staging/production overlays and
the scripts that applied them were removed in milestone 06; they are in the Git history before that commit.
