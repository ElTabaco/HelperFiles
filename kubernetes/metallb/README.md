# MetalLB on k3s

Installs [MetalLB](https://metallb.universe.tf/) in L2 mode on a k3s cluster, replacing the built-in Klipper servicelb.

## Prerequisites

Disable Klipper (k3s's built-in load balancer) when installing k3s:

```console
# k3s install with servicelb disabled
curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="--disable servicelb" sh -
```

## Files

| File | Purpose |
|---|---|
| `apply.sh` | Install/upgrade MetalLB: `kubectl apply -k .` (vendored manifest + patches), auth-delegator RBAC, IP pool |
| `delete.sh` | Remove MetalLB (handles stuck finalizers from webhooks) |
| `kustomization.yaml` | Vendored upstream manifest + the two patches below |
| `manifests/metallb-native.yaml` | Vendored MetalLB **v0.16.2**, byte-identical to upstream `config/manifests/metallb-native.yaml` |
| `patches/resources.yaml` | Memory requests/limits for `controller` and `speaker` (table below) |
| `patches/webhook-failurepolicy.yaml` | All 6 validating webhooks `failurePolicy: Fail` -> `Ignore` |
| `manifests/auth-delegator.yaml` | `system:auth-delegator` + auth-reader RBAC (required for metrics endpoint auth) |
| `manifests/ipaddresspool.yaml` | IPAddressPool `first-pool` + L2Advertisement `empty`, with the IP range of this cluster |

## Install

```console
# First and last IP of the pool (example addresses)
./apply.sh 192.0.2.10 192.0.2.20

# Or via env vars
METALLB_IP_START=192.0.2.10 METALLB_IP_END=192.0.2.20 ./apply.sh
```

| Argument | Variable | Required | Default | Meaning |
|---|---|---|---|---|
| 1 | `METALLB_IP_START` | yes | | first IPv4 address of the pool |
| 2 | `METALLB_IP_END` | yes | | last IPv4 address of the pool |

An argument wins over the variable. Without a range `apply.sh` stops before it touches the cluster and prints the range
that is in `manifests/ipaddresspool.yaml`. To re-apply or upgrade this cluster, use exactly that range: another range
moves the IPs of the running `LoadBalancer` Services. `apply.sh` writes the range into a temporary copy, the manifest
itself is not changed.

Fixed values: namespace `metallb-system`, 180 s timeout for each rollout. `delete.sh` has no arguments and no variables.
Both scripts need `kubectl` with access to the cluster.

| Port | Used for |
|---|---|
| 9120/TCP | metrics of `controller` and `speaker`, HTTPS |
| 7946/TCP and UDP | `speaker` memberlist, between the nodes |
| 9443/TCP | webhook server of the `controller` (Service port 443) |
| 17472/TCP | liveness and readiness probes |

**The IP range must be reserved and NOT handed out by your DHCP server.** MetalLB answers ARP for these IPs when a `LoadBalancer`-typed Service requests one.

## Delete

```console
./delete.sh
```

Handles the stuck-namespace problem (webhook finalizers) by patching out finalizers if the namespace hangs in `Terminating`.

## Why the webhook `failurePolicy` patch

MetalLB ships with `failurePolicy: Fail` on its validating/mutating webhooks. On k3s, this can block resource creation when the webhook server isn't ready (timing race on fresh installs / restarts). `patches/webhook-failurepolicy.yaml` sets all 6 webhooks to `failurePolicy: Ignore`, which is the recommended k3s workaround. `apply.sh` stops if the rendered output still contains `failurePolicy: Fail` (upstream added or reordered webhooks).

## Prometheus scraping — known gotcha

MetalLB v0.16.x exposes metrics on port **9120 over HTTPS** (the port is literally named `metricshttps` in the pod spec). The upstream manifest bakes in `prometheus.io/scrape: "true"` + `prometheus.io/port: "9120"` annotations, but **annotation-based scraping defaults to HTTP** and can't set `scheme: https` per-target. This means:

- A Prometheus scrape config that filters on `prometheus.io/scrape=true` will hit MetalLB on HTTP and get HTTP 400
- To actually scrape MetalLB, you need a dedicated job with `scheme: https` + `tls_config.insecure_skip_verify: true` + `bearer_token_file`

**Additionally**, MetalLB's metrics endpoint (via controller-runtime) validates the bearer token using the Kubernetes TokenReview API. The controller ServiceAccount needs `system:auth-delegator` to do this — the Helm chart includes it, but the raw upstream manifest does **not**. Without it, every scrape fails with HTTP 500. The `auth-delegator.yaml` manifest in this repo fixes that gap.

Example scrape job (add to your Prometheus config):
```yaml
- job_name: 'metallb'
  scheme: https
  tls_config:
    insecure_skip_verify: true
  bearer_token_file: /var/run/secrets/kubernetes.io/serviceaccount/token
  kubernetes_sd_configs:
    - role: pod
      namespaces:
        names: [metallb-system]
  relabel_configs:
    - source_labels: [__meta_kubernetes_pod_label_app]
      action: keep
      regex: metallb
    - source_labels: [__meta_kubernetes_pod_container_port_name]
      action: keep
      regex: metricshttps
    - source_labels: [__meta_kubernetes_pod_label_component]
      target_label: component
```

## Memory requests / limits

Measured: `container_memory_working_set_bytes`, Prometheus, 14 days (2026-11-28 .. 2026-12-12).
Rule: limit = 2 x peak, at least 128Mi, rounded up to 64Mi; request = median, rounded up to 16Mi. CPU is not limited.

| Workload | Container | Peak 14 d | Median 14 d | Request | Limit |
|---|---|---|---|---|---|
| Deployment `controller` | `controller` | 107.1 MiB | 86.7 MiB | 96Mi | 256Mi |
| DaemonSet `speaker` | `speaker` | 86.5 MiB (max of 2 pods) | 83.8 MiB | 96Mi | 192Mi |

The speaker DaemonSet rolls one node at a time (`maxUnavailable: 1`, `maxSurge: 0`). During the roll the L2
announcement of an IP moves to the other node for a few seconds.

## Versions

- MetalLB: **v0.16.2** (vendored in `manifests/metallb-native.yaml`, unmodified upstream file)
- To upgrade: replace `manifests/metallb-native.yaml` with the new version's upstream file
  (`https://raw.githubusercontent.com/metallb/metallb/<tag>/config/manifests/metallb-native.yaml`), run
  `kubectl diff -k .`, then `./apply.sh <first-ip> <last-ip>`. The patches (memory limits, webhook `failurePolicy`) are re-applied by
  Kustomize; do not edit the vendored file by hand.
