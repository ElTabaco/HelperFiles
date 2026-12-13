# k3s nodes: install, versions, Ubuntu 26.04 notes

The cluster has two nodes: `mr0` (k3s server, the only control plane, embedded etcd, NFS server) and `mr2`
(k3s agent, GPU node). This file records what runs on the nodes and what to watch when you install or upgrade them.

## Current node state (2026-12-13)

| Item | mr0 (192.168.0.200) | mr2 (192.168.0.202) |
|---|---|---|
| OS | Ubuntu 26.04.1 LTS (resolute) | Ubuntu 26.04.1 LTS (resolute) |
| Kernel (default boot) | 7.0.0-48-generic (`linux-generic`) | 7.0.0-48-generic (`linux-generic-hwe-26.04`) |
| Fallback kernel (GRUB "Advanced options", `apt-mark manual`) | 6.8.0-155-generic | 7.0.0-44-generic |
| k3s | v1.37.4-rc3+k3s1, server | v1.37.4-rc3+k3s1, agent |
| Container runtime | containerd 2.3.8-k3s1 | containerd 2.3.8-k3s1 |
| k3s rollback binary | `/usr/local/bin/k3s.v1.37.3` (v1.37.3+k3s1) | `/usr/local/bin/k3s.v1.37.3` (v1.37.3+k3s1) |
| `sudo` | sudo-rs 0.2.13 (classic sudo: `/usr/bin/sudo.ws` 1.9.17p2) | same |
| `kernel.apparmor_restrict_unprivileged_unconfined` | `1` (26.04 default) | `1` (26.04 default) |
| Host AppArmor profiles disabled | none | `mosquitto` (see below) |

Cluster add-ons at the same date: MetalLB v0.16.2 (`../metallb`), Argo CD v3.4.18 (`../argocd`), Traefik 3.8.1
(k3s bundled chart, overrides in `../helm`).

Both nodes were upgraded from Ubuntu 24.04.5 with `do-release-upgrade` (mr2 first as the canary, then mr0). k3s was
upgraded before the OS (section "Why v1.37.4-rc3").

## Install (`install.sh`)

`install.sh` installs a k3s server with `--cluster-init`, a joining server and an agent, using the official
`get.k3s.io` script. Values come from `.env` in the repo root (copy `.env.example`):

| Variable | Required | Meaning |
|---|---|---|
| `K3S_SECRET` | yes | Cluster token (`K3S_TOKEN` for the install script). Never commit it |
| `K3S_SERVER` | yes | IP or hostname of the first server; the join URL is `https://<K3S_SERVER>:6443` |
| `INSTALL_K3S_VERSION` | no | k3s version to install, e.g. `v1.37.4-rc3+k3s1`. Unset = the current `stable` channel |

Server flags used by the script: `--cluster-init` (first server only), `--disable=servicelb` (MetalLB provides
LoadBalancer IPs), `--write-kubeconfig-mode 644`.

Run it as root:

```console
sudo bash kubernetes/k3s/install.sh
```

The script loads `.env` itself (`set -a`, so every value is exported to the k3s install script, including
`INSTALL_K3S_VERSION`). Don't rely on `sudo -E`: on Ubuntu 26.04 `sudo` is sudo-rs, which prints
`preserving the entire environment is not supported, '-E' is ignored`. Put the values into `.env` instead of
exporting them in your shell.

### Pin the k3s version

To install the same version that runs in the cluster, set it in `.env`:

```console
INSTALL_K3S_VERSION=v1.37.4-rc3+k3s1
```

A new node must run the same minor as the server (agents may not be newer than the server).

## Why v1.37.4-rc3 (a pre-release)

Ubuntu 26.04 sets `kernel.apparmor_restrict_unprivileged_unconfined=1`. With containerd up to 2.3.7 (k3s
v1.37.3+k3s1), signals between processes in a pod are then denied by AppArmor (`apparmor="DENIED"
operation="signal"`): `kill` inside a container fails and pods don't stop cleanly. The fix is in containerd 2.3.8
(Launchpad #2172640, containerd #14485 / PR #14590, k3s #15079). k3s v1.37.4-rc3+k3s1 is the first k3s build with
containerd 2.3.8-k3s1, so it was installed before the OS upgrade.

Move to the final `v1.37.4+k3s1` once it is released (same binary swap, server first).

Upgrade done here (in place, keeps the systemd unit and its flags): download `k3s` and `sha256sum-amd64.txt` from the
GitHub release, `sha256sum -c`, take an etcd snapshot on the server (`k3s etcd-snapshot save --name pre-<version>`),
keep the old binary (`/usr/local/bin/k3s.v1.37.3`), `install` the new binary, `systemctl restart k3s` (server) and
then `k3s-agent` (agents). Rollback: put the old binary back and restart the service.

## Ubuntu 26.04: AppArmor host profiles can confine container processes

With `apparmor_restrict_unprivileged_unconfined=1`, every container process runs with the stacked label
`cri-containerd.apparmor.d//&unconfined`. The `unconfined` part still attaches **host** AppArmor profiles by
executable path. Ubuntu 26.04 ships many confining profiles that attach by path (for example `mosquitto`,
`dig`, `nslookup`, `nc.openbsd`, `lsblk`, `tcpdump`, `wg`, `transmission-daemon`). A container that runs one of
those paths is confined by the host profile.

Seen on mr2: the MQTT pod (eclipse-mosquitto, `/usr/sbin/mosquitto`) went into CrashLoopBackOff with
`Unable to open config file '/mosquitto/config/mosquitto.conf'` and the kernel logged
`apparmor="DENIED" operation="open" profile="mosquitto" name="/mosquitto/config/mosquitto.conf"`.

Chosen fix: keep the 26.04 default (`=1`) and disable a host profile only when a container really hits it. The
host itself has no mosquitto installed, so it loses no protection:

```console
# disable the host profile (persistent across reboots)
sudo ln -s /etc/apparmor.d/mosquitto /etc/apparmor.d/disable/mosquitto
sudo apparmor_parser -R /etc/apparmor.d/mosquitto

# undo
sudo rm /etc/apparmor.d/disable/mosquitto
sudo apparmor_parser -r /etc/apparmor.d/mosquitto
```

Find hits with `journalctl -k -b | grep 'apparmor="DENIED"'` on the node; the `profile=` field names the host
profile. The alternative (not used) is `kernel.apparmor_restrict_unprivileged_unconfined = 0` in
`/etc/sysctl.d/`, which restores the 24.04 behaviour for all profiles at once.

## Other Ubuntu 26.04 notes

- `sudo` is sudo-rs (`update-alternatives --query sudo`); classic sudo stays installed as `/usr/bin/sudo.ws`.
  `sudo -S` works; `-E` is ignored (see above).
- coreutils are the Rust uutils (`coreutils-from-uutils`). The NFS backup script (`../nfs`) runs unchanged.
- `/etc/sysctl.d/10-*.conf` moved to `/usr/lib/sysctl.d/` (package `linux-sysctl-defaults`); local files such as
  `90-*.conf` are kept.
- The 24.04 init script `/etc/init.d/grub-common` stays as an obsolete conffile of `grub-common` and runs next to the
  new `grub2-common.service`; on mr0 the two raced once at boot (`grub-editenv: invalid environment block`,
  `grub2-common.service` failed, re-running it fixed it).
- Before a release upgrade, mark the running kernel `apt-mark manual` so it stays as the fallback (unattended-upgrades
  removes kernels that are marked auto and no longer needed).

## Uninstall

```console
sudo /usr/local/bin/k3s-uninstall.sh          # server
sudo /usr/local/bin/k3s-agent-uninstall.sh    # agent
```
