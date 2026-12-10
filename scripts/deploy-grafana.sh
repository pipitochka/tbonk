#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
context="${KUBE_CONTEXT:-tbonk-homework}"
helm repo add grafana-community https://grafana-community.github.io/helm-charts --force-update
helm repo update grafana-community
helm upgrade --install grafana grafana-community/grafana \
  --kube-context "$context" --namespace monitoring --create-namespace \
  -f k8s/grafana/values.yaml --wait --timeout 8m
kubectl --context "$context" -n monitoring get pods,svc -l app.kubernetes.io/name=grafana
