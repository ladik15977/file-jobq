#!/usr/bin/env bash
set -euo pipefail

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=../lib/jobq.sh
source "$repo_root/lib/jobq.sh"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

pass=0
fail=0

check_eq() {
  local name=$1
  local expected=$2
  local actual=$3
  if [[ $expected == "$actual" ]]; then
    printf 'ok %s\n' "$name"
    pass=$((pass + 1))
  else
    printf 'not ok %s: expected %q got %q\n' "$name" "$expected" "$actual"
    fail=$((fail + 1))
  fi
}

check_status() {
  local name=$1
  local expected=$2
  shift 2
  set +e
  "$@" >/dev/null 2>&1
  local rc=$?
  set -e
  check_eq "$name" "$expected" "$rc"
}

home=$tmp/jobq
jobq_init "$home"

for state in queue claimed done failed; do
  check_eq "dir $state" 1 "$([[ -d "$home/$state" ]] && printf 1 || printf 0)"
done

id1=$(jobq_enqueue "$home" dns.sync 'zone=example.org')
check_eq 'enqueue id prefix' j "${id1%%-*}"
check_eq 'queue name' dns.sync "$(jobq_field "$home/queue/$id1.job" name)"
check_eq 'queue list' "$id1" "$(jobq_list "$home" queue | awk '{print $1}')"

claimed=$(jobq_claim "$home" worker-a)
check_eq 'claim id' "$id1" "$claimed"
check_eq 'queue empty' '' "$(jobq_list "$home" queue)"
check_eq 'claimed worker' worker-a "$(jobq_field "$home/claimed/$id1.claim" worker)"

jobq_done "$home" "$id1"
check_eq 'done list' "$id1" "$(jobq_list "$home" done | awk '{print $1}')"

id2=$(jobq_enqueue "$home" dns.verify 'zone=example.net')
jobq_claim "$home" worker-b >/dev/null
jobq_fail "$home" "$id2"
check_eq 'failed list' "$id2" "$(jobq_list "$home" failed | awk '{print $1}')"

check_status 'reject bad id' 1 jobq_done "$home" ../x
check_status 'reject missing claim' 1 jobq_done "$home" "$id2"
check_status 'bad payload' 2 jobq_enqueue "$home" dns.sync $'line1\nline2'

if ((fail > 0)); then
  printf '%d passed, %d failed\n' "$pass" "$fail" >&2
  exit 1
fi
printf '%d passed\n' "$pass"
