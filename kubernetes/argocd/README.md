# Argo CD

Argo CD (non-HA) from the upstream `install.yaml`, plus local Kustomize patches.

## Files

| File | Purpose |
|---|---|
| `kustomization.yaml` | Upstream `install.yaml` at the pinned version (**v3.4.18**), namespace `argocd`, local patches |
| `resources-patch.yaml` | Memory requests/limits for all 7 components (table below) |
| `server-service-patch.yaml` | `argocd-server` Service as `LoadBalancer`; its `loadBalancerIP` is the fixed address of this cluster, `<argocd-ip>` below (environment-specific, must be in the MetalLB pool) |
| `apply.sh` | First install: create namespace, server-side apply, wait for rollouts, print the initial admin password |
| `update.sh` | Upgrade / re-apply: `kubectl diff` then server-side apply, wait for rollouts (`--diff` = diff only) |

The version lives only in `kustomization.yaml`. Both scripts read it from there.

The scripts use no variables. Fixed values: namespace `argocd`, 300 s timeout for each rollout, ports 443 and 80 of the
Service. They need `kubectl` with access to the cluster and internet access to `raw.githubusercontent.com`.

## Install / upgrade

```console
cd kubernetes/argocd
./apply.sh            # first install
./update.sh --diff    # preview an upgrade
./update.sh           # upgrade / re-apply
```

Upgrade: bump the tag in the `install.yaml` URL in `kustomization.yaml`, check `./update.sh --diff`, run `./update.sh`.
The patches are applied on top of every upstream version, so the limits survive upgrades.
If upstream renames a workload, the build fails (the patch target is not found); if it renames a container, the patch
adds a second, image-less container and the apply is rejected. Fix the names in `resources-patch.yaml` in both cases.

Both scripts use `kubectl apply --server-side --force-conflicts`: the Argo CD CRDs are too large for the client-side
`last-applied-configuration` annotation, and `--force-conflicts` takes over fields that older `kubectl patch` runs set
(for example the Service type).

## Memory requests / limits

Measured: `container_memory_working_set_bytes`, Prometheus, 14 days (2026-11-28 .. 2026-12-12), 11 applications.
Rule: limit = 2 x peak, at least 128Mi, rounded up to 64Mi; request = median, rounded up to 16Mi.
application-controller gets at least 1Gi and repo-server at least 512Mi, because both grow with the number of
applications and the repository size. CPU is not limited. Init containers (`copyutil`, `secret-init`) are not limited.

| Workload | Container | Peak 14 d | Median 14 d | Request | Limit |
|---|---|---|---|---|---|
| StatefulSet `argocd-application-controller` | `argocd-application-controller` | 307.9 MiB | 237.7 MiB | 240Mi | 1024Mi |
| Deployment `argocd-applicationset-controller` | `argocd-applicationset-controller` | 39.6 MiB | 29.4 MiB | 32Mi | 128Mi |
| Deployment `argocd-notifications-controller` | `argocd-notifications-controller` | 34.1 MiB | 30.2 MiB | 32Mi | 128Mi |
| Deployment `argocd-repo-server` | `argocd-repo-server` | 125.4 MiB | 114.4 MiB | 128Mi | 512Mi |
| Deployment `argocd-server` | `argocd-server` | 67.1 MiB | 49.2 MiB | 64Mi | 192Mi |
| Deployment `argocd-dex-server` | `dex` | 103.9 MiB | 101.8 MiB | 112Mi | 256Mi |
| Deployment `argocd-redis` | `redis` | 28.9 MiB | 28.0 MiB | 32Mi | 128Mi |

If a component is OOMKilled (`kubectl -n argocd get pods`, `lastState.terminated.reason`), raise its limit in
`resources-patch.yaml` and this table, then run `./update.sh`.

## TLS / `server.insecure`

`argocd-server` serves TLS itself on `https://<argocd-ip>`, with the self-signed certificate from the Secret
`argocd-server-tls` (see "Recreate the certificate" below). `server.insecure` is **not** set:
the live `argocd-cmd-params-cm` has had no data since the server-side apply in July 2026. The former
`argocd-cmd-params-cm.yaml` (`server.insecure: "true"`) was removed: applying it would switch the server to plain HTTP
behind port 443 and break `https://<argocd-ip>`. Set it only together with a TLS-terminating ingress.

### Recreate the certificate

The certificate is in the Secret `argocd-server-tls` (namespace `argocd`, type `kubernetes.io/tls`): self-signed,
RSA 2048, valid 3650 days. It is not in Git, so create it again after a cluster rebuild, after `./apply.sh`. Without this
Secret Argo CD generates its own certificate, which is valid for 1 year and never renewed.

Run in `bash`, with the `loadBalancerIP` from `server-service-patch.yaml` as `<argocd-ip>`. The key stays in a shell
variable and is never written to a file:

```bash
IP=<argocd-ip>
KEY=$(openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 2>/dev/null)
CRT=$(openssl req -x509 -new -key <(printf '%s\n' "$KEY") -sha256 -days 3650 -subj '/O=Argo CD' \
  -addext 'basicConstraints=critical,CA:FALSE' \
  -addext 'keyUsage=critical,digitalSignature,keyEncipherment' \
  -addext 'extendedKeyUsage=serverAuth' \
  -addext "subjectAltName=DNS:localhost,DNS:argocd-server,DNS:argocd-server.argocd,DNS:argocd-server.argocd.svc,DNS:argocd-server.argocd.svc.cluster.local,IP:$IP")

# Test only, changes nothing:
kubectl -n argocd create secret tls argocd-server-tls \
  --cert=<(printf '%s\n' "$CRT") --key=<(printf '%s\n' "$KEY") --dry-run=server
# Create it:
kubectl -n argocd create secret tls argocd-server-tls \
  --cert=<(printf '%s\n' "$CRT") --key=<(printf '%s\n' "$KEY")
unset KEY
```

Check in the same shell; it prints `ok` when the server uses the new certificate:

```bash
curl --cacert <(printf '%s\n' "$CRT") "https://$IP/healthz"
```

- Argo CD loads the Secret without a restart.
- `create` fails if the Secret exists, also with `--dry-run=server`. To replace it, first run
  `kubectl -n argocd delete secret argocd-server-tls`.
- Browsers show a warning until the certificate is trusted on the device.
- Apple devices refuse a certificate that is valid for more than 825 days: use `-days 825` for them.
- Never print the Secret with `-o yaml` or `-o json`: the output contains the private key.
