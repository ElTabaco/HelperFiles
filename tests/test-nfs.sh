#!/usr/bin/env bash
# kubernetes/nfs: backup.sh runs for real in a temporary directory; ntfs.sh and filecopy.sh run with stubs only.
# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
nfs="$REPO/kubernetes/nfs"
unset SOURCE_DIR BACKUP_DIR LOG_FILE KEEP EXCLUDES NTFS_DEVICE NFS_SHARE_NAME

# --- backup.sh
backup="$nfs/resources/usr/local/bin/backup.sh"
src="$WORK/share" dst="$WORK/backup"
today="$(date +%Y-%m-%d)"
mkdir -p "$src/app-a/data" "$src/teddycloud/library" "$src/observer/prometheus" "$dst/app-a"
echo a > "$src/app-a/data/file"; echo b > "$src/teddycloud/library/big"; echo c > "$src/observer/prometheus/tsdb"
for d in 01 02 03 04 05 06 07; do echo old > "$dst/app-a/app-a-2020-01-$d.tar.gz"; done
run() { env LOG_FILE="$WORK/log" "$@" bash "$backup" 2>&1; }

for missing in SOURCE_DIR BACKUP_DIR; do
    : > "$WORK/log"
    out="$(env SOURCE_DIR="$src" BACKUP_DIR="$dst" LOG_FILE="$WORK/log" "$missing=" bash "$backup" 2>&1)"; rc=$?
    check "backup.sh without $missing: exit code 1" 1 "$rc"
    contains "backup.sh without $missing: error names the variable and the file" "$out" "$missing is not set, see /etc/default/backup"
    contains "backup.sh without $missing: also in the log" "$(cat "$WORK/log")" "$missing is not set"
    check "backup.sh without $missing: nothing written" 7 "$(find "$dst" -type f | grep -c .)"
done
run SOURCE_DIR="$src" BACKUP_DIR="$dst" >/dev/null; rc=$?
check "backup.sh: exit code 0" 0 "$rc"
check "backup.sh: archive content" "$(printf '%s\n' app-a/ app-a/data/ app-a/data/file)" "$(tar -tzf "$dst/app-a/app-a-$today.tar.gz")"
check "backup.sh: default excludes are unchanged" "$(printf '%s\n' observer/ observer/prometheus/ teddycloud/ teddycloud/library/)" \
    "$(for a in observer teddycloud; do tar -tzf "$dst/$a/$a-$today.tar.gz"; done)"
check "backup.sh: default keeps the newest 6" \
    "$(printf 'app-a-2020-01-%s.tar.gz\n' 03 04 05 06 07; echo "app-a-$today.tar.gz")" "$(ls "$dst/app-a")"
contains "backup.service reads the settings file" "$(cat "$nfs/resources/etc/systemd/system/backup.service")" \
    "EnvironmentFile=-/etc/default/backup"

# --- filecopy.sh: a copy that looks for the settings file in $WORK
stub sudo
sed "s|/etc/default/backup|$WORK/default-backup|g" "$nfs/filecopy.sh" > "$WORK/filecopy.sh"
copy() { : > "$CALLS"; (cd "$nfs" && bash "$WORK/filecopy.sh" 2>&1); }
out="$(copy)"; rc=$?
check "filecopy.sh without settings file: exit code 1, nothing copied" "1 " "$rc $(cat "$CALLS")"
contains "filecopy.sh without settings file: names the file" "$out" "$WORK/default-backup"
printf 'SOURCE_DIR=/srv/nfs/example/apps\n' > "$WORK/default-backup"
out="$(copy)"; rc=$?
check "filecopy.sh, BACKUP_DIR missing in the file: exit code 1, nothing copied" "1 " "$rc $(cat "$CALLS")"
contains "filecopy.sh, BACKUP_DIR missing in the file: names the variable" "$out" "BACKUP_DIR"
printf 'BACKUP_DIR=/srv/backup/example\n' >> "$WORK/default-backup"
copy >/dev/null; rc=$?
check "filecopy.sh with settings file: copies units and scripts" "0 2" "$rc $(grep -c '^sudo cp -r -v resources/' "$CALLS")"

# --- ntfs.sh (formats a disk): only with stubs
for c in lsblk findmnt ls; do stub "$c"; done
[ "$(command -v sudo)" = "$STUBS/sudo" ] || exit 2
ntfs() { : > "$CALLS"; env "$@" bash "$nfs/ntfs.sh" 2>&1; }
out="$(ntfs NFS_SHARE_NAME=example)"; rc=$?
check "ntfs.sh without NTFS_DEVICE: stops before any command" "1 " "$((rc != 0)) $(cat "$CALLS")"
contains "ntfs.sh without NTFS_DEVICE: names the variable" "$out" "NTFS_DEVICE not set"
out="$(ntfs NTFS_DEVICE=/dev/sdx1)"; rc=$?
check "ntfs.sh without NFS_SHARE_NAME: stops before any command" "1 " "$((rc != 0)) $(cat "$CALLS")"
contains "ntfs.sh without NFS_SHARE_NAME: names the variable" "$out" "NFS_SHARE_NAME not set"
ntfs NTFS_DEVICE=/dev/sdx1 NFS_SHARE_NAME=example >/dev/null
check "ntfs.sh: formats and mounts the same device" "$(printf '%s\n' 'sudo mkfs.ntfs -f /dev/sdx1' 'sudo mount -t ntfs3 /dev/sdx1 /srv/nfs4')" \
    "$(grep -E '^sudo (mkfs|mount)' "$CALLS")"
check "ntfs.sh: share directories" "$(printf 'sudo mkdir /srv/nfs4%s\n' '' /public /example)" \
    "$(grep '^sudo mkdir' "$CALLS")"
finish
