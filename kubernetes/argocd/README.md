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

`argocd-server` serves TLS itself (self-signed certificate) on `https://<argocd-ip>`. `server.insecure` is **not** set:
the live `argocd-cmd-params-cm` has had no data since the server-side apply in July 2026. The former
`argocd-cmd-params-cm.yaml` (`server.insecure: "true"`) was removed: applying it would switch the server to plain HTTP
behind port 443 and break `https://<argocd-ip>`. Set it only together with a TLS-terminating ingress.
