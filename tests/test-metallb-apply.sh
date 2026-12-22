#!/usr/bin/env bash
# kubernetes/metallb/apply.sh: IP range handling. kubectl is a stub that keeps the applied IP pool.
# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
dir="$REPO/kubernetes/metallb"
pool="$dir/manifests/ipaddresspool.yaml"
export APPLIED="$WORK/pool.yaml"

# shellcheck disable=SC2016
stub kubectl 'case "$1 $2" in
    "kustomize "*) for _ in 1 2 3 4; do echo "            memory: 96Mi"; done ;;
    "get namespace") exit 1 ;;
    "apply -f") grep -q "kind: IPAddressPool" "$3" && cp "$3" "$APPLIED" ;;
esac
exit 0'
apply() {
    : > "$CALLS"; rm -f "$APPLIED"
    env -u METALLB_IP_START -u METALLB_IP_END "${@:2}" bash "$dir/apply.sh" $1 2>&1
}
range_of() { sed -nE 's/^ *- ([0-9.]+-[0-9.]+)$/\1/p' "$1"; }

lacks "apply.sh: the range of the pool manifest is not repeated in the script" "$(cat "$dir/apply.sh")" "$(range_of "$pool")"

out="$(apply "")"; rc=$?
check "no range: exit code 1" 1 "$rc"
contains "no range: names the variables" "$out" "METALLB_IP_START and METALLB_IP_END"
contains "no range: shows the range of the pool manifest" "$out" "$(range_of "$pool")"
check "no range: the cluster is not touched" "" "$(cat "$CALLS")"
apply "192.0.2.10" >/dev/null; rc=$?
check "only the first address: exit code 1, nothing applied" "1 " "$rc $(cat "$CALLS")"

apply "192.0.2.10 192.0.2.20" >/dev/null; rc=$?
check "arguments: exit code 0" 0 "$rc"
check "arguments: applied range" "192.0.2.10-192.0.2.20" "$(range_of "$APPLIED")"
check "arguments: only the range line of the pool changes" "$(grep -vF "$(range_of "$pool")" "$pool")" \
    "$(grep -vF "192.0.2.10-192.0.2.20" "$APPLIED")"
apply "" METALLB_IP_START=192.0.2.30 METALLB_IP_END=192.0.2.40 >/dev/null
check "variables: applied range" "192.0.2.30-192.0.2.40" "$(range_of "$APPLIED")"

live="$(range_of "$pool")"
apply "${live%-*} ${live#*-}" >/dev/null
check "range of the pool manifest: applied pool is identical to the manifest" "$(cat "$pool")" "$(cat "$APPLIED")"

# A pool manifest without a START-END line (for example a CIDR) must stop the script, not be applied unchanged.
cp -r "$dir" "$WORK/metallb"
sed -i -E 's|- [0-9.]+-[0-9.]+$|- 192.0.2.0/28|' "$WORK/metallb/manifests/ipaddresspool.yaml"
dir="$WORK/metallb"
apply "192.0.2.10 192.0.2.20" >/dev/null; rc=$?
check "pool manifest without a range line: exit code 1, nothing applied" "1 0" "$rc $(grep -c 'kubectl apply' "$CALLS")"
finish
