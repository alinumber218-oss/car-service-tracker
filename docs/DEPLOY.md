# Deploying from the pipeline (step 5e-2)

Every commit on `main` that passes the scans is deployed to **staging** with Helm. **Production**
waits for a click on the manual job `deploy-production`. **Nothing here has run yet.**

## What a deploy does

Two jobs in `.gitlab-ci.yml`, same script, different environment:

1. read the environment's credentials from the protected file variable `KUBECONFIG_DEPLOY`;
2. for `auth-service`, `vehicle-service` and `service-log-service`: `helm upgrade --install` from the charts **in the commit**
   (`charts/car-service` with `deploy/<service>/values.yaml` and `values-<environment>.yaml`),
   with `image.tag` set to the commit's 8-character id, which is the tag the build job pushed;
3. `--rollback-on-failure` (`--atomic` on older Helm): if the migration hook or the rollout fails,
   Helm puts the previous release back and the job fails.

The charts are deployed from the repository, not from Nexus, so the deployed chart always matches
the commit. The packages in `helm-hosted` are for other consumers; they change only when a chart's
`version` is raised.

Not deployed by the pipeline: the infrastructure chart (PostgreSQL, RabbitMQ), `car-vault-sync`, the
Gateways, Vault itself. They change rarely and are installed by hand (docs/ENVIRONMENTS.md).

## One-time setup per environment

```bash
./scripts/deploy/setup-deployer.sh staging
./scripts/deploy/setup-deployer.sh production
```

Needs `GITLAB_TOKEN` (api scope) exported. For each environment it creates a service account
`ci-deployer` whose Role exists **only in that environment's namespace**, packs its token into a
kubeconfig and stores it as the GitLab file variable `KUBECONFIG_DEPLOY`, scoped to that environment
and **protected**: only pipelines on protected branches receive it, and only jobs of that
environment. It makes `main` a protected branch if it is not, and checks what the account may and
may not do (six lines, each `PASS`).

What the Role allows, in its own namespace: services, config maps, service accounts, deployments,
jobs, autoscalers and Gateway routes (create, change, delete); pods and replica sets (read, to wait
for a rollout); Secrets (read and write: Helm stores each release in one, which also exposes the
namespace's other Secrets to this account). Nothing in other namespaces, nothing cluster-wide.

## Roll back by hand

```bash
helm history auth-service -n car-tracker-staging
helm rollback auth-service <revision> -n car-tracker-staging
```

## Rotate the credentials

Run the setup script again: it refreshes the variable. To cut the old token off, delete the Secret
`ci-deployer-token` in the namespace before running it (the script creates a new one).

## Known limits

- The token does not expire (it is a service-account token Secret).
- A job on `main` can deploy to staging without anyone looking; production needs a click, but the
  person who clicks is not checked beyond GitLab's own permissions.
- No smoke test runs after a deploy (`./scripts/helm/smoke-test.sh <environment>` is run by hand).
- Vault must be unsealed for new secrets to sync, but a deploy does not need it: the Kubernetes
  Secrets already exist.
