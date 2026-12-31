#!/bin/bash
# Downloads Trivy's Java vulnerability database (about 1 GB) onto the cluster nodes, once, with retries,
# so that the scan jobs never have to download it themselves (a download inside a scan job takes about
# 20 minutes, blocks every other scan, and dies when the connection drops).
# It runs a throwaway pod on one node that writes into the node's /var/lib/trivy-cache, the folder the
# scan jobs mount, then copies the result to the other node. Needs Docker (the nodes are containers).
#   ./scripts/trivy/seed-java-db.sh
# Re-run it every few weeks to refresh the database.
set -uo pipefail
cd "$(dirname "$0")/../.."
ns=gitlab-runner; pod=trivy-java-db-seed
node1="${TRIVY_SEED_NODE:-desktop-worker}"; others="${TRIVY_OTHER_NODES:-desktop-worker2}"

image=$(python3 - <<'PY'
import re
s = open(".gitlab-ci.yml").read()
host = re.search(r'^  NEXUS_DOCKER_HOST: "([^"]+)"', s, re.M).group(1)
img = re.search(r'^  TRIVY_IMAGE: "([^"]+)"', s, re.M).group(1)
print(img.replace("${NEXUS_DOCKER_HOST}", host))
PY
) || { echo "Cannot read TRIVY_IMAGE from .gitlab-ci.yml" >&2; exit 1; }
echo "image: $image"
kubectl -n "$ns" delete pod "$pod" --ignore-not-found >/dev/null 2>&1

kubectl apply -f - <<YAML >/dev/null || { echo "Could not create the pod" >&2; exit 1; }
apiVersion: v1
kind: Pod
metadata:
  name: $pod
  namespace: $ns
spec:
  nodeName: $node1
  restartPolicy: Never
  containers:
    - name: seed
      image: $image
      command: ["sh", "-c"]
      args:
        - |
          for i in 1 2 3 4 5 6 7 8; do
            echo "attempt \$i"
            trivy image --cache-dir /trivy-cache --download-java-db-only --no-progress && exit 0
            echo "attempt \$i failed, waiting 30 seconds"; sleep 30
          done
          exit 1
      volumeMounts:
        - name: cache
          mountPath: /trivy-cache
  volumes:
    - name: cache
      hostPath:
        path: /var/lib/trivy-cache
        type: DirectoryOrCreate
YAML
echo "started on $node1; this takes about 20 minutes. Leave this window open (Ctrl+C stops waiting; remove the pod with: kubectl -n $ns delete pod $pod)"

phase=""
for i in $(seq 1 360); do
  phase=$(kubectl -n "$ns" get pod "$pod" -o jsonpath='{.status.phase}' 2>/dev/null)
  case "$phase" in Succeeded|Failed) break;; esac
  [ $((i % 4)) -eq 0 ] && echo "  $(date +%H:%M)  $(kubectl -n "$ns" logs "$pod" --tail=1 2>/dev/null | cut -c1-100)"
  sleep 15
done
echo "--- pod log (last lines)"; kubectl -n "$ns" logs "$pod" --tail=8 2>&1 | sed 's/^/  /'
if [ "$phase" != "Succeeded" ]; then
  echo "The download did not finish (phase: ${phase:-unknown}). Run the script again; each run starts a fresh download." >&2
  kubectl -n "$ns" delete pod "$pod" --ignore-not-found >/dev/null 2>&1; exit 1
fi
kubectl -n "$ns" delete pod "$pod" --ignore-not-found >/dev/null 2>&1

echo "--- on $node1:"; docker exec "$node1" sh -c 'ls -la /var/lib/trivy-cache/java-db; cat /var/lib/trivy-cache/java-db/metadata.json' || { echo "java-db not found on $node1" >&2; exit 1; }
for n in $others; do
  echo "--- copying to $n"
  docker exec "$node1" tar -C /var/lib/trivy-cache -cf - java-db | docker exec -i "$n" sh -c 'mkdir -p /var/lib/trivy-cache && tar -C /var/lib/trivy-cache -xf - && chmod -R a+rwX /var/lib/trivy-cache' \
    && docker exec "$n" ls -la /var/lib/trivy-cache/java-db || { echo "copy to $n failed" >&2; exit 1; }
done
echo "Java database is on every node. Scans can now use --skip-java-db-update."
