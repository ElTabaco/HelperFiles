#!/bin/bash
# Clones an SD card into an image file, then grows one ext4 partition of the card to the end of the card.
# Variables: scripts/README.md, section "cloneSD.sh".
set -euo pipefail

SD_DEVICE="${SD_DEVICE:-/dev/mmcblk0}"
SD_PARTITION="${SD_PARTITION:-3}"
IMAGE_FILE="${IMAGE_FILE:-sdcard_$(date +%y%m%d).img}"

# /dev/mmcblk0 -> /dev/mmcblk0p3, /dev/sdx -> /dev/sdx3
if [[ "$SD_DEVICE" == *[0-9] ]]; then
    PARTITION_DEVICE="${SD_DEVICE}p${SD_PARTITION}"
else
    PARTITION_DEVICE="${SD_DEVICE}${SD_PARTITION}"
fi
# The name above is only right for kernel names: /dev/disk/by-id/... calls its partitions ...-part3, and a mount check
# of a wrong name always passes.
if [ ! -b "$PARTITION_DEVICE" ]; then
    echo "ERROR: ${PARTITION_DEVICE} is not a block device, nothing done. Check SD_DEVICE and SD_PARTITION with lsblk;" \
        "SD_DEVICE is a kernel name like /dev/mmcblk0 or /dev/sdx, not /dev/disk/by-id/..." >&2
    exit 1
fi

sudo fdisk -l
echo "Clone SD-Card ${SD_DEVICE} to ${IMAGE_FILE}"
sudo dd bs=4M if="$SD_DEVICE" of="$IMAGE_FILE"
df -h

# https://askubuntu.com/questions/1174487/re-size-the-img-for-smaller-sd-card-how-to-shrink-a-bootable-sd-card-image
echo "Resize SD-Card: grow ${PARTITION_DEVICE} to the end of ${SD_DEVICE}"
if findmnt --source "$PARTITION_DEVICE" >/dev/null; then
    echo "ERROR: ${PARTITION_DEVICE} is mounted, not resized. Unmount it or use another machine." >&2
    exit 1
fi
sudo parted -s "$SD_DEVICE" unit MB print free
sudo parted -s "$SD_DEVICE" resizepart "$SD_PARTITION" 100%
# resize2fs needs a checked file system; e2fsck exit code 1 = errors corrected
sudo e2fsck -f -y "$PARTITION_DEVICE" || { rc=$?; [ "$rc" -eq 1 ] || exit "$rc"; }
sudo resize2fs "$PARTITION_DEVICE"
