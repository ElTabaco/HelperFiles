#!/usr/bin/env bash
# scripts/cloneSD.sh and scripts/fixUsbBoot.sh. sudo, findmnt, df and lsusb are stubs, no disk is touched.
# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
cd "$WORK" || exit 1

# --- cloneSD.sh
# shellcheck disable=SC2016
stub sudo 'case "$1" in dd) exit "${DD_RC:-0}" ;; e2fsck) exit "${E2FSCK_RC:-0}" ;; esac'
stub df
# shellcheck disable=SC2016
stub findmnt 'exit "${MOUNTED_RC:-1}"' # findmnt: 0 = mounted, 1 = not mounted
# The partitions of the tests do not exist here: BASH_ENV turns the builtin [ off in cloneSD.sh, the stub [ answers -b.
echo 'enable -n [' > "$WORK/no-builtin"
cat > "$STUBS/[" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" =~ ^(!\ )?-b\ (.*)\ \]$ ]]; then
    [[ " $BLOCK_DEVICES " == *" ${BASH_REMATCH[2]} "* ]]
    rc=$?
    [[ -z "${BASH_REMATCH[1]}" ]] || rc=$((1 - rc)) # [ ! -b ... ]
    exit "$rc"
fi
exec /usr/bin/[ "$@"
EOF
chmod +x "$STUBS/["
clone() {
    : > "$CALLS"
    env -u SD_DEVICE -u SD_PARTITION -u IMAGE_FILE BASH_ENV="$WORK/no-builtin" BLOCK_DEVICES="/dev/mmcblk0p3 /dev/sdx2" \
        "$@" bash "$REPO/scripts/cloneSD.sh" 2>&1
}
changes() { grep -E '^sudo (dd|parted .*resizepart|e2fsck|resize2fs|fdisk /)' "$CALLS"; }

check "cloneSD.sh: bash -n" "" "$(bash -n "$REPO/scripts/cloneSD.sh" 2>&1)"
clone >/dev/null; rc=$?
check "cloneSD.sh default: exit code 0" 0 "$rc"
check "cloneSD.sh default: clone, grow partition 3 to the end, check, grow the file system" \
"sudo dd bs=4M if=/dev/mmcblk0 of=sdcard_$(date +%y%m%d).img
sudo parted -s /dev/mmcblk0 resizepart 3 100%
sudo e2fsck -f -y /dev/mmcblk0p3
sudo resize2fs /dev/mmcblk0p3" "$(changes)"
clone SD_DEVICE=/dev/sdx SD_PARTITION=2 IMAGE_FILE=card.img >/dev/null
check "cloneSD.sh variables: device without p before the partition number" \
"sudo dd bs=4M if=/dev/sdx of=card.img
sudo parted -s /dev/sdx resizepart 2 100%
sudo e2fsck -f -y /dev/sdx2
sudo resize2fs /dev/sdx2" "$(changes)"
by_id=/dev/disk/by-id/usb-Example_Reader_0123456789-0:0 # its partitions are named ...-part3, not ...p3
out="$(clone SD_DEVICE="$by_id")"; rc=$?
check "cloneSD.sh /dev/disk/by-id: exit code 1, no clone, the card is not changed" "1 " "$rc $(changes)"
contains "cloneSD.sh /dev/disk/by-id: names the partition it has looked for" "$out" "${by_id}p3 is not a block device"
: > "$WORK/card2"
clone BASH_ENV= SD_DEVICE="$WORK/card" SD_PARTITION=2 >/dev/null; rc=$?
check "cloneSD.sh partition is a regular file (real test, no stub): exit code 1, the card is not changed" "1 " "$rc $(changes)"
out="$(clone MOUNTED_RC=0)"; rc=$?
check "cloneSD.sh mounted partition: exit code 1" 1 "$rc"
check "cloneSD.sh mounted partition: only the clone" "sudo dd bs=4M if=/dev/mmcblk0 of=sdcard_$(date +%y%m%d).img" "$(changes)"
contains "cloneSD.sh mounted partition: says why" "$out" "/dev/mmcblk0p3 is mounted"
clone DD_RC=1 >/dev/null; rc=$?
check "cloneSD.sh clone fails: exit code 1, card is not changed" "1 1" "$rc $(changes | grep -c .)"
clone E2FSCK_RC=1 >/dev/null
contains "cloneSD.sh e2fsck corrected errors (1): file system still grows" "$(changes)" "resize2fs"
clone E2FSCK_RC=4 >/dev/null; rc=$?
check "cloneSD.sh e2fsck left errors (4): stops" "4 0" "$rc $(changes | grep -c resize2fs)"

# --- fixUsbBoot.sh
: > "$CALLS"
stub lsusb
out="$(bash "$REPO/scripts/fixUsbBoot.sh" 2>&1)"; rc=$?
check "fixUsbBoot.sh: exit code 0" 0 "$rc"
lacks "fixUsbBoot.sh: no pasted text runs as a command" "$out" "command not found"
lacks "fixUsbBoot.sh: no pasted path runs as a command" "$out" "No such file"
contains "fixUsbBoot.sh: prints the kernel option to add" "$out" "usb-storage.quirks=152d:0578:u"
check "fixUsbBoot.sh: commands" "$(printf '%s\n' 'lsusb ' 'lsusb -t' 'sudo hdparm -tT /dev/sda' 'sudo hdparm -tT --direct /dev/sda')" \
    "$(cat "$CALLS")"
finish
