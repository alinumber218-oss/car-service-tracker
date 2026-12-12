# Gateway API with Envoy Gateway (step 5b)

Envoy Gateway receives the traffic and applies the `HTTPRoute` objects that the Helm
charts create. Each environment has its own Gateway in its own namespace.

Versions (from the project's compatibility matrix, December 2026): Envoy Gateway
**v1.10** supports Kubernetes 1.34 to 1.37 and Gateway API v1.6.1, end of life
2027-05-05. The cluster runs Kubernetes 1.36.4. Use the newest v1.10 patch release.
Matrix: https://gateway.envoyproxy.io/news/releases/matrix/

Everything below is **unverified on this cluster**; each step says what to look for.

## Files

```
infra/gateway-api/gatewayclass.yaml        GatewayClass "eg" (cluster-wide)
infra/gateway-api/envoyproxy.yaml          how the proxies run (image from Nexus, ClusterIP service)
infra/gateway-api/gateway-staging.yaml     Gateway "car-tracker-gateway" in car-tracker-staging
infra/gateway-api/gateway-production.yaml  the same in car-tracker-production
```

## 1. Can the chart and images come through Nexus?

The Mac cannot reach Docker Hub, and the chart is published at
`oci://docker.io/envoyproxy/gateway-helm`. Try the Nexus Docker group (plain HTTP):

```bash
helm pull oci://ali-devops:8081/docker-group/envoyproxy/gateway-helm --version v1.10.1 --plain-http
ls gateway-helm-*.tgz
```

If that fails, the fallback is the release file on GitHub, which the Mac can reach:
`https://github.com/envoyproxy/gateway/releases/download/v1.10.1/install.yaml`
(it contains the CRDs and the controller, applied with `kubectl apply --server-side`).

Then check the images the nodes will need. Look at the chart's values:

```bash
tar -xzf gateway-helm-*.tgz && grep -n "repository\|registry\|tag:" gateway-helm/values.yaml | head -20
docker exec desktop-worker crictl pull ali-devops:8081/docker-group/envoyproxy/gateway:v1.10.1
docker exec desktop-worker crictl pull ali-devops:8081/docker-group/envoyproxy/envoy:distroless-v1.40.1
```

The `envoy` tag is a guess from the matrix (`distroless-v1.40.x`); the real tag is in the
release notes of the version you install. Both pulls must succeed.

## 2. Check for existing Gateway API CRDs

```bash
kubectl get crd | grep gateway.networking.k8s.io || echo "none installed"
```

None is expected. If some exist, tell me before installing: the chart installs its own set
and the two can conflict.

## 3. Install the controller

```bash
helm install eg ./gateway-helm -n envoy-gateway-system --create-namespace \
  --set deployment.envoyGateway.image.repository=ali-devops:8081/docker-group/envoyproxy/gateway
kubectl -n envoy-gateway-system rollout status deployment/envoy-gateway --timeout=5m
```

The `--set` key is my guess; use the key that the `grep` above shows for the controller
image. `helm install` takes the CRDs from the chart's `crds/` folder.

## 4. GatewayClass and proxy settings

```bash
kubectl explain envoyproxy.spec.provider.kubernetes.envoyDeployment.container | head -20
kubectl apply --dry-run=server -f infra/gateway-api/envoyproxy.yaml
kubectl apply -f infra/gateway-api/envoyproxy.yaml -f infra/gateway-api/gatewayclass.yaml
kubectl get gatewayclass eg
```

`ACCEPTED` must be `True`.

## 5. One Gateway per environment

```bash
kubectl create namespace car-tracker-staging --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace car-tracker-production --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f infra/gateway-api/gateway-staging.yaml -f infra/gateway-api/gateway-production.yaml
kubectl get gateway -A
kubectl -n envoy-gateway-system get pods,svc
```

Each Gateway should become `PROGRAMMED: True` and Envoy Gateway starts one proxy
Deployment and Service per Gateway in `envoy-gateway-system`.

## 6. Reach it

```bash
SVC=$(kubectl -n envoy-gateway-system get svc -l gateway.envoyproxy.io/owning-gateway-namespace=car-tracker-staging -o jsonpath='{.items[0].metadata.name}')
kubectl -n envoy-gateway-system port-forward service/$SVC 8888:80
curl -si -H "Host: staging.car-tracker.local" http://localhost:8888/auth/health
```

A `404` from Envoy is the proof that the Gateway works while no route exists yet; the
services (5a charts) need their databases and Secrets first (5c, 5d).

## Not done yet

- TLS: the listeners are plain HTTP on port 80.
- Access without `port-forward` (no load balancer on Docker Desktop).
- Whether the Gateways should merge into one proxy (`mergeGateways`).
