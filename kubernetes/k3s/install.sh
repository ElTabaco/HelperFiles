#!/usr/bin/env bash
# k3s cluster install — master, server-slave, and agent.
#
# Usage:
#   1. Copy .env.example to .env and fill in real values
#   2. sudo bash kubernetes/k3s/install.sh
#
# The script loads .env from the repo root itself, so no `sudo -E` is needed. On Ubuntu 26.04 sudo is
# sudo-rs, which ignores -E. Optional INSTALL_K3S_VERSION in .env pins the k3s version (see README.md).
set -euo pipefail

# Load .env if it exists (for direct execution without 'source .env')
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
if [ -f "$REPO_ROOT/.env" ]; then
    set -a
    . "$REPO_ROOT/.env"
    set +a
fi

: "${K3S_SECRET:?K3S_SECRET not set — copy .env.example to .env and fill in the token}"
: "${K3S_SERVER:?K3S_SERVER not set — copy .env.example to .env and fill in the server IP}"

# Refuse the .env.example placeholder: the cluster would start with a token that is public in git.
case "$K3S_SECRET" in
    *CHANGE_ME*)
        echo "ERROR: K3S_SECRET is still the placeholder from .env.example." >&2
        echo "Set the real cluster token in .env (new cluster: openssl rand -hex 32;" >&2
        echo "existing cluster: sudo cat /var/lib/rancher/k3s/server/token on the server)." >&2
        exit 1
        ;;
esac

URL="https://${K3S_SERVER}:6443"
echo "k3s server: $URL"

# Install prerequisites
sudo apt-get update
sudo apt-get -y install curl nfs-common

# ── Master (cluster-init) ──
echo ""
echo "=== Install master (cluster-init) ==="
curl -sfL https://get.k3s.io | K3S_TOKEN="${K3S_SECRET}" sh -s - \
    server --cluster-init --disable=servicelb --write-kubeconfig-mode 644

# ── Master Slave (join existing cluster) ──
echo ""
echo "=== Install master-slave (join ${URL}) ==="
curl -sfL https://get.k3s.io | K3S_TOKEN="${K3S_SECRET}" sh -s - \
    server --server "${URL}" --disable=servicelb --write-kubeconfig-mode 644

# ── Agent (worker node) ──
echo ""
echo "=== Install agent ==="
curl -sfL https://get.k3s.io | K3S_TOKEN="${K3S_SECRET}" K3S_URL="${URL}" sh -

echo ""
echo "Done. Verify with: kubectl get nodes -o wide"