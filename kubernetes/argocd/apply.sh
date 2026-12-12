#!/usr/bin/env bash
# First-time Argo CD install: upstream install.yaml + local patches (kustomization.yaml).
# Upgrades of an existing install: use update.sh.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NAMESPACE="argocd"

echo "Argo CD manifest: $(grep -o 'argo-cd/v[^/]*' "${SCRIPT_DIR}/kustomization.yaml")"

kubectl get namespace "${NAMESPACE}" >/dev/null 2>&1 || kubectl create namespace "${NAMESPACE}"

# Server-side apply: the CRDs in install.yaml are too large for the client-side
# last-applied annotation; --force-conflicts takes over fields set by older kubectl patch runs.
kubectl apply --server-side --force-conflicts -k "${SCRIPT_DIR}"

kubectl -n "${NAMESPACE}" rollout status statefulset/argocd-application-controller --timeout=300s
for d in argocd-server argocd-repo-server argocd-redis argocd-dex-server \
         argocd-applicationset-controller argocd-notifications-controller; do
  kubectl -n "${NAMESPACE}" rollout status "deployment/${d}" --timeout=300s
done

# Get initial admin password
echo ""
echo "=== Admin password ==="
kubectl -n "${NAMESPACE}" get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d
echo ""

kubectl get all -n "${NAMESPACE}"
