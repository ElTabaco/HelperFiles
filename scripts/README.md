# Helper scripts

| Script | Purpose | Values |
|---|---|---|
| `update_script.sh` | runs an update script on a remote machine over SSH | [update_script.sh](#update_scriptsh) |
| `updateUbuntu.sh`, `updateDebian.sh` | upgrade all packages, purge old kernels, clean up | [updateUbuntu.sh](#updateubuntush), [updateDebian.sh](#updatedebiansh) |
| `cleanUbuntu.sh` | strips a fresh Ubuntu Server | [cleanUbuntu.sh](#cleanubuntush) |
| `cloneSD.sh` | clones an SD card and grows a partition of the card | [cloneSD.sh](#clonesdsh) |
| `fixUsbBoot.sh` | USB-SATA adapter: shows the kernel option for USB boot, tests the read speed | [fixUsbBoot.sh](#fixusbbootsh) |
| `cleanDebian.sh` | strips a Debian / Raspberry Pi OS system: masks the sleep targets, turns off syslog and journald, purges packages | no arguments, no variables; the package list is in the script |
| `cleanDocker.sh`, `cleanPodman.sh` | stop the compose project, prune unused containers, images and volumes, start it again; `cleanPodman.sh` first installs `podman` and `podman-compose` | no variables; run it in the directory of the compose file |
| `installDocker.sh` | installs Docker with `https://get.docker.com` | adds `$USER` to the group `docker` |
| `gpioStartup.sh` | sets a Raspberry Pi GPIO pin at boot | GPIO 4; writes `/usr/local/bin/gpio-startup.sh` and `/etc/systemd/system/gpio-startup.service` |
| `split_mp3.sh` | splits an MP3 file with `ffmpeg` | input `source.MP3` in the current directory, 120 s per part, output `000.mp3`, `001.mp3`, ... |
| `FileTransfer` | notes about `scp`, not a script | |

## update_script.sh

Runs an update script that is already on the remote machine, for example a copy of `updateDebian.sh`. The connection uses an SSH key.

### Steps to Set Up SSH Key Authentication:

1. **Generate SSH Key Pair** (if you haven't already):
   ```sh
   ssh-keygen -t rsa -b 4096 -C "your_email@example.com"
   ```
   Follow the prompts to save the key, usually at `~/.ssh/id_rsa`.

2. **Copy the Public Key to the Remote Server**:
   ```sh
   ssh-copy-id your_remote_username@your_remote_host_ip_or_domain
   ```

### Run it

```sh
scp scripts/updateDebian.sh user@192.0.2.10:
REMOTE_USER=user REMOTE_HOST=192.0.2.10 ./scripts/update_script.sh
```

| Variable | Required | Default | Meaning |
|---|---|---|---|
| `REMOTE_USER` | yes | | login name on the remote machine |
| `REMOTE_HOST` | yes | | IP address or host name of the remote machine; SSH port 22, another port goes into `~/.ssh/config` |
| `REMOTE_SCRIPT_PATH` | no | `updateDebian.sh` | script on the remote machine, absolute or relative to the home directory of `REMOTE_USER`; it is started with `bash`. Do not use `~`: in quotes the remote machine does not expand it, without quotes your own shell puts in your local home directory. `updateDebian.sh` already means `~/updateDebian.sh` |
| `SSH_KEY_PATH` | no | `~/.ssh/id_rsa` | private SSH key |

The script stops with an error if a required variable is missing. `sudo` and `apt` can ask in the terminal (`ssh -t`). The exit code is the exit code of the remote script, or 255 if the connection fails.

To run a local script on a remote machine without copying it: `ssh user@192.0.2.10 'bash -s' < local_script.sh` (no terminal, so `sudo` cannot ask for a password). The script is then the standard input of its own commands: a command that asks takes the next script line as the answer, and a blank line means yes for `apt-get`. `updateUbuntu.sh` and `updateDebian.sh` prevent that, see [Without a terminal](#without-a-terminal); for other scripts use `scp` and `ssh -t`.

### Security Note:

Using SSH keys is much more secure than passwords. Ensure your private key is kept secure and not exposed.

## cleanUbuntu.sh

Strips a fresh Ubuntu Server install down to a minimal headless system. No arguments, no variables. Every step runs with `sudo`, without confirmation, and the script does not stop on errors.

```sh
./scripts/cleanUbuntu.sh
```

> **Not meant for k3s nodes.** It purges `open-iscsi` and `cryptsetup*`, stops the systemd journal and lets apt remove packages that were only installed as dependencies. If you run it on a k3s node anyway, do the checks in [Before running it on a k3s node](#before-running-it-on-a-k3s-node) first.

### What it does

| Step | Action | Values |
|------|--------|--------|
| Power saving off | `systemctl stop` + `mask` | `sleep.target`, `suspend.target`, `hibernate.target`, `hybrid-sleep.target` |
| Syslog socket off | `systemctl stop` + `disable` | `syslog.socket` |
| Journal off | `systemctl stop` + `disable` | `systemd-journald-dev-log.socket`, `systemd-journald.socket`, `systemd-journald-audit.socket`, `systemd-journal-flush.service`, `systemd-journald.service` |
| Disabled, not stopped | `systemctl disable` | `systemd-fsck-root.service`, `systemd-logind.service` |
| Boot target | `systemctl enable` + `set-default` | `multi-user.target` (text mode) |
| Purge packages | `apt-get -y purge --auto-remove` | see next table |
| List services | `service --status-all` | output only |
| Clean up | `apt -y -f autoremove`, `apt -y autoclean` | removes automatically installed packages that nothing needs any more; deletes package files from the apt cache that can no longer be downloaded |

Purged packages (`*` is a name pattern; `--auto-remove` also removes their unused dependencies):

| Package / pattern | What it is |
|---|---|
| `cloud*`, `cloud-init` | cloud-init and the other cloud image tools |
| `snapd` | snap package manager |
| `plymouth` (listed twice) | boot splash |
| `cryptsetup*` | LUKS disk encryption tools |
| `avahi-daemon` | mDNS (`<host>.local`) |
| `appor*` | apport crash reporter |
| `ufw` | firewall front end |
| `open-vm-tools` | VMware guest tools |
| `open-iscsi` | iSCSI initiator (`iscsid`) |
| `pollinate` | entropy seeding client |
| `ubuntu-advantage-tools` | Ubuntu Pro client |
| `firmware-nvidia-graphics` | NVIDIA graphics firmware |
| `lxd*` | LXD container manager |
| `landscape-common` | Landscape client base |
| `cups*` | printing |
| `samba*` | SMB file sharing |
| `modemmanager` | mobile broadband modems |
| `bolt` | Thunderbolt device manager |
| `bluez*` | Bluetooth |
| `ubuntu-server-minimal`, `ubuntu-server` | metapackages of the server install |

### Kept on purpose

| Package | Why it is not purged |
|---|---|
| `unattended-upgrades` | installs security updates automatically |
| `rpcbind` | dependency of `nfs-common` and `nfs-kernel-server`; purging it removes both, so no NFS mounts (`kubernetes/k3s/install.sh` installs `nfs-common` on k3s nodes) and no NFS server (see `kubernetes/nfs`) |

The script no longer purges them by name. apt can still remove a package that was only installed as a dependency; after a run check with `dpkg -s unattended-upgrades rpcbind`.

### Before running it on a k3s node

| Check | How | If it applies |
|---|---|---|
| iSCSI storage (Longhorn, OpenEBS, iSCSI volumes) | `kubectl get storageclass`, `systemctl is-active iscsid` | do not run it, or remove `open-iscsi` from the script first |
| LUKS / encrypted volumes | `lsblk -o NAME,TYPE,FSTYPE`, `cat /etc/crypttab` | do not run it: `cryptsetup*` is purged and encrypted volumes can no longer be opened |
| Journal | the script stops journald | no new entries in `journalctl -u k3s` / `-u k3s-agent` while it is stopped; check `systemctl is-active systemd-journald` after the next reboot |
| Packages apt would remove | `sudo apt-get -s autoremove`, and the purge commands of the script with `-s` | read the `REMOVED` list: `nfs-common`, `rpcbind`, `unattended-upgrades` and anything the node needs must not be in it |
| Workloads | `kubectl drain <node> --ignore-daemonsets --delete-emptydir-data` | one node at a time; `kubectl uncordon <node>` afterwards |

## updateUbuntu.sh

Upgrades all apt packages of an Ubuntu system, then deletes caches, logs, backup files and old boot files. No arguments, no variables. All system steps run with `sudo` and without confirmation, except the kernel purge, which asks. Without a terminal on standard input (`ssh ... 'bash -s' < script`, cron) nobody can answer: no kernel is purged, see [Without a terminal](#without-a-terminal). The script does not stop on errors. `~` is the home directory of the user who starts the script.

```sh
./scripts/updateUbuntu.sh
```

> **Not for k3s nodes.** It deletes `/var/log/*` (pod and container logs in `/var/log/pods` and `/var/log/containers`, the systemd journal in `/var/log/journal`), truncates every file under `/var/log` to 0 bytes, vacuums the journal to 1 MB, deletes `/var/cache/*` (including the debconf database in `/var/cache/debconf`), deletes `*.bak` and `*~` files under `/etc` and `~`, and upgrades all packages without draining the node. See [Before running it on a k3s node](#before-running-updateubuntush-on-a-k3s-node).

### What it does

Steps in the order of the script:

| Step | Command | Values |
|------|---------|--------|
| Package lists | `sudo apt-get update` | |
| Fix broken dependencies | `sudo apt-get -y -f install` | |
| Upgrade | `sudo apt-get -y full-upgrade`, then `sudo apt-get -y dist-upgrade` | all packages, new dependencies installed and packages removed as needed; no reboot, no drain |
| List kernels | `dpkg --list` filtered with `grep` | `linux-image`, `linux-kernel` lines, then the count of `linux-image` / `linux-headers` lines; output only |
| Kernel purge | `purge_old_kernels`: `sudo apt-get --purge remove <packages>` | installed `linux-image-*` / `linux-headers-*` packages of the running flavour that are older than the running kernel; apt-get asks before it removes them. See [Kernel purge](#kernel-purge) |
| apt clean-up | `sudo apt -y -f autoremove --purge`, `sudo apt -y clean`, `sudo apt -y autoclean`, `sudo apt -y -f autoremove` | removes automatically installed packages that nothing needs any more (with their config files); empties the apt package cache |
| Backup files in `/etc` | `sudo find /etc -type f -delete` | `*~`, `*.bak`, `*.dpkg-old`, `*.dpkg-dist` |
| Truncate logs | `sudo find /var/log -type f -exec truncate -s 0 {} \;` | every file under `/var/log`, including the binary journal files |
| Trash and backup files in `~` | `rm -rf -v`, `find ~ -type f -delete` | `~/.local/share/Trash/*`; `*~` and `*.bak` anywhere under `~` |
| Old boot files | `sudo rm -r -v` | `/boot/firmware/*.bak`, `/boot/firmware/overlays/*.bak`, `/boot/*.old` (an error if nothing matches) |
| apt lists and temp files | `sudo rm -fR -v` | `/var/lib/apt/lists`, `/tmp/*`, `/var/tmp/*` |
| Snap, logs, caches | `sudo rm -rf -v` | `/var/lib/snapd`, `/snap`, `/var/snap`, `/var/log/*`, `/var/cache/*`, `~/.cache/*` |
| Journal | `sudo journalctl --vacuum-size=1M` | archived journal files down to 1 MB |

Commented out, not run: `timedatectl set-timezone Europe/Berlin`, `localedef` for `en_US.UTF-8`, `passwd`.

### Kernel purge

`updateUbuntu.sh` and `updateDebian.sh` contain the same two functions, so each script still works when it is copied alone to another machine.

| Package | Purged? |
|---|---|
| Running kernel (`uname -r`): image and headers | never |
| Newer kernel, for example the one the upgrade has just installed | no |
| Meta packages without a full version in the name (`linux-image-generic`, `linux-image-amd64`) | not selected; apt lists one for removal if it depends on a selected package, then answer `n` |
| Packages on hold, packages marked with `sudo apt-mark manual <package>` (fallback kernel) | no |
| Other flavours than the running one (running `6.8.0-1013-oem`: every `generic` kernel; running `rpi-v8`: every `rpi-2712` kernel) | no, their version numbers do not compare |
| Headers that flavours share (`linux-headers-6.8.0-48`, `linux-headers-6.12.48+deb13-common`) | not selected; the `apt autoremove --purge` that follows removes them when no installed package needs them any more |
| Older `linux-image-*` / `linux-headers-*` packages of the running flavour (`generic`, `amd64`, `rpi-v8`, ...) | yes, after the apt question |
| Any package, if the running kernel was not installed from a `linux-image-*` package (container, own kernel) | no |

The following `apt autoremove --purge` removes modules that belonged to a purged kernel. apt itself never autoremoves the running kernel.

Test with sample package lists, removes nothing: `bash tests/test-kernel-cleanup.sh`. All tests of the repository: `bash tests/run-tests.sh` (needs `bash`, `git`, `tar`, `dpkg` and `script` from `bsdutils`; no root).

### Without a terminal

`updateUbuntu.sh` and `updateDebian.sh` check if standard input is a terminal. If not (`ssh ... 'bash -s' < script`, a pipe, cron), all their commands read `/dev/null`:

| Question | In a terminal | Without a terminal |
|---|---|---|
| Purge the old kernels? (`apt-get --purge remove`) | your answer | `apt-get` aborts, no kernel is purged, the script goes on. A piped `yes` is not read |
| A package brings a new version of a config file that you have changed (`dpkg`) | your answer | your file stays (`-o Dpkg::Options::=--force-confold` for `-f install`, `full-upgrade` and `dist-upgrade`) |

### Before running updateUbuntu.sh on a k3s node

Drain the node first, and do not run the script as is.

| Step | How |
|---|---|
| Drain | `kubectl drain <node> --ignore-daemonsets --delete-emptydir-data`, one node at a time |
| Do not run the script as is | run only the apt steps (`apt-get update`, `apt-get -y full-upgrade`, `apt -y autoremove --purge`, `apt -y clean`) or remove the `/var/log`, `/var/cache`, `journalctl --vacuum-size` and `find /etc` lines from a copy of the script |
| Reboot if the kernel was upgraded | `[ -f /var/run/reboot-required ] && sudo reboot` |
| Uncordon | `kubectl uncordon <node>` and `kubectl get nodes` shows `Ready` |

## updateDebian.sh

Upgrades all apt packages of a Debian or Raspberry Pi OS system, then deletes caches and temporary files. No arguments, no variables. All system steps run with `sudo` and without confirmation, except the kernel purge, which asks. Without a terminal on standard input (`ssh ... 'bash -s' < script`, cron) nobody can answer: no kernel is purged, see [Without a terminal](#without-a-terminal). The script does not stop on errors. `~` is the home directory of the user who starts the script.

```sh
./scripts/updateDebian.sh
```

| Step | Command | Values |
|------|---------|--------|
| Autoremove | `sudo apt -y -f autoremove` | |
| Upgrade | `sudo apt-get update`, `-y -f install`, `-y full-upgrade`, `-y dist-upgrade` | all packages; no reboot |
| List kernels | `dpkg --list` filtered with `grep` | output only |
| Kernel purge | `purge_old_kernels` | see [Kernel purge](#kernel-purge) |
| apt clean-up | `sudo apt -y -f autoremove --purge`, `sudo apt -y -f autoremove`, `sudo apt autoclean` | |
| apt lists, temp files, cache | `sudo rm -fR -v` | `/var/lib/apt/lists`, `/tmp/*`, `/var/tmp/*`, `~/.cache` |
| Journal | `sudo journalctl --vacuum-size=5M` | archived journal files down to 5 MB |
| List services | `sudo service --status-all` | output only |

## cloneSD.sh

Clones an SD card into an image file in the current directory, then grows one partition of the card to the end of the card. **It changes the card**: check `SD_DEVICE` with `lsblk` first. Needs `sudo`, `fdisk`, `dd`, `parted`, `findmnt`, `e2fsck` and `resize2fs`.

```sh
SD_DEVICE=/dev/sdx SD_PARTITION=2 ./scripts/cloneSD.sh
```

| Variable | Default | Meaning |
|---|---|---|
| `SD_DEVICE` | `/dev/mmcblk0` | the SD card: the kernel name of the whole device (`/dev/mmcblk0`, `/dev/sdx`), not a partition and not `/dev/disk/by-id/...` |
| `SD_PARTITION` | `3` | number of the partition to grow; it must be the last one on the card and hold an ext4 file system |
| `IMAGE_FILE` | `sdcard_<yymmdd>.img` | image file, as large as the card |

Steps: `dd` to `IMAGE_FILE`, `parted resizepart <SD_PARTITION> 100%`, `e2fsck -f -y`, `resize2fs`. If the partition (`/dev/mmcblk0p3`, `/dev/sdx2`) is not a block device, the script stops before the clone with exit code 1. It stops at the first error, so the card is not changed if the clone fails. If the partition is mounted, only the image is written and the exit code is 1. The image file itself is not resized.

## fixUsbBoot.sh

Lists the USB devices, prints the kernel option that turns UAS off for a USB-SATA adapter (`usb-storage.quirks=<vendor>:<product>:u`) and tests the read speed. It changes nothing: add the option yourself to `/boot/firmware/cmdline.txt` (older systems: `/boot/cmdline.txt`); `cfg_ubuntu/cmdlineSSD.txt` is an example. No variables. The speed test reads `/dev/sda`. Needs `lsusb` (package `usbutils`) and `hdparm`.
