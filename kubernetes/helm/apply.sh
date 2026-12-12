#!/usr/bin/env bash
# Apply the k3s HelmChartConfig overrides (traefik, gateway-api-crd) and wait for the Traefik re-install.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

kubectl apply -f "${SCRIPT_DIR}/helm-chart-config.yaml"

# k3s re-runs helm-install-traefik after a config change; give helm-controller a moment to create the job.
sleep 10
kubectl -n kube-system wait --for=condition=complete job/helm-install-traefik --timeout=300s
kubectl -n kube-system rollout status deployment/traefik --timeout=300s
kubectl -n kube-system get pods -l app.kubernetes.io/name=traefik -o wide
