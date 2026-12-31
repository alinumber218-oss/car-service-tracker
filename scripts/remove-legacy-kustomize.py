#!/usr/bin/env python3
"""Removes the Kustomize deployment that Helm replaced (milestone 05), but keeps MinIO deployable until Ceph
replaces it in step 8.
 - deletes k8s/base/{auth-service,core-service,gateway,postgres,rabbitmq}, k8s/overlays
 - rewrites k8s/base/kustomization.yaml to namespace + MinIO only, and k8s/README.md to say so
 - deletes the old deploy / redeploy / teardown scripts (any script under scripts/ that applies or deletes k8s/base);
   cluster start/stop and image build scripts stay
 - keeps k8s/kind-cluster.yaml and k8s/base/namespace.yaml
Shows what it would do and changes nothing unless you pass --apply. Run from the repository root."""
import os, re, subprocess, sys

APPLY = "--apply" in sys.argv
def run(*a): return subprocess.run(a, capture_output=True, text=True)

def tracked(path):
    return run("git", "ls-files", path).stdout.split()

drop_dirs = ["k8s/base/auth-service", "k8s/base/core-service", "k8s/base/gateway",
             "k8s/base/postgres", "k8s/base/rabbitmq", "k8s/overlays"]
files = [f for d in drop_dirs for f in tracked(d)]
removed_scripts = []
for root in ("scripts", "scripts/linux", "scripts/windows"):
    if not os.path.isdir(root): continue
    for n in sorted(os.listdir(root)):
        p = f"{root}/{n}"
        if not os.path.isfile(p) or not (n.endswith(".sh") or n.endswith(".ps1")): continue
        if p == "scripts/finish-milestone-05.sh": continue
        txt = open(p, errors="replace").read()
        if re.search(r"k8s[/\\]+(base|overlays)", txt):
            removed_scripts.append(p)
files += removed_scripts

keep = ["k8s/base/minio/minio.yaml", "k8s/base/namespace.yaml", "k8s/kind-cluster.yaml"]
for k in keep:
    if not os.path.exists(k): print(f"note: {k} not found")

print("Will delete:")
for f in files: print("  ", f)
print("Will keep: " + ", ".join(k for k in keep if os.path.exists(k)))
print("Will rewrite: k8s/base/kustomization.yaml, k8s/README.md")

KUSTOMIZATION = """apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization

# Only MinIO is still deployed from here (until step 8 replaces it with Ceph). Everything else is deployed with Helm.
namespace: car-tracker

resources:
  - namespace.yaml
  - minio/minio.yaml
"""
README = """# Kubernetes manifests (legacy)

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
"""
if not APPLY:
    print("\nDry run. Nothing changed. Run again with --apply to do it.")
    sys.exit(0)

for f in files:
    run("git", "rm", "-q", "-f", f)
    if os.path.exists(f): os.remove(f)
open("k8s/base/kustomization.yaml", "w").write(KUSTOMIZATION)
open("k8s/README.md", "w").write(README)

# leftovers: files that still talk about what was removed
gone = [os.path.basename(f) for f in removed_scripts] + ["k8s/overlays", "k8s/base/postgres", "k8s/base/rabbitmq"]
hits = []
for root, dirs, fs in os.walk("."):
    dirs[:] = [d for d in dirs if d not in (".git", "node_modules", "history", "wiki")]
    for n in fs:
        if not n.endswith((".md", ".yml", ".yaml", ".sh", ".json", ".ps1")) or n == "finish-milestone-05.sh": continue
        p = os.path.join(root, n)
        try: t = open(p, errors="replace").read()
        except OSError: continue
        found = sorted({g for g in gone if g in t})
        if found and not p.startswith("./k8s/README"): hits.append((p, found))
print("\nDone. Files that still mention removed things (update the text by hand or tell me):")
for p, found in hits: print("  ", p, "->", ", ".join(found))
if not hits: print("   (none)")
