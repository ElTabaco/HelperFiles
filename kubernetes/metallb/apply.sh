#!/usr/bin/env bash
# Install MetalLB on a k3s cluster using the vendored manifests.
#
# Usage:
#   ./apply.sh 192.0.2.10 192.0.2.20                                       # first and last IP of the pool
#   METALLB_IP_START=192.0.2.10 METALLB_IP_END=192.0.2.20 ./apply.sh       # the same with variables
#
# The range is required, there is no default. The range of this cluster is in manifests/ipaddresspool.yaml.
#
# What it does:
#   1. Applies vendored metallb-native.yaml (v0.16.2) + kustomize patches (memory limits, webhook failurePolicy=Ignore)
#   2. Applies auth-delegator RBAC (required for metrics endpoint auth)
#   3. Waits for controller + speaker rollout
#   4. Applies IPAddressPool + L2Advertisement (local, editable)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NAMESPACE="metallb-system"
MANIFEST="${SCRIPT_DIR}/manifests/metallb-native.yaml"
AUTH_DELEGATOR="${SCRIPT_DIR}/manifests/auth-delegator.yaml"
POOL="${SCRIPT_DIR}/manifests/ipaddresspool.yaml"

# IP range — required, via args or env
IP_RANGE_START="${1:-${METALLB_IP_START:-}}"
IP_RANGE_END="${2:-${METALLB_IP_END:-}}"
if [[ -z "${IP_RANGE_START}" || -z "${IP_RANGE_END}" ]]; then
  echo "ERROR: IP range not set. Use ./apply.sh <first-ip> <last-ip> or set METALLB_IP_START and METALLB_IP_END." >&2
  echo "Range in ${POOL}:" >&2
  grep -E '^ *- [0-9]' "${POOL}" >&2 || true
  exit 1
fi

echo "=== MetalLB install ==="
echo "  namespace:  ${NAMESPACE}"
echo "  manifest:   ${MANIFEST} (v0.16.2) + patches/ (memory limits, webhook failurePolicy=Ignore)"
echo "  IP pool:    ${IP_RANGE_START}-${IP_RANGE_END}"
echo

# Sanity: manifests exist
if [[ ! -f "${MANIFEST}" || ! -f "${POOL}" ]]; then
  echo "ERROR: vendored manifest(s) missing. Expected:"
  echo "  ${MANIFEST}"
  echo "  ${POOL}"
  exit 1
fi

# Put the IP range into a copy of the pool manifest, before anything is applied
TMP_POOL="$(mktemp)"
trap 'rm -f "${TMP_POOL}"' EXIT
sed -E "s|^( *- )[0-9.]+-[0-9.]+\$|\1${IP_RANGE_START}-${IP_RANGE_END}|" "${POOL}" > "${TMP_POOL}"
if ! grep -qF -- "- ${IP_RANGE_START}-${IP_RANGE_END}" "${TMP_POOL}"; then
  echo "ERROR: no address line '- <first-ip>-<last-ip>' in ${POOL}, the IP range cannot be set." >&2
  exit 1
fi

# Check namespace isn't stuck terminating
if kubectl get namespace "${NAMESPACE}" >/dev/null 2>&1; then
  ns_phase="$(kubectl get namespace "${NAMESPACE}" -o jsonpath='{.status.phase}')"
  if [[ "${ns_phase}" == "Terminating" ]]; then
    echo "ERROR: namespace ${NAMESPACE} is still Terminating. Wait for it to finish before reinstalling."
    exit 1
  fi
  echo "Namespace ${NAMESPACE} exists (${ns_phase}), continuing with apply..."
fi

echo "Rendering MetalLB core manifest + patches (kustomization.yaml)..."
RENDERED="$(kubectl kustomize "${SCRIPT_DIR}")"
if grep -q 'failurePolicy: Fail' <<<"${RENDERED}"; then
  echo "ERROR: a webhook still has failurePolicy: Fail after patching."
  echo "  Upstream changed the webhook list: update patches/webhook-failurepolicy.yaml."
  exit 1
fi
if [[ "$(grep -c '            memory:' <<<"${RENDERED}")" -ne 4 ]]; then
  echo "ERROR: expected memory request+limit on controller and speaker; check patches/resources.yaml."
  exit 1
fi

echo "Applying MetalLB core manifest..."
kubectl apply -k "${SCRIPT_DIR}"

echo "Applying auth-delegator RBAC (required for metrics endpoint auth)..."
kubectl apply -f "${AUTH_DELEGATOR}"

echo "Waiting for controller rollout..."
kubectl rollout status deployment/controller -n "${NAMESPACE}" --timeout=180s

echo "Waiting for speaker rollout..."
kubectl rollout status daemonset/speaker -n "${NAMESPACE}" --timeout=180s

echo "Applying IPAddressPool + L2Advertisement (${IP_RANGE_START}-${IP_RANGE_END})..."
kubectl apply -f "${TMP_POOL}"

echo
echo "=== MetalLB pods ==="
kubectl get pods -n "${NAMESPACE}" -o wide

echo
echo "=== MetalLB resources ==="
kubectl get all -n "${NAMESPACE}"

echo
echo "=== IPAddressPool ==="
kubectl get ipaddresspool -n "${NAMESPACE}" -o yaml
