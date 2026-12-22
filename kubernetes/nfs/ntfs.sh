#!/bin/bash
# Formats a partition as NTFS (all data on it is lost), mounts it on /srv/nfs4 and creates the share directories.
# Usage: NTFS_DEVICE=<partition> NFS_SHARE_NAME=<name> ./ntfs.sh    Variables: README.md, section "ntfs.sh".
# https://ubuntu.com/server/docs/service-nfs
# https://wiki.ubuntuusers.de/NFSv4/

: "${NTFS_DEVICE:?NTFS_DEVICE not set, use the partition to format, for example /dev/sdx1 (see lsblk)}"
: "${NFS_SHARE_NAME:?NFS_SHARE_NAME not set, use the name of the exported directory below /srv/nfs4}"

# Install server, before the format: mkfs.ntfs is part of ntfs-3g
sudo apt-get update
sudo apt install -y ntfs-3g nfs-kernel-server nfs-common || exit 1

sudo fdisk -l
lsblk
# sudo mount -t ntfs-3g /dev/sdx1 /srv/nfs4
# Create new ntfs drive. Stop if it fails: chmod and chown below would change what is in /srv/nfs4 now.
sudo mkfs.ntfs -f "$NTFS_DEVICE" || exit 1

# Automount driver like USB sticks
# https://developerinsider.co/auto-mount-drive-in-ubuntu-server-22-04-at-startup/

lsblk -o NAME,FSTYPE,UUID,MOUNTPOINTS
#sudo nano /etc/fstab

#UUID=<ntfs-uuid> /media/ntfs ntfs3 defaults 0 0
#/media/ntfs  /srv/nfs4/public none  bind  0 0
sudo systemctl daemon-reload

# Create and link share folder
sudo mkdir /srv/nfs4 
sudo chmod -R -v 777 /srv/nfs4
sudo chown -R nobody:nogroup /srv/nfs4

# The device and not a fixed UUID: mkfs.ntfs gives the partition a new UUID
sudo mount -t ntfs3 "$NTFS_DEVICE" /srv/nfs4 || exit 1
findmnt --verify /srv/nfs4

#sudo mount --bind /media/ntfs /srv/nfs4


sudo mkdir /srv/nfs4/public
sudo mkdir "/srv/nfs4/$NFS_SHARE_NAME"
sudo chmod -R 777 /srv/nfs4
sudo chown -R nobody:nogroup /srv/nfs4
ls -l /srv/nfs4/

