#!/usr/bin/env bash
# scripts/update_script.sh: runs an update script on a remote machine. ssh is a stub.
# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
script="$REPO/scripts/update_script.sh"

# The stub runs the remote command locally in $REMOTE_HOME, like sshd does in the home of the remote user.
# shellcheck disable=SC2016
stub ssh 'cd "$REMOTE_HOME" && if [ $# -gt 4 ]; then exec bash -c "${*:5}"; else exec bash; fi'
export REMOTE_HOME="$WORK/remote home"
mkdir "$REMOTE_HOME"
run() { env -u REMOTE_USER -u REMOTE_HOST -u REMOTE_SCRIPT_PATH -u SSH_KEY_PATH HOME=/home/example "$@" bash "$script" 2>&1; }

out="$(run)"; rc=$?
check "no REMOTE_HOST / REMOTE_USER: stops" 1 "$((rc != 0))"
contains "no REMOTE_HOST / REMOTE_USER: names the variable" "$out" "REMOTE_USER not set"
check "no REMOTE_HOST / REMOTE_USER: ssh is not called" "" "$(cat "$CALLS")"
contains "no REMOTE_HOST: names the variable" "$(run REMOTE_USER=user)" "REMOTE_HOST not set"

printf 'echo "remote script ran"\n' > "$REMOTE_HOME/updateDebian.sh"
out="$(run REMOTE_USER=user REMOTE_HOST=192.0.2.10)"; rc=$?
check "default path: exit code 0" 0 "$rc"
contains "default path: the remote script runs" "$out" "remote script ran"
contains "default path: reports success" "$out" "completed successfully"
contains "default path: key, terminal for sudo, user and host" "$(cat "$CALLS")" \
    "ssh -t -i /home/example/.ssh/id_rsa user@192.0.2.10 "

printf 'echo "other script ran"\n' > "$REMOTE_HOME/my update.sh"
contains "own path with a blank" "$(run REMOTE_USER=user REMOTE_HOST=192.0.2.10 REMOTE_SCRIPT_PATH='my update.sh')" \
    "other script ran"

printf 'exit 7\n' > "$REMOTE_HOME/updateDebian.sh"
out="$(run REMOTE_USER=user REMOTE_HOST=192.0.2.10)"; rc=$?
check "remote script fails: exit code is passed on" 7 "$rc"
lacks "remote script fails: no success message" "$out" "completed successfully"
finish
