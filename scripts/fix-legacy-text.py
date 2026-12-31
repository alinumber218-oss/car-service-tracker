#!/usr/bin/env python3
"""After remove-legacy-kustomize.py: brings README.md and the two cluster start scripts in line with Helm.
Only touches the lines about the removed Kustomize files and scripts. Safe to run twice. Run from the repo root."""
import re, os
done = []

def edit(path, fn):
    if not os.path.exists(path): return
    s = open(path).read(); n = fn(s)
    if n != s: open(path, "w").write(n); done.append(path)

QUICK = """## Quick start (Kubernetes on Docker Desktop, deployed with Helm)

```bash
./scripts/linux/k8s-start-cluster.sh      # or .\\scripts\\windows\\k8s-start-cluster.ps1 on Windows
```

Everything runs from Helm charts (`charts/`) with per-environment values (`deploy/`): staging in the namespace
`car-tracker-staging`, production in `car-tracker-production`, secrets from Vault, migrations by Liquibase, traffic
through the Gateway API.

- **Installing on a new cluster (once):** follow docs/ENVIRONMENTS.md and docs/HELM.md (Gateway API and Envoy
  Gateway, Vault, then the `infra`, `vault-sync` and service charts).
- **Deploying a change:** merge to `main`. The pipeline builds, scans and deploys to staging; production is a manual
  job (docs/DEPLOY.md).
- **Checking an environment:** `./scripts/helm/smoke-test.sh staging` (registers a user, logs in, adds a vehicle).
- **Vault after a restart:** `./scripts/vault/unseal-when-ready.sh` (docs/VAULT.md).
- **Stopping:** `./scripts/linux/k8s-stop-cluster.sh` stops Docker Desktop entirely. To remove an environment run
  `helm -n car-tracker-staging uninstall auth-service core-service vault-sync infra`; the database volumes stay until
  you delete the PersistentVolumeClaims.

`k8s/` now holds only MinIO (until Ceph replaces it in step 8); see `k8s/README.md`.

---

"""

def readme(s):
    s = re.sub(r"^\| \*\*Kubernetes manifests\*\* \|.*$",
        "| **Deployment** | ✅ Helm charts in `charts/`, deployed by the pipeline: staging automatically, production by a manual job. Gateway API (Envoy Gateway), secrets from Vault, migrations with Liquibase. See `docs/HELM.md`, `docs/ENVIRONMENTS.md`, `docs/DEPLOY.md`. |", s, count=1, flags=re.M)
    for name in ("k8s-deploy.ps1", "k8s-redeploy.ps1", "k8s-teardown.ps1", "k8s-deploy-local.sh", "k8s-teardown.sh"):
        s = re.sub(r"^.*" + re.escape(name) + r"[^\n]*\n", "", s, flags=re.M)
    s = s.replace("│   │   ├── k8s-build-images.ps1", "│   │   └── k8s-build-images.ps1")
    s = re.sub(r"^│   ├── base/ .*\n│   └── overlays/\{staging,production\}/\n",
               "│   └── base/                    # MinIO only, until Ceph replaces it (step 8)\n", s, flags=re.M)
    s = s.replace("- **kubectl** and **kustomize** (or `kubectl apply -k`, which has it built in)", "- **kubectl** and **helm**")
    a = s.find("## Quick start (Kubernetes on Docker Desktop")
    b = s.find("## Quick start (docker-compose")
    if a != -1 and b != -1 and a < b:
        s = s[:a] + QUICK + s[b:]
    return s
edit("README.md", readme)

edit("scripts/linux/k8s-start-cluster.sh", lambda s: s.replace(
    'echo "Next: ./scripts/linux/k8s-deploy.sh"',
    'echo "Next: the pipeline deploys with Helm (docs/DEPLOY.md); to install by hand see docs/ENVIRONMENTS.md"'))
edit("scripts/windows/k8s-start-cluster.ps1", lambda s: s.replace(
    'Write-Host "Next: .\\scripts\\windows\\k8s-deploy.ps1"',
    'Write-Host "Next: the pipeline deploys with Helm (docs/DEPLOY.md); to install by hand see docs/ENVIRONMENTS.md"'))
print("changed: " + (", ".join(done) if done else "nothing, already up to date"))
