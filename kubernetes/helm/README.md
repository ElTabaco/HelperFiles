# k3s bundled Helm charts: HelmChartConfig overrides

k3s installs Traefik (and the Traefik / Gateway API CRD charts) itself as `HelmChart` objects in `kube-system`.
They are not Argo CD apps. Local settings go into `HelmChartConfig` objects with the same name; k3s merges them into
the chart values and re-runs the `helm-install-<name>` job whenever the config changes.

## Files

| File | Purpose |
|---|---|
| `helm-chart-config.yaml` | `HelmChartConfig` `traefik` (values below) and `gateway-api-crd` (k3s v1.37.3 workaround) |
| `apply.sh` | `kubectl apply -f helm-chart-config.yaml`, then waits 10 s and up to 300 s each for the `helm-install-traefik` job and the Traefik rollout. No arguments, no variables; needs `kubectl` with access to the cluster |

## Apply

```console
cd kubernetes/helm
kubectl apply -f helm-chart-config.yaml
kubectl -n kube-system get jobs helm-install-traefik      # must reach Complete
kubectl -n kube-system get pods -l app.kubernetes.io/name=traefik
```

A live `kubectl patch` of these objects is not reverted by anything, so always change this file too.

## `traefik` values

| Value | Setting | Why |
|---|---|---|
| `additionalArguments` | `--api`, `--api.dashboard=true`, `--api.insecure=true`, `--log.level=INFO`, ACME resolver `myresolver` (TLS challenge, storage `/data/acme.json`) | Dashboard without auth on the LAN; ACME resolver for IngressRoutes |
| `ports.traefik.expose` | `{default: true}` | Traefik v3 chart (k3s >= 1.32): `expose` is a map; a bool makes every helm-install-traefik run fail |
| `ports.traefik.exposedPort` | `9000` | Keeps the dashboard on `http://<traefik-ip>:9000/dashboard/` (the v3 chart moved it to 8080) |
| `providers.kubernetesCRD.allowCrossNamespace` | `true` | IngressRoutes may reference services in other namespaces |
| `resources.requests.memory` | `144Mi` | 14-day median working set 131.9 MiB, rounded up to 16Mi |
| `resources.limits.memory` | `320Mi` | 2 x 14-day peak (136.0 MiB), rounded up to 64Mi |
| `service.spec.ipFamilyPolicy` | `SingleStack` | Overrides the k3s `HelmChart` default `PreferDualStack` (see below) |
| `service.spec.ipFamilies` | `[IPv4]` | The cluster and the MetalLB pool `first-pool` are IPv4 only |

IPv4 only: the k3s `HelmChart` `traefik` sets `service.spec.ipFamilyPolicy: PreferDualStack`, and the MetalLB pool
`first-pool` has no IPv6 range, so MetalLB logs `AdditionalAssignFailed` on the Service at every reconcile.

Memory measured with `container_memory_working_set_bytes` in Prometheus, 2026-11-28 .. 2026-12-12. CPU is not limited.
If Traefik is OOMKilled (`kubectl -n kube-system get pods -l app.kubernetes.io/name=traefik`,
`lastState.terminated.reason`), raise the limit here and re-apply.

## Traefik Service and MetalLB

The Traefik chart creates the `LoadBalancer` Service `kube-system/traefik`. It carries no MetalLB annotations from this
repo and none set by hand. Its IP (`<traefik-ip>`, see `kubectl -n kube-system get svc traefik`) is not pinned: it is
the first address of the MetalLB pool `first-pool` (range in `kubernetes/metallb/manifests/ipaddresspool.yaml`), so
MetalLB assigns it automatically. The only MetalLB annotation on the live Service is
`metallb.io/ip-allocated-from-pool`, which MetalLB writes itself.

A hand-added `metallb.universe.tf/allow-shared-ip: shared-ip-key` was removed on 2026-12-12: no other Service shares
the IP, and MetalLB v0.16 reports the `metallb.universe.tf/*` keys as deprecated (`deprecatedAnnotation` event).
Do not add MetalLB annotations to the Service by hand. If the IP ever has to be pinned or shared, set them here under
`service.annotations` with the current `metallb.io/*` names (for example `metallb.io/loadBalancerIPs`).

## `gateway-api-crd` values

| Value | Setting | Why |
|---|---|---|
| `failurePolicy` | `retry` | Explicit: the HelmChartConfig default `reinstall` would uninstall the chart and delete the Gateway API CRDs |
| `forceConflicts` | `false` | k3s v1.37.3 (klipper-helm v0.14.0) passes `--force-conflicts` without server-side apply, Helm 4 rejects it and the job loops every ~7 s (k3s-io/k3s#15097). Remove this document after a k3s release with klipper-helm >= v0.14.1 (v1.37.4) |
