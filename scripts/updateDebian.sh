#!/bin/bash
# Documentation: scripts/README.md, section "updateDebian.sh".

# Prints the installed kernel packages that are older than the running kernel and have the same flavour (generic, amd64,
# rpi-v8 ...): the version numbers of two flavours do not compare, oem 6.8.0-1013 is not newer than generic 6.8.0-155.
# $1 = running kernel (uname -r), stdin = lines "<dpkg status> <package>".
# Kept: the running kernel and its headers, every newer kernel (an upgrade installs it before the reboot),
# held packages and packages without a full version in the name (linux-image-generic, linux-image-amd64). Headers that
# flavours share (linux-headers-6.8.0-48, linux-headers-*-common) are left to apt autoremove, it knows who needs them.
# Prints nothing if the running kernel is not one of the listed packages.
old_kernel_packages() {
    local running="$1" running_version="" flavour status package version entry
    local packages=()
    # Version in the name: linux-image-6.8.0-155-generic = 6.8.0-155, linux-image-6.12.57+deb13-amd64 = 6.12.57+deb13
    local name='^linux-(image|headers)-(unsigned-|extra-)?([0-9]+\.[0-9]+\.[0-9]+([+][a-z0-9.+]+|-(rpi)?[0-9][a-z0-9.]*)?)(-|$)'

    while read -r status package; do
        [[ "$status" == ?i && "$package" =~ $name ]] || continue
        version="${BASH_REMATCH[3]}"
        if [[ "$package" == "linux-image-$running" || "$package" == "linux-image-unsigned-$running" ]]; then
            running_version="$version"
        fi
        [ "$status" = ii ] && packages+=("$version $package")
    done
    [ -n "$running_version" ] || return 0
    flavour="${running#"$running_version"}" # with the dash: -generic

    for entry in "${packages[@]}"; do
        version="${entry%% *}"
        package="${entry#* }"
        [[ "$package" == *-"$version$flavour" ]] || continue
        dpkg --compare-versions "$version" lt "$running_version" && printf '%s\n' "$package"
    done
    return 0
}

# Purges the older kernels; apt-get asks first. Packages marked manual (apt-mark manual) stay as a fallback.
purge_old_kernels() {
    local manual packages
    manual="$(apt-mark showmanual)" || return 1
    mapfile -t packages < <(
        dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' 'linux-image-*' 'linux-headers-*' 2>/dev/null |
            old_kernel_packages "$(uname -r)" | grep -vxF -- "${manual:-none}"
    )
    if [ "${#packages[@]}" -eq 0 ]; then
        echo "No old kernel packages to remove, running kernel: $(uname -r)"
        return 0
    fi
    sudo apt-get --purge remove "${packages[@]}"
}

#sudo apt-get -y purge --auto-remove systemd-journal-remote
#sudo apt-get remove -y --purge 'python*'

# $@ = extra options for the apt-get commands that install packages
main() {
    sudo apt -y -f autoremove

    echo "Full Upgrade"
    sudo apt-get update
    sudo apt-get -y "$@" -f install
    sudo apt-get -y "$@" full-upgrade
    sudo apt-get -y "$@" dist-upgrade

    echo "Delete old kernel"
    dpkg --list | grep -i -E --color 'linux-image|linux-kernel' | grep '^ii'
    dpkg --list | egrep -i --color 'linux-image|linux-headers' | grep '^ii' | wc -l
    purge_old_kernels

    sudo apt -y -f autoremove --purge
    sudo apt -y -f autoremove 
    sudo apt autoclean

    sudo rm -fR -v /var/lib/apt/lists
    sudo rm -fR -v /var/lib/apt/lists /tmp/* /var/tmp/* ~/.cache

    sudo journalctl --vacuum-size=5M
    sudo service --status-all
}

# bash reads main completely before it runs the first command. So with ssh ... 'bash -s' < updateDebian.sh, where this
# file is standard input, no command can read the next lines of it as an answer (apt-get takes a blank line as yes).
# Without a terminal nobody can answer: apt-get aborts the kernel purge at the end of /dev/null, and dpkg keeps a
# changed config file instead of asking.
if [ -t 0 ]; then
    main
else
    main -o Dpkg::Options::=--force-confold </dev/null
fi
