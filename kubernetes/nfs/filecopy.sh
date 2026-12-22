#!/bin/bash
# Installs the systemd units and scripts of resources/ on this host. Run it in kubernetes/nfs.
# backup.sh has no built-in directories: without its settings file the monthly backup would fail after the copy.
for VAR in SOURCE_DIR BACKUP_DIR; do
    if ! grep -q "^$VAR=." /etc/default/backup; then
        echo "ERROR: $VAR is missing in /etc/default/backup, nothing copied. See README.md, section \"Install or update\"." >&2
        exit 1
    fi
done
sudo cp -r -v resources/etc/systemd/system/* /etc/systemd/system/
sudo cp -r -v resources/usr/local/bin/* /usr/local/bin/
