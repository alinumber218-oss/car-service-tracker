#!/bin/bash
# Lets the Kubernetes nodes pull images from Nexus over plain HTTP.
#
# Docker Desktop's multi-node Kubernetes ("kind" type) runs every node as a
# Docker container with its own containerd. Each node has to be told that
# ali-devops:8082 and :8083 are plain-HTTP registries. The setting lives
# inside the node containers, so run this again after the cluster is reset
# or recreated.
#
# Usage:  ./scripts/nexus/kind-nodes-registry.sh
# Changes nothing outside the node containers. Safe to run repeatedly.
set -euo pipefail

HOST="${NEXUS_HOST:-ali-devops}"
PORTS="${NEXUS_DOCKER_PORTS:-8082 8083}"

context="$(kubectl config current-context)"
if [[ "$context" != "docker-desktop" ]]; then
  echo "kubectl context is '$context', not 'docker-desktop'. Not touching it." >&2
  echo "Switch with: kubectl config use-context docker-desktop" >&2
  exit 1
fi

nodes="$(kubectl get nodes -o jsonpath='{.items[*].metadata.name}')"
[[ -n "$nodes" ]] || { echo "kubectl returned no nodes." >&2; exit 1; }

for node in $nodes; do
  if ! docker inspect "$node" >/dev/null 2>&1; then
    echo "No Docker container named '$node'. Compare 'kubectl get nodes' with 'docker ps'." >&2
    exit 1
  fi
  for port in $PORTS; do
    dir="/etc/containerd/certs.d/$HOST:$port"
    docker exec "$node" mkdir -p "$dir"
    printf 'server = "http://%s:%s"\n\n[host."http://%s:%s"]\n  capabilities = ["pull", "resolve"]\n' \
      "$HOST" "$port" "$HOST" "$port" | docker exec -i "$node" tee "$dir/hosts.toml" >/dev/null
  done
  echo "== $node"
  if docker exec "$node" grep -q 'config_path' /etc/containerd/config.toml 2>/dev/null; then
    echo "   containerd reads registry settings from certs.d: ok"
  else
    echo "   WARNING: config_path not found in /etc/containerd/config.toml;" \
         "the setting above may be ignored. Tell me what this file contains."
  fi
  if docker exec "$node" getent hosts "$HOST" >/dev/null 2>&1; then
    echo "   $HOST resolves inside the node: ok"
  else
    echo "   WARNING: $HOST does not resolve inside the node." \
         "Pulls will fail until it does."
  fi
done
echo "Done. Pulls from $HOST:${PORTS// /, $HOST:} are now allowed over HTTP."
echo "Pulls still need credentials (an imagePullSecret); that comes with the Helm step."
