#!/usr/bin/env bash
# scripts/updateUbuntu.sh and scripts/updateDebian.sh as a whole: started with ssh ... 'bash -s' < script, where the
# script itself is standard input, and from a terminal. They also delete files without sudo (rm and find in ~), so
# they run with an empty temporary HOME and a PATH that holds only stubs and the four tools linked below.
# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
script_command="$(command -v script)" || { echo "FAIL - the command script is missing (package bsdutils)"; exit 1; }
dpkg_command="$(command -v dpkg)"
for tool in bash grep egrep wc; do ln -s "$(command -v "$tool")" "$STUBS/$tool"; done
mkdir "$WORK/home"

# sudo answers like the real commands: apt-get --purge remove takes a blank line as yes and aborts at the end of the
# input; dpkg asks about a changed config file until it gets a valid answer and fails at the end of the input.
# shellcheck disable=SC2016
stub sudo 'case "$*" in
    *--force-confold*) ;;
    "apt-get -y "*)
        while read -r answer; do case "$answer" in "" | [YINOyino]) exit 0 ;; esac; done
        echo "NOT CONFIGURED" >> "$CALLS"; exit 1 ;;
    "apt-get --purge remove "*)
        read -r answer || { echo Abort.; exit 1; }
        case "$answer" in "" | [Yy]*) echo PURGED >> "$CALLS" ;; *) echo Abort.; exit 1 ;; esac ;;
esac'
stub uname 'echo 6.8.0-155-generic'
stub apt-mark
stub dpkg-query 'printf "ii  %s\n" linux-image-6.8.0-48-generic linux-image-6.8.0-155-generic'
stub dpkg "[ \"\$1\" = --compare-versions ] && exec '$dpkg_command' \"\$@\"
echo 'ii  linux-image-6.8.0-155-generic'"
stub rm
stub find

isolated() { : > "$CALLS"; env -i HOME="$WORK/home" PATH="$STUBS" CALLS="$CALLS" SHELL="$STUBS/bash" "$@" 2>&1; }
from_stdin() { isolated bash -s < "$1"; }
# $2 = answer to the kernel purge; the three blank lines before it answer the config file questions
from_terminal() { printf '%s\n' "" "" "" "$2" | isolated "$script_command" -qec "bash '$1'" /dev/null; }
steps() { grep -E '^(sudo|rm|find) ' "$CALLS" | sed 's/ -o Dpkg::Options::=--force-confold//'; }

for name in updateUbuntu.sh updateDebian.sh; do
    file="$REPO/scripts/$name"

    from_terminal "$file" n >/dev/null
    all_steps="$(steps)"
    check "$name in a terminal, answer n: asked, no kernel is purged" "1 0" \
        "$(grep -c '^sudo apt-get --purge remove linux-image-6.8.0-48-generic$' "$CALLS") $(grep -c PURGED "$CALLS")"
    lacks "$name in a terminal: dpkg may ask about config files" "$(cat "$CALLS")" "force-conf"
    from_terminal "$file" y >/dev/null
    check "$name in a terminal, answer y: the old kernel is purged" 1 "$(grep -c PURGED "$CALLS")"

    out="$(from_stdin "$file")"
    check "$name as standard input: no kernel is purged without an answer" 0 "$(grep -c PURGED "$CALLS")"
    contains "$name as standard input: apt-get aborts the purge" "$out" "Abort."
    check "$name as standard input: no step is read as an answer, all steps run" "$all_steps" "$(steps)"
    lacks "$name as standard input: the upgrade finishes although a config file has changed" "$(cat "$CALLS")" "NOT CONFIGURED"
done
finish
