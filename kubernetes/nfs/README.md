# nfs file share

Build a own nfs file share.

_Everyone can contribute and commit solved bugs is welcome_

Paths and addresses in this file are examples: `/srv/nfs/example` stands for the exported directory
(`/srv/nfs4/<NFS_SHARE_NAME>` when `ntfs.sh` created it), `192.0.2.10` for mr0 and `192.0.2.12` for mr2.

## Files

| File | Purpose |
|---|---|
| `ntfs.sh` | installs the NFS server, formats a partition and creates the share directories (first setup, see [ntfs.sh](#ntfssh)). It does not copy `resources/`, that is `filecopy.sh` |
| `filecopy.sh` | copies `resources/` to `/etc/systemd/system/` and `/usr/local/bin/` and runs `systemctl daemon-reload` (see [Install or update](#install-or-update)); run it in `kubernetes/nfs`. No variables; it stops before the copy if `SOURCE_DIR` or `BACKUP_DIR` is missing or empty in `/etc/default/backup` |
| `resources/usr/local/bin/backup.sh`, `backup.service`, `backup.timer` | monthly backup (see below) |
| `resources/usr/local/bin/ntfsmount.sh`, `mrntfs.service` | mounts `/dev/sdb1` (ntfs-3g) on `/srv/nfs4` at boot; no variables, change the device in `ntfsmount.sh` |
| `nfs-speedtest.sh` | command notes: `iperf` (port 5001/TCP) and a `dd` write test of 8 GB; run the lines one by one |

NFSv4 uses port 2049/TCP on the server.

## create nfs server und prepare strage

### ntfs.sh

**It formats the partition, all data on it is lost.** It installs `ntfs-3g` (contains `mkfs.ntfs`), `nfs-kernel-server`
and `nfs-common`, lists the disks, formats the partition as NTFS, mounts it on `/srv/nfs4` and creates
`/srv/nfs4/public` and `/srv/nfs4/<NFS_SHARE_NAME>` (mode 777, owner `nobody:nogroup`).

```console
lsblk
NTFS_DEVICE=/dev/sdx1 NFS_SHARE_NAME=example ./ntfs.sh
```

| Variable | Required | Default | Meaning |
|---|---|---|---|
| `NTFS_DEVICE` | yes | | partition to format and mount, for example `/dev/sdx1` |
| `NFS_SHARE_NAME` | yes | | name of the directory below `/srv/nfs4` that is exported to the cluster nodes |

Without one of them the script stops before the first command. It also stops with exit code 1 if the installation, the
format or the mount fails, so nothing is formatted without the packages. The mount does not survive a reboot: use
`mrntfs.service` or `/etc/fstab` (Step 5).

## Monthly backup (mr0)

`backup.timer` runs `backup.service` (`/usr/local/bin/backup.sh`) monthly. Every application gets its own backup,
and the newest 6 backups of each application are kept. `backup.service` reads the settings from
`/etc/default/backup`. `SOURCE_DIR` and `BACKUP_DIR` are required and have no default: without them `backup.sh` writes an
error to the journal and to `LOG_FILE` and exits with code 1.

| Setting | Value |
|---------|-------|
| Timer | `OnCalendar=monthly` (1st of the month, 00:00), `Persistent=true` (a missed run starts at the next boot) |
| Service | `backup.service`, `Type=oneshot`, runs as root |
| `SOURCE_DIR` | required, e.g. `/srv/nfs/example/apps` — every directory directly below it is one application (currently `jellyfin`, `media`, `mqtt`, `observer`, `openhab`, `teddycloud`). A new application directory is backed up automatically. Files and symlinks directly in `SOURCE_DIR` are not backed up (logged as `Skipped`); hidden directories (`.name`) are ignored. |
| `BACKUP_DIR` | required, e.g. `/srv/backup/example` — one sub directory per application: `<BACKUP_DIR>/<application>/` |
| File name | `<application>-YYYY-MM-DD.tar.gz` (tar + gzip), e.g. `<BACKUP_DIR>/openhab/openhab-2026-12-01.tar.gz`; written as `<application>-YYYY-MM-DD.tar.gz.part` and renamed when tar succeeds. A second run on the same day replaces the file of that day. |
| Paths in the archive | relative, starting with `<application>/` (e.g. `openhab/openhab/conf/...`) |
| `EXCLUDES` | default `teddycloud:library observer:prometheus` — space separated list of `<application>:<path below the application directory>` (no spaces in the path). The content of such a directory is not backed up; the empty directory itself stays in the archive. `teddycloud/library` is the audio library (several GB). `observer/prometheus` is the logged data of the observer: the TSDB of Prometheus (metrics of the last 30 days, about 2.5 GB); the Grafana data (`observer/grafana`: `grafana.db`, dashboards, plugins) is backed up. `EXCLUDES=""` disables all excludes. |
| `KEEP` | default `6` — per application: after a successful backup of an application, its oldest `<application>-YYYY-MM-DD.tar.gz` files beyond the newest 6 are deleted. Other files in `BACKUP_DIR` are never touched. |
| `LOG_FILE` | default `/var/log/backup.log` (one line per application backup, failure, skipped entry and deleted backup) |

* The applications are independent: if tar fails for one application (exit code > 1), its `.part` file is removed, none of its backups are deleted, the other applications are still backed up and the service exits with code 1. Tar exit code 1 (files changed while being read) is accepted.
* If `SOURCE_DIR` is missing or contains no directory, nothing is done and the service exits with code 1.
* `KEEP` must be a number >= 1; otherwise the backups are created, nothing is deleted and the service exits with code 1.
* All variables can be overridden from the environment for a test run, e.g. `SOURCE_DIR=/tmp/src BACKUP_DIR=/tmp/bk LOG_FILE=/tmp/log KEEP=2 EXCLUDES="app:cache" /usr/local/bin/backup.sh`.

Restore one application (stop the application first; the excluded content, `teddycloud/library` and `observer/prometheus`, is not in the backup and stays as it is on disk):

```console
# list
tar -tzf <BACKUP_DIR>/openhab/openhab-YYYY-MM-DD.tar.gz
# restore into the share
sudo tar -xzf <BACKUP_DIR>/openhab/openhab-YYYY-MM-DD.tar.gz -C <SOURCE_DIR>
```

### Install or update

Create the settings file once, before `filecopy.sh`, and put your own paths into it. On a host that already runs an
older `backup.sh` with built-in paths, take over exactly those paths (the part after `:-`):

```console
grep -E '^(SOURCE_DIR|BACKUP_DIR)=' /usr/local/bin/backup.sh    # paths of the installed script
sudo tee /etc/default/backup <<'EOF'
SOURCE_DIR=/srv/nfs/example/apps
BACKUP_DIR=/srv/backup/example
EOF
```

`filecopy.sh` copies everything in `resources/`, not only the backup, replaces the installed files and then runs
`systemctl daemon-reload`:

| From `resources/` | To |
|---|---|
| `etc/systemd/system/backup.service`, `backup.timer`, `mrntfs.service` | `/etc/systemd/system/` |
| `usr/local/bin/backup.sh`, `ntfsmount.sh` | `/usr/local/bin/` (a device changed only in the installed `ntfsmount.sh` is lost) |

It enables and starts nothing. Both variables need a value: `SOURCE_DIR=""` counts as missing.

```console
cd kubernetes/nfs && ./filecopy.sh
sudo systemctl enable --now backup.timer
systemctl list-timers backup.timer
# manual run
sudo systemctl start backup.service
tail /var/log/backup.log
```

# manual mount and umount

The export on mr0 only accepts the two cluster nodes (see Step 6), so these commands work on mr0 and mr2 only.
Any other host gets `access denied by server`.

* mount
```console
sudo mount -v -t nfs mr0:/srv/nfs/example Documents/destmount 
# or with ip
sudo mount -v -t nfs 192.0.2.10:/srv/nfs/example Documents/destmount 
```
* umount
```console
sudo umount -v Documents/destmount
```

To mount an NTFS SSD drive on startup and create an NTFS4 server in Ubuntu without using Samba, you can follow these steps. We'll use `ntfs-3g` for mounting the NTFS drive and `NFS` for sharing it across the network.

### Step 1: Install Required Packages

First, ensure that the required packages are installed.

```bash
sudo apt update
sudo apt install ntfs-3g nfs-kernel-server nfs-common
```

### Step 2: Identify the NTFS Drive

Identify the NTFS drive using the `lsblk` or `fdisk` command:

```bash
lsblk -f
```

Look for the NTFS partition, which will typically have a filesystem type of `ntfs`. Note its device name (e.g., `/dev/sdX1`).

### Step 3: Create a Mount Point

Create a directory where the NTFS partition will be mounted:

```bash
sudo mkdir -p /mnt/ntfs-drive
```

### Step 4: Mount the NTFS Drive

You can manually mount the NTFS drive to test:

```bash
sudo mount -t ntfs-3g /dev/sdX1 /mnt/ntfs-drive
```

### Step 5: Configure the Drive to Mount at Startup

Edit the `/etc/fstab` file to automatically mount the NTFS drive at startup:

```bash
sudo nano /etc/fstab
```

Add the following line at the end of the file:

```bash
/dev/sdX1 /mnt/ntfs-drive ntfs-3g defaults,auto,users,rw,umask=000 0 0
```

Replace `/dev/sdX1` with the actual device name of your NTFS partition.
Replace `/mnt/ntfs-drive` with the actual directory name to your NTFS partition.

Save and close the file.

### Step 6: Set Up an NFS Server

Now, configure the NFS server to share the mounted NTFS drive over the network.

Edit the NFS exports file:

```bash
sudo nano /etc/exports
```

Add the following line to export the directory. The line on mr0 has this form and these options (one line in
`/etc/exports`); replace the path and the addresses:

```bash
/srv/nfs/example 192.0.2.10(rw,async,insecure,no_subtree_check,all_squash,anonuid=0,anongid=0,crossmnt) 192.0.2.12(rw,async,insecure,no_subtree_check,all_squash,anonuid=0,anongid=0,crossmnt)
```

What the line means:

* **Clients `192.0.2.10` (mr0) and `192.0.2.12` (mr2)**: only the two k3s nodes may mount the share. The
  kubelet on each node mounts the volumes for its pods, so no other host needs access. Each client has its own
  option list in brackets; keep both lists identical. Do not use `*` (any host) again, see the next point.
* **`all_squash,anonuid=0,anongid=0`**: every user and group of a client is mapped to uid 0 / gid 0 (root) on
  mr0. The pods run with different user ids (for example openHAB, Grafana, Prometheus, Mosquitto, PostgreSQL)
  and all of them must be able to write to their directories. With this mapping they can, without a `chown`
  per application, and every file a pod creates belongs to `root:root` on mr0. The price: every allowed client
  has root rights on the whole share. That is why the client list is limited to the two nodes. A volume that
  must not be written is mounted with `readOnly: true` on the Kubernetes side.
* `rw,async`: read and write; the server answers before the data is on disk (faster, a crash of mr0 can lose the
  last writes).
* `insecure`: requests from client ports above 1023 are accepted.
* `crossmnt`: file systems mounted below `/srv/nfs/example` are exported too.
* `no_subtree_check`: the default, written out to avoid the warning of `exportfs`.

`exportfs -v` also prints `root_squash`, `wdelay`, `hide` and `sec=sys`. These are defaults, not part of the line;
`all_squash` already covers root.

To add a node, append a third client with the same option list (`<ip>(...)`) and run `sudo exportfs -ra`.
Mounted volumes keep working; no restart of the NFS server is needed.

### Step 7: Restart NFS Server

Restart the NFS server to apply the changes and sync:

```bash
sudo exportfs -ar
sudo systemctl restart nfs-kernel-server.service
sudo exportfs -ar
sudo exportfs -v 
sudo systemctl status nfs-kernel-server.service
```

After a change of `/etc/exports` on the running server, `sudo exportfs -ra` and `sudo exportfs -v` are enough.
Expected output of `exportfs -v` on mr0: two entries for the exported directory, one per node IP, and no `<world>` entry.

### Step 8: Test the NFS Share

You can now test the NFS share by mounting it on a client machine:

```bash
sudo mount -t nfs4 <server-ip>:/mnt/ntfs-drive /mnt/nfs-client
```

Replace `<server-ip>` with the IP address of your Ubuntu server.

### Step 9: Ensure NFS Starts at Boot

To ensure the NFS server starts at boot, enable the NFS service:

```bash
sudo systemctl enable nfs-kernel-server
```

### Conclusion

You've successfully mounted an NTFS SSD drive on startup in Ubuntu and created an NFS4 server to share it over the network without using Samba. The NTFS partition will automatically mount at boot, and the NFS server will be ready to serve the shared directory.
