#!/usr/bin/env bash
# Kernel clean-up of scripts/updateUbuntu.sh and scripts/updateDebian.sh: which packages are purged.
# The scripts themselves are never run: only their two kernel functions are loaded, with sample package lists.
# shellcheck disable=SC2317,SC2329  # the stub functions are called by the loaded functions
# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# function_of FILE NAME: source text of one shell function
function_of() { sed -n "/^$2() {\$/,/^}\$/p" "$1"; }

# Samples: "<dpkg status> <package>"
UBUNTU='ii  linux-headers-6.8.0-48
ii  linux-headers-6.8.0-48-generic
ii  linux-headers-6.8.0-155
ii  linux-headers-6.8.0-155-generic
ii  linux-headers-6.8.0-160
ii  linux-headers-6.8.0-160-generic
ii  linux-headers-generic
rc  linux-image-6.8.0-31-generic
hi  linux-image-6.8.0-45-generic
ii  linux-image-6.8.0-48-generic
ii  linux-image-6.8.0-155-generic
ii  linux-image-6.8.0-160-generic
ii  linux-image-generic
ii  linux-image-generic-hwe-24.04'
UBUNTU_RASPI='ii  linux-headers-6.8.0-1013-raspi
ii  linux-image-6.8.0-1009-raspi
ii  linux-image-6.8.0-1013-raspi
ii  linux-image-raspi'
DEBIAN='ii  linux-headers-6.12.48+deb13-amd64
ii  linux-headers-6.12.48+deb13-common
ii  linux-headers-6.12.57+deb13-amd64
ii  linux-headers-6.12.57+deb13-common
ii  linux-headers-amd64
ii  linux-image-6.1.0-18-amd64
ii  linux-image-6.12.48+deb13-amd64
ii  linux-image-6.12.57+deb13-amd64
ii  linux-image-amd64'
RASPBERRY='ii  linux-headers-6.12.47+rpt-common-rpi
ii  linux-headers-6.12.47+rpt-rpi-v8
ii  linux-image-6.1.0-rpi7-rpi-v8
ii  linux-image-6.6.31+rpt-rpi-2712
ii  linux-image-6.6.31+rpt-rpi-v8
ii  linux-image-6.12.47+rpt-rpi-2712
ii  linux-image-6.12.47+rpt-rpi-v8
ii  linux-image-rpi-v8'
OEM='ii  linux-headers-6.8.0-155
ii  linux-headers-6.8.0-155-generic
ii  linux-image-6.8.0-155-generic
ii  linux-image-6.8.0-1009-oem
ii  linux-image-6.8.0-1013-oem
ii  linux-image-6.8.0-1013-oem-64k'
I386='ii  linux-headers-6.11.2-686-pae
ii  linux-headers-6.11.2-common
ii  linux-image-6.10.9-686-pae
ii  linux-image-6.11.2-686-pae'

for script in updateUbuntu.sh updateDebian.sh; do
    file="$REPO/scripts/$script"
    lacks "$script: no filter on the unset \$i" "$(cat "$file")" '"$i"'
    check "$script: calls purge_old_kernels once" 1 "$(grep -cxE ' *purge_old_kernels' "$file")"
    unset -f old_kernel_packages purge_old_kernels
    eval "$(function_of "$file" old_kernel_packages)"
    eval "$(function_of "$file" purge_old_kernels)"
    if ! declare -F old_kernel_packages purge_old_kernels >/dev/null; then
        echo "FAIL - $script: functions old_kernel_packages and purge_old_kernels are missing"
        FAILED=1
        continue
    fi

    check "$script Ubuntu: only the older kernel; running, newer, meta, held and removed packages stay" \
        "$(printf '%s\n' linux-headers-6.8.0-48-generic linux-image-6.8.0-48-generic)" \
        "$(old_kernel_packages 6.8.0-155-generic <<<"$UBUNTU")"
    check "$script Ubuntu OEM: only the older kernel of the same flavour, generic 155 is not older than oem 1013" \
        "linux-image-6.8.0-1009-oem" "$(old_kernel_packages 6.8.0-1013-oem <<<"$OEM")"
    check "$script Ubuntu generic: a kernel of another flavour with a lower number stays" "" \
        "$(old_kernel_packages 6.8.0-155-generic <<<"${OEM//-1009-oem/-48-oem}")"
    check "$script Ubuntu on a Raspberry Pi: only the older kernel" "linux-image-6.8.0-1009-raspi" \
        "$(old_kernel_packages 6.8.0-1013-raspi <<<"$UBUNTU_RASPI")"
    check "$script Debian: only older kernels, common headers are left to apt autoremove" \
        "$(printf '%s\n' linux-headers-6.12.48+deb13-amd64 linux-image-6.1.0-18-amd64 linux-image-6.12.48+deb13-amd64)" \
        "$(old_kernel_packages 6.12.57+deb13-amd64 <<<"$DEBIAN")"
    check "$script Raspberry Pi OS: only older kernels of the running flavour, rpi-2712 stays" \
        "$(printf '%s\n' linux-image-6.1.0-rpi7-rpi-v8 linux-image-6.6.31+rpt-rpi-v8)" \
        "$(old_kernel_packages 6.12.47+rpt-rpi-v8 <<<"$RASPBERRY")"
    check "$script i386: the common headers of the running kernel stay" "linux-image-6.10.9-686-pae" \
        "$(old_kernel_packages 6.11.2-686-pae <<<"$I386")"
    check "$script oldest kernel is running: nothing" "" "$(old_kernel_packages 6.8.0-1009-raspi <<<"$UBUNTU_RASPI")"
    check "$script running kernel is not a package: nothing" "" "$(old_kernel_packages 7.0.1-custom <<<"$UBUNTU")"
    check "$script empty uname: nothing" "" "$(old_kernel_packages "" <<<"$UBUNTU")"
    check "$script running kernel on hold: the older kernel is still found" "linux-image-6.8.0-1009-raspi" \
        "$(old_kernel_packages 6.8.0-1013-raspi <<<"${UBUNTU_RASPI//ii  linux-image-6.8.0-1013/hi  linux-image-6.8.0-1013}")"

    # Every kernel of every sample once as the running one: none of its packages may be selected.
    for sample in "$UBUNTU" "$UBUNTU_RASPI" "$OEM" "$DEBIAN" "$RASPBERRY" "$I386"; do
        for running in $(awk '$1 == "ii" && $2 ~ /^linux-image-[0-9]/ { sub("linux-image-", "", $2); print $2 }' <<<"$sample"); do
            abi="$running"
            for flavour in generic raspi 64k oem amd64 rpi-v8 rpi-2712 686-pae; do abi="${abi%-"$flavour"}"; done
            own="$(grep -cF -- "-$abi" <<<"$sample")"
            check "$script running $running: none of its $own packages is selected" "" \
                "$(old_kernel_packages "$running" <<<"$sample" | grep -F -- "-$abi")"
        done
    done

    # The purge command. sudo, dpkg-query, apt-mark and uname are shell functions here.
    sudo() { echo "sudo $*" >> "$CALLS"; }
    dpkg-query() { printf '%s\n' "$UBUNTU"; }
    uname() { echo "$RUNNING"; }
    apt-mark() { printf '%s\n' "$MANUAL"; }

    : > "$CALLS"; RUNNING=6.8.0-155-generic; MANUAL=linux-image-generic
    purge_old_kernels >/dev/null
    check "$script purge: exactly the older kernel, apt asks first (no -y)" \
        "sudo apt-get --purge remove linux-headers-6.8.0-48-generic linux-image-6.8.0-48-generic" \
        "$(cat "$CALLS")"
    : > "$CALLS"; MANUAL=linux-image-6.8.0-48-generic
    purge_old_kernels >/dev/null
    check "$script purge: a fallback kernel marked manual stays" \
        "sudo apt-get --purge remove linux-headers-6.8.0-48-generic" "$(cat "$CALLS")"
    : > "$CALLS"; MANUAL=""; RUNNING=7.0.1-custom
    purge_old_kernels >/dev/null
    check "$script purge: nothing selected, apt-get is not called" "" "$(cat "$CALLS")"
    : > "$CALLS"; RUNNING=6.8.0-155-generic
    apt-mark() { return 1; }
    purge_old_kernels >/dev/null 2>&1
    check "$script purge: apt-mark fails, apt-get is not called" "" "$(cat "$CALLS")"
    unset -f sudo dpkg-query uname apt-mark
done

both="$(for f in old_kernel_packages purge_old_kernels; do function_of "$REPO/scripts/updateUbuntu.sh" "$f"; done)"
check "updateUbuntu.sh and updateDebian.sh have the same kernel functions" "$both" \
    "$(for f in old_kernel_packages purge_old_kernels; do function_of "$REPO/scripts/updateDebian.sh" "$f"; done)"
finish
