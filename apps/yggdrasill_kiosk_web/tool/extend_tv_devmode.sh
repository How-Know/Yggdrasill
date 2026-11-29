#!/usr/bin/env bash
set -euo pipefail

# The caller supplies the Windows user's local log directory as a WSL path.
if (( $# != 1 )) || [[ -z $1 ]]; then
  printf 'Usage: %s <log-directory>\n' "$0" >&2
  exit 2
fi
log_dir=$1
export PATH=/opt/node-v16.20.2-linux-x64/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

mkdir -p -- "$log_dir"
exec >>"$log_dir/extend.log" 2>&1

printf 'start=%s device=stanbyme\n' "$(date --iso-8601=seconds)"
result=0
timeout --kill-after=5s 45s ares-launch -d stanbyme com.palmdts.devmode -p '{"extend":true}' || result=$?
printf 'end=%s exit_code=%d\n' "$(date --iso-8601=seconds)" "$result"
exit "$result"
