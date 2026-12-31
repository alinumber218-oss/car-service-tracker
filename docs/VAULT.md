# Vault (step 5d)

Vault holds the passwords and keys that the Kubernetes Secrets used to hold. It runs
**inside this cluster**, in the namespace `vault`. This page is sub-step 5d-1: install,
initialize, unseal (done and verified on 2026-12-13), then 5d-2 (store, policies, login: done and
verified) and 5d-3/5d-4 (operator and import: written, not yet run).

## Decisions

| Topic | Choice |
|---|---|
| Where | Inside the cluster, namespace `vault` (pods log in with their service account) |
| Chart | `hashicorp/vault` 0.34.0 (Vault 2.0.3), through the Nexus proxy `helm-hashicorp-proxy` |
| Storage | Integrated Raft storage on a 2 Gi volume, one replica |
| Injector | Off. Secrets reach the pods through the Vault Secrets Operator (5d-3), which writes ordinary Kubernetes Secrets with the names the charts already read |
| Environments | One Vault. Staging and production get their own path, policy and role (5d-2), so staging cannot read production |
| TLS | None inside the cluster (lab setup); see "Not done yet" |

Versions come from the vendor's chart page in December 2026: chart 0.34.0 carries
Vault 2.0.3 and is tested on Kubernetes 1.32 to 1.36; the cluster runs 1.36.4. I have
no experience with Vault 2.x, so if something behaves unexpectedly, chart 0.32.0
(Vault 1.21.2) is the fallback.

## 1. Check before installing (read-only)

```bash
helm repo add hashicorp http://ali-devops:8081/repository/helm-hashicorp-proxy/
helm repo update
helm search repo hashicorp/vault --versions | head -4
helm show values hashicorp/vault --version 0.34.0 | grep -n "tlsDisable\|setNodeId\|storageClass\|^  image:\|disable_mlock" | head
```

You want 0.34.0 with app version 2.0.3, and the keys `global.tlsDisable`, `server.image`,
`server.dataStorage.storageClass` and `server.ha.raft.setNodeId`. If one is missing, tell me.

The image comes through the Nexus Docker group:

```bash
docker exec desktop-worker crictl pull ali-devops:8081/docker-group/hashicorp/vault:2.0.3
```

## 2. Install

```bash
helm upgrade --install vault hashicorp/vault -n vault --create-namespace --version 0.34.0 \
  -f infra/vault/values.yaml --dry-run | head -5
helm upgrade --install vault hashicorp/vault -n vault --create-namespace --version 0.34.0 \
  -f infra/vault/values.yaml
kubectl -n vault get pods
```

`vault-0` becomes `Running` but `0/1` ready: a Vault that is not initialized is not ready.

## 3. Initialize and unseal (once)

```bash
./scripts/vault/init.sh
```

It creates 5 unseal keys (any 3 open Vault) and a root token, saves them to
`~/.car-tracker-vault/init.json` (outside the repository, readable only by you) and
unseals. **Back that file up immediately**, in a password manager and an offline copy.
Without it a sealed Vault can never be opened and its data is lost. The root token gives
full control; it is used only for the setup steps and is replaced by narrow roles later.

Check:

```bash
kubectl -n vault get pods            # vault-0 1/1 Running
kubectl -n vault exec vault-0 -- vault status | grep -E "Initialized|Sealed|Version|Storage Type"
```

You want `Initialized true`, `Sealed false`, `Storage Type raft`.

## After a restart

The cluster can restart without warning (it did, on the first day). 
Whenever the Vault pod restarts (cluster restart, node drain, upgrade) Vault starts sealed:

```bash
./scripts/vault/unseal.sh
```

Services keep running from the Kubernetes Secrets that already exist; a sealed Vault only
stops *new* syncs.

## 5d-2: store, policies and Kubernetes login

```bash
./scripts/vault/configure.sh
./scripts/vault/check-isolation.sh
```

`configure.sh` is safe to repeat. It uses the root token from `init.json` (and removes it
from the pod when it finishes) to create:

- a key-value store (version 2) at `kv/`; secrets live at `kv/<environment>/<name>`;
- one read-only policy per environment: `staging-read` (only `kv/*/staging/*`) and
  `production-read` (only `kv/*/production/*`);
- Kubernetes authentication, and a role per environment (`staging`, `production`) that
  only the service account `vault-secrets-sync` of that environment's namespace can use.

`check-isolation.sh` proves it instead of trusting it: it writes a test secret in each
environment, logs in the way the operator will (with a short-lived token of each namespace's
service account) and checks that staging can read `kv/staging/` but not `kv/production/`,
the other way round, and that production's service account cannot use the staging role.
Every line must say `PASS`. It creates the service account `vault-secrets-sync` in both
namespaces if it is missing and deletes its test secrets afterwards.

## 5d-3: the Vault Secrets Operator

The operator reads Vault paths and writes ordinary Kubernetes Secrets, so the service charts
do not change. Install it first:

```bash
helm search repo hashicorp/vault-secrets-operator --versions | head -4
helm show values hashicorp/vault-secrets-operator --version <version> | grep -n -A8 "manager:" | head -30
```

Use the newest version listed (the release notes name 2.0.0 as of 2026-11-12). Check that the
`manager.image.repository` key in the second command matches `infra/vault/vso-values.yaml`,
then:

```bash
helm upgrade --install vault-secrets-operator hashicorp/vault-secrets-operator \
  -n vault-secrets-operator-system --create-namespace --version <version> \
  -f infra/vault/vso-values.yaml
kubectl -n vault-secrets-operator-system rollout status deployment --timeout=5m
kubectl get crd | grep secrets.hashicorp.com
```

Then check the field names the chart `charts/car-vault-sync` uses against the installed
definitions (I have not seen the 2.0 schema):

```bash
kubectl explain vaultconnection.spec
kubectl explain vaultauth.spec.kubernetes
kubectl explain vaultstaticsecret.spec.destination.transformation
```

You need `audiences`, `role` and `serviceAccount` under `kubernetes`, and `create`, `overwrite`
and `name` under `destination`, and `transformation.excludeRaw` (it keeps a JSON copy of all values out
of the Secret, where it would become an extra environment variable in every pod).

## 5d-4: import the staging secrets, then sync

Before changing anything, note a fingerprint of each Secret (it prints no value):

```bash
for s in postgres-credentials rabbitmq-credentials auth-service-secrets vehicle-service-secrets service-log-service-secrets; do
  printf '%s ' $s; kubectl -n car-tracker-staging get secret $s -o jsonpath='{.data}' | shasum | cut -c1-12
done
```

Then copy the values into Vault and start the sync:

```bash
./scripts/helm/check.sh
./scripts/vault/import-from-k8s.sh staging
helm upgrade --install vault-sync charts/car-vault-sync -n car-tracker-staging \
  -f deploy/vault-sync/values-staging.yaml
kubectl -n car-tracker-staging get vaultstaticsecret
```

Run the fingerprint loop again after a minute: **every line must be the same as before**, which
shows Vault holds exactly what the running database and services already use. The status of each
`VaultStaticSecret` (`kubectl -n car-tracker-staging describe vaultstaticsecret auth-service-secrets`)
should show no errors.

Test that Vault is now the source: delete a Secret nothing is reading at this moment and watch
the operator bring it back:

```bash
kubectl -n car-tracker-staging delete secret rabbitmq-credentials
sleep 15; kubectl -n car-tracker-staging get secret rabbitmq-credentials
```

Running pods keep their values; they read a Secret only when they start.

**A new environment** (production) skips the import: `./scripts/vault/seed-env.sh production`
creates random, matching passwords in Vault, and `charts/car-vault-sync` writes them into the
namespace. `scripts/helm/create-env-secrets.sh` is then only for a cluster without Vault.

Notes: uninstalling `vault-sync` deletes the Secrets it created (the operator owns them), so do
not uninstall it while services run. Changing a value in Vault changes the Secret within a
minute, but pods use the new value only after a restart.

## Next sub-steps

| Sub-step | What |
|---|---|
| 5d-2 | KV store, one policy and one role per environment, Kubernetes authentication (this page) |
| 5d-3 | Vault Secrets Operator and the objects that sync Vault paths into the existing Secret names (this page) |
| 5d-4 | Import the staging Secrets that exist now (same values, so the running database keeps working); seed production directly in Vault (this page) |
| 5d-5 | Raft snapshots saved to the VM, because the data lives in this cluster |

## Not done yet

- TLS between the pods and Vault (plain HTTP inside the cluster).
- High availability and automatic unsealing (a lab cluster has no key service).
- A backup of the Raft data and of `init.json`.
- If Docker Desktop's cluster is reset, Vault's volume goes with it; only a snapshot and
  `init.json` bring it back.

## Backups (5d-5)

```bash
./scripts/vault/snapshot.sh
```

Saves a Raft snapshot (all of Vault's data, encrypted with Vault's own key) to `~/.car-tracker-vault/snapshots/`
with a `.sha256` checksum next to it, and copies both to the VM (`ali-devops-vm`, over the key
`~/.ssh/id_ed25519_vm`). Every copy in or out of the pod is verified with the checksum, because
`kubectl exec` can cut a binary stream short without an error. The newest 14 are kept in each place.
Nothing runs it automatically yet: run it after any change to the secrets.

A snapshot only holds Vault's data. To use it you also need the **original** `init.json` (the unseal
keys and root token), which must be kept elsewhere (password manager and an offline copy), never next to
the snapshots on the VM.

**Restore, tested on 2026-12-19** with `./scripts/vault/restore-test.sh`: it takes a fresh snapshot,
starts a throwaway second Vault, restores the snapshot into it with `vault operator raft snapshot restore
-force`, unseals it with the original keys and compares all staging and production secrets with the live
Vault by fingerprint (all eight were identical). To restore for real on a new cluster: install Vault as
in step 2, run `vault operator init` once, copy the snapshot into the pod, run the restore command with a
root token, then unseal with the keys of the ORIGINAL `init.json`.
