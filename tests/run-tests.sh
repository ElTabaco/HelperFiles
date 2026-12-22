#!/usr/bin/env bash
# Runs bash -n on every tracked shell script and then all tests/test-*.sh. No arguments, no variables, no root.
# Needs bash, git, tar, dpkg (version comparison) and script (bsdutils, a terminal for the update scripts). No real system command is run, see lib.sh.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1

rc=0
while read -r file; do
    bash -n "$file" || rc=1
done < <(git ls-files '*.sh')
[ "$rc" -eq 0 ] && echo "ok   - bash -n on every tracked .sh file"

for t in tests/test-*.sh; do
    echo "== $t"
    bash "$t" || rc=1
done
if [ "$rc" -eq 0 ]; then echo "ALL PASSED"; else echo "FAILED"; fi
exit "$rc"
