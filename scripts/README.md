Using SSH keys is a more secure and preferred method for authenticating to remote machines. Here’s how you can modify the script to use SSH keys for authentication:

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

### Script Using SSH Keys:

```sh
#!/bin/bash

# Variables
REMOTE_USER="your_remote_username"
REMOTE_HOST="your_remote_host_ip_or_domain"
REMOTE_SCRIPT_PATH="/tmp/update_script.sh"
SSH_KEY_PATH="/path/to/your/private_key"  # typically ~/.ssh/id_rsa

# SSH into the remote machine and create the executable file
ssh -i ${SSH_KEY_PATH} ${REMOTE_USER}@${REMOTE_HOST} << 'EOF'
cat << 'SCRIPT' > ${REMOTE_SCRIPT_PATH}
#!/bin/bash
# This script updates the system and cleans up

# Update the package list
sudo apt-get update

# Upgrade all installed packages
sudo apt-get upgrade -y

# Perform distribution upgrade
sudo apt-get dist-upgrade -y

# Remove unused packages and clean up
sudo apt-get autoremove -y
sudo apt-get clean

echo "System update completed successfully."
SCRIPT

# Make the script executable
chmod +x ${REMOTE_SCRIPT_PATH}

# Run the script
${REMOTE_SCRIPT_PATH}

# Remove the script after execution (optional)
rm ${REMOTE_SCRIPT_PATH}
EOF
```

### Explanation:

1. **SSH Key Path**:
   - `SSH_KEY_PATH="/path/to/your/private_key"`: Specify the path to your private SSH key (usually `~/.ssh/id_rsa`).

2. **Use SSH with Key**:
   - `ssh -i ${SSH_KEY_PATH} ${REMOTE_USER}@${REMOTE_HOST}`: This line uses the `-i` option to specify the SSH key for authentication.
   - `ssh ${REMOTE_USER}@${REMOTE_HOST} 'bash -s' < local_script.sh`: run local script on remote machine

### Running the Script:

1. Save the script to a file, for example, `update_remote_with_key.sh`.
2. Make the script executable: `chmod +x update_remote_with_key.sh`.
3. Run the script: `./update_remote_with_key.sh`.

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

Upgrades all apt packages of an Ubuntu system, then deletes caches, logs, backup files and old boot files. No arguments, no variables. All system steps run with `sudo` and without confirmation, except the kernel purge, which asks. The script does not stop on errors. `~` is the home directory of the user who starts the script.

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
| Kernel purge | `purge_old_kernels`: `sudo apt-get --purge remove <packages>` | installed `linux-image-*` / `linux-headers-*` packages that are older than the running kernel; apt-get asks before it removes them. See [Kernel purge](#kernel-purge) |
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
| Running kernel (`uname -r`): image, headers and shared headers of the same version | never |
| Newer kernel, for example the one the upgrade has just installed | no |
| Meta packages without a full version in the name (`linux-image-generic`, `linux-image-amd64`) | not selected; apt lists one for removal if it depends on a selected package, then answer `n` |
| Packages on hold, packages marked with `sudo apt-mark manual <package>` (fallback kernel) | no |
| Older `linux-image-*` / `linux-headers-*` packages | yes, after the apt question |
| Any package, if the running kernel was not installed from a `linux-image-*` package (container, own kernel) | no |

The following `apt autoremove --purge` removes modules that belonged to a purged kernel. apt itself never autoremoves the running kernel.

Test with sample package lists, removes nothing: `bash tests/test-kernel-cleanup.sh`. All tests of the repository: `bash tests/run-tests.sh` (needs `bash`, `git`, `tar`, `dpkg`; no root).

### Before running updateUbuntu.sh on a k3s node

Drain the node first, and do not run the script as is.

| Step | How |
|---|---|
| Drain | `kubectl drain <node> --ignore-daemonsets --delete-emptydir-data`, one node at a time |
| Do not run the script as is | run only the apt steps (`apt-get update`, `apt-get -y full-upgrade`, `apt -y autoremove --purge`, `apt -y clean`) or remove the `/var/log`, `/var/cache`, `journalctl --vacuum-size` and `find /etc` lines from a copy of the script |
| Reboot if the kernel was upgraded | `[ -f /var/run/reboot-required ] && sudo reboot` |
| Uncordon | `kubectl uncordon <node>` and `kubectl get nodes` shows `Ready` |

## updateDebian.sh

Upgrades all apt packages of a Debian or Raspberry Pi OS system, then deletes caches and temporary files. No arguments, no variables. All system steps run with `sudo` and without confirmation, except the kernel purge, which asks. The script does not stop on errors. `~` is the home directory of the user who starts the script.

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
