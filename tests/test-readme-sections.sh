#!/usr/bin/env bash
# Every 'README.md, section "NAME"' in a script names a heading that exists. Path: from the root, or next to the script.
# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
cd "$REPO" || exit 1
count=0
while IFS=: read -r file reference; do
    count=$((count + 1))
    readme="${reference%%,*}"
    section="$(sed -E 's/^.*section \\?"//; s/\\?"$//' <<<"$reference")"
    [ -f "$readme" ] || readme="$(dirname "$file")/$readme"
    check "$file: section \"$section\" exists in $readme" 1 "$(grep -cE "^#+ ${section//./\\.}\$" "$readme")"
done < <(git grep -oE '[A-Za-z/]*README\.md, section \\?"[^"\\]+\\?"' -- '*.sh' ':!tests')
check "references were found" 1 "$((count > 0))"
finish
