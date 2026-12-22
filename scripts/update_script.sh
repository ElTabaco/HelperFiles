#!/bin/bash
# Runs an update script that is already on a remote machine, over SSH.
# Usage: REMOTE_USER=<user> REMOTE_HOST=<host> ./scripts/update_script.sh
# All variables: scripts/README.md, section "update_script.sh".
set -euo pipefail

: "${REMOTE_USER:?REMOTE_USER not set, use the login name on the remote machine}"
: "${REMOTE_HOST:?REMOTE_HOST not set, use the IP address or host name of the remote machine}"
# Relative paths start in the home directory of REMOTE_USER
REMOTE_SCRIPT_PATH="${REMOTE_SCRIPT_PATH:-updateDebian.sh}"
SSH_KEY_PATH="${SSH_KEY_PATH:-$HOME/.ssh/id_rsa}"

# The path is put into the command here, the remote shell does not know this variable. The command is an
# argument and not standard input, so -t gets a terminal and sudo and apt can ask on the remote machine.
printf -v REMOTE_COMMAND 'bash %q' "$REMOTE_SCRIPT_PATH"

echo "System update start: ${REMOTE_HOST}"
ssh -t -i "$SSH_KEY_PATH" "${REMOTE_USER}@${REMOTE_HOST}" "$REMOTE_COMMAND"
echo "System update completed successfully."
