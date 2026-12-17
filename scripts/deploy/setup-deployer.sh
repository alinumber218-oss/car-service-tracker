#!/bin/bash
# Creates what the pipeline needs to deploy ONE environment with Helm, with rights only in that
# environment's namespace:
#   - a service account "ci-deployer" with a namespaced Role (no cluster-wide rights)
#   - a long-lived token for it, packed into a kubeconfig
#   - the GitLab CI/CD file variable KUBECONFIG_DEPLOY, scoped to the environment and PROTECTED
#     (only pipelines on protected branches get it)
#   - main as a protected branch, if it is not already
#   - a check of what the account may and may not do
# Needs GITLAB_TOKEN (api scope) in the environment. Safe to run again (it refreshes the variable).
#   ./scripts/deploy/setup-deployer.sh staging
#   ./scripts/deploy/setup-deployer.sh production
set -euo pipefail
env="${1:-}"
case "$env" in staging|production) ;; *) echo "usage: $0 staging|production" >&2; exit 1;; esac
ns="car-tracker-$env"; sa=ci-deployer
other=production; [ "$env" = production ] && other=staging
GITLAB="${GITLAB_URL:-http://ali-devops:8080}"
[ -n "${GITLAB_TOKEN:-}" ] || { echo "GITLAB_TOKEN is not set (read -s GITLAB_TOKEN; export GITLAB_TOKEN)" >&2; exit 1; }
kubectl get namespace "$ns" >/dev/null 2>&1 || { echo "Namespace $ns does not exist." >&2; exit 1; }

kubectl -n "$ns" get serviceaccount "$sa" >/dev/null 2>&1 || kubectl -n "$ns" create serviceaccount "$sa"

kubectl apply -f - <<YAML
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: ci-deployer
  namespace: $ns
rules:
  # what the service chart creates
  - apiGroups: [""]
    resources: ["services", "configmaps", "serviceaccounts"]
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
  - apiGroups: ["apps"]
    resources: ["deployments"]
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
  - apiGroups: ["batch"]
    resources: ["jobs"]
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
  - apiGroups: ["autoscaling"]
    resources: ["horizontalpodautoscalers"]
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
  - apiGroups: ["gateway.networking.k8s.io"]
    resources: ["httproutes"]
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
  # waiting for a rollout
  - apiGroups: [""]
    resources: ["pods"]
    verbs: ["get", "list", "watch"]
  - apiGroups: ["apps"]
    resources: ["replicasets"]
    verbs: ["get", "list", "watch"]
  # Helm keeps each release's record in a Secret of the namespace; this also lets the account
  # read the other Secrets of THIS namespace (not of any other)
  - apiGroups: [""]
    resources: ["secrets"]
    verbs: ["get", "list", "create", "update", "patch", "delete"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: ci-deployer
  namespace: $ns
subjects:
  - kind: ServiceAccount
    name: $sa
    namespace: $ns
roleRef:
  kind: Role
  name: ci-deployer
  apiGroup: rbac.authorization.k8s.io
---
apiVersion: v1
kind: Secret
metadata:
  name: ci-deployer-token
  namespace: $ns
  annotations:
    kubernetes.io/service-account.name: $sa
type: kubernetes.io/service-account-token
YAML

token=""
for _ in $(seq 1 20); do
  token=$(kubectl -n "$ns" get secret ci-deployer-token -o jsonpath='{.data.token}' 2>/dev/null | base64 -d 2>/dev/null || true)
  [ -n "$token" ] && break; sleep 1
done
[ -n "$token" ] || { echo "The token of $sa was not created in time." >&2; exit 1; }
ca=$(kubectl -n "$ns" get configmap kube-root-ca.crt -o jsonpath='{.data.ca\.crt}' | base64 | tr -d '\n')
[ -n "$ca" ] || { echo "Cannot read the cluster CA from configmap kube-root-ca.crt." >&2; exit 1; }

# kubeconfig (JSON is valid YAML); the API server is reached from inside the cluster
export TOKEN="$token" CA="$ca" NS="$ns"
body=$(python3 - <<'PY'
import json, os
cfg = {
  "apiVersion": "v1", "kind": "Config", "current-context": "deploy",
  "clusters": [{"name": "cluster", "cluster": {"server": "https://kubernetes.default.svc:443", "certificate-authority-data": os.environ["CA"]}}],
  "users": [{"name": "ci-deployer", "user": {"token": os.environ["TOKEN"]}}],
  "contexts": [{"name": "deploy", "context": {"cluster": "cluster", "user": "ci-deployer", "namespace": os.environ["NS"]}}],
}
print(json.dumps({"key": "KUBECONFIG_DEPLOY", "value": json.dumps(cfg), "variable_type": "file",
                  "protected": True, "masked": False, "environment_scope": os.environ["NS"].replace("car-tracker-", "")}))
PY
)
unset TOKEN CA NS token ca

code=$(printf '%s' "$body" | curl -s -o /dev/null -w "%{http_code}" -X POST -H "PRIVATE-TOKEN: $GITLAB_TOKEN" \
  -H "Content-Type: application/json" --data @- "$GITLAB/api/v4/projects/1/variables")
if [ "$code" = "400" ]; then
  code=$(printf '%s' "$body" | curl -s -o /dev/null -w "%{http_code}" -X PUT -H "PRIVATE-TOKEN: $GITLAB_TOKEN" \
    -H "Content-Type: application/json" --data @- "$GITLAB/api/v4/projects/1/variables/KUBECONFIG_DEPLOY?filter%5Benvironment_scope%5D=$env")
fi
case "$code" in 200|201) echo "GitLab: KUBECONFIG_DEPLOY set for environment $env (protected)";; *) echo "GitLab refused the variable (HTTP $code)." >&2; exit 1;; esac

code=$(curl -s -o /dev/null -w "%{http_code}" -H "PRIVATE-TOKEN: $GITLAB_TOKEN" "$GITLAB/api/v4/projects/1/protected_branches/main")
if [ "$code" = "404" ]; then
  code=$(curl -s -o /dev/null -w "%{http_code}" -X POST -H "PRIVATE-TOKEN: $GITLAB_TOKEN" \
    "$GITLAB/api/v4/projects/1/protected_branches?name=main&push_access_level=40&merge_access_level=40")
  echo "GitLab: main is now a protected branch (maintainers may push and merge), HTTP $code"
else
  echo "GitLab: main is already a protected branch"
fi

fail=0
can() { # expected description args...
  local want=$1 desc=$2; shift 2
  local got; got=$(kubectl --as="system:serviceaccount:$ns:$sa" "$@" 2>/dev/null || true)
  if [ "$got" = "$want" ]; then echo "PASS  $desc"; else echo "FAIL  $desc (answer: ${got:-none})"; fail=1; fi
}
can yes "can create deployments in $ns"        -n "$ns" auth can-i create deployments
can yes "can create httproutes in $ns"         -n "$ns" auth can-i create httproutes.gateway.networking.k8s.io
can no  "cannot create deployments in $other"  -n "car-tracker-$other" auth can-i create deployments
can no  "cannot read secrets in $other"        -n "car-tracker-$other" auth can-i get secrets
can no  "cannot read secrets in vault"         -n vault auth can-i get secrets
can no  "cannot create cluster roles"          auth can-i create clusterroles
[ "$fail" -eq 0 ] && echo "Deployer for $env is ready." || { echo "Some permission checks failed."; exit 1; }
