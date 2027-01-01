#!/usr/bin/env bash
set -euo pipefail

# Also used for failed starts where only the worker reached docker run.
stop_rank() {
  local id
  id=$(docker ps -aq --filter 'name=^/hy41-serve$')
  if [[ -n $id ]]; then docker rm -f "$id"; fi
}
stop_rank
ssh -o BatchMode=yes -o ConnectTimeout=10 "${WORKER_SSH:-169.254.54.207}" \
  "set -e; $(declare -f stop_rank); stop_rank"
