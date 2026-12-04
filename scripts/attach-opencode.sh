#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"

if [[ ${1:-} == --help || $# -gt 1 ]]; then
  echo 'Usage: attach-opencode.sh [relative-path | --host]'
  [[ ${1:-} == --help ]]
  exit
fi

if [[ ${1:-} == --host ]]; then
  command -v opencode >/dev/null || { echo 'Install the OpenCode V2 host CLI first.' >&2; exit 1; }
  address=$(loopback_port 4096)
  OPENCODE_PASSWORD=$(docker compose exec -T ai-workspace printenv OPENCODE_PASSWORD)
  export OPENCODE_PASSWORD
  export NO_PROXY="127.0.0.1${NO_PROXY:+,$NO_PROXY}" no_proxy="127.0.0.1${no_proxy:+,$no_proxy}"
  exec opencode --server "http://$address"
fi

# V2 validates positional paths on the client. Choose container-only paths from inside Docker.
directory=$(workspace_dir "${1:-}")
exec docker compose exec --user dev --workdir "$directory" ai-workspace \
  opencode --server http://127.0.0.1:4096
