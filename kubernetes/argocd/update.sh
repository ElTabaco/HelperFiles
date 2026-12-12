#!/usr/bin/env bash
# Upgrade / re-apply Argo CD: upstream install.yaml at the version pinned in kustomization.yaml
# plus the local patches (memory requests/limits, LoadBalancer service).
#
# Usage:
#   ./update.sh          # show the diff, then apply
#   ./update.sh --diff   # only show the diff
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NAMESPACE="argocd"

echo "Argo CD manifest: $(grep -o 'argo-cd/v[^/]*' "${SCRIPT_DIR}/kustomization.yaml")"

# kubectl diff exits 1 when there are differences; that is not an error here.
rc=0
kubectl diff --server-side --force-conflicts -k "${SCRIPT_DIR}" || rc=$?
if [[ ${rc} -gt 1 ]]; then
  echo "ERROR: kubectl diff failed (exit ${rc})" >&2
  exit "${rc}"
fi
[[ "${1:-}" == "--diff" ]] && exit 0

kubectl apply --server-side --force-conflicts -k "${SCRIPT_DIR}"

kubectl -n "${NAMESPACE}" rollout status statefulset/argocd-application-controller --timeout=300s
for d in argocd-server argocd-repo-server argocd-redis argocd-dex-server \
         argocd-applicationset-controller argocd-notifications-controller; do
  kubectl -n "${NAMESPACE}" rollout status "deployment/${d}" --timeout=300s
done

kubectl get svc argocd-server -n "${NAMESPACE}" -o wide
kubectl get applications -n "${NAMESPACE}"
