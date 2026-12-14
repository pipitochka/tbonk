#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
context="${KUBE_CONTEXT:-tbonk-homework}"
# Envoy Gateway installs Gateway API CRDs and the eg GatewayClass.
helm upgrade --install eg oci://docker.io/envoyproxy/gateway-helm \
  --version v1.5.1 --kube-context "$context" \
  --namespace envoy-gateway-system --create-namespace \
  --wait --timeout 8m
kubectl --context "$context" apply -f k8s/release/workloads.yaml -f k8s/gateway/gateway.yaml -f k8s/gateway/route-v1.yaml
kubectl --context "$context" -n tbonk rollout status deployment/tbonk-v1 --timeout=300s
kubectl --context "$context" -n tbonk rollout status deployment/tbonk-v2 --timeout=300s
# Programmed stays False on minikube: no LoadBalancer address is assigned.
# The listener and HTTPRoute are ready; reach Envoy through its Service port.
kubectl --context "$context" -n tbonk wait --for=condition=Accepted gateway/tbonk --timeout=180s
kubectl --context "$context" -n tbonk get gateway,httproute,deploy,svc
