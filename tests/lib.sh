#!/usr/bin/env bash
# Shared helpers for tests/test-*.sh. No test runs a real system command: sudo, ssh, kubectl, parted ... are
# stubs in a temporary directory that only write their arguments to $CALLS.
# shellcheck disable=SC2034  # REPO and FAILED are used by the test files
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
STUBS="$WORK/bin"
CALLS="$WORK/calls"
FAILED=0
mkdir "$STUBS"
: > "$CALLS"
export CALLS

# stub NAME [BODY]: puts a command NAME first in PATH; it logs "NAME args" and then runs BODY
stub() {
    printf '#!/usr/bin/env bash\necho "%s $*" >> "$CALLS"\n%s\n' "$1" "${2:-}" > "$STUBS/$1"
    chmod +x "$STUBS/$1"
    PATH="$STUBS:${PATH#"$STUBS:"}"
    hash -r
    [ "$(command -v "$1")" = "$STUBS/$1" ] || { echo "stub $1 is not active, stop"; exit 2; }
}

# check NAME EXPECTED ACTUAL
check() {
    if [ "$2" == "$3" ]; then
        echo "ok   - $1"
    else
        echo "FAIL - $1"
        diff <(printf '%s\n' "$2") <(printf '%s\n' "$3") | sed 's/^/       /'
        FAILED=1
    fi
}

# contains NAME TEXT PART / lacks NAME TEXT PART
contains() { if [[ "$2" == *"$3"* ]]; then echo "ok   - $1"; else echo "FAIL - $1 (missing: $3)"; FAILED=1; fi; }
lacks() { if [[ "$2" != *"$3"* ]]; then echo "ok   - $1"; else echo "FAIL - $1 (found: $3)"; FAILED=1; fi; }

finish() { exit "$FAILED"; }
