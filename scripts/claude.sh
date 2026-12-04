#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"

if [[ ${1:-} == --help ]]; then
  echo 'Usage: claude.sh [--dir relative-path] [--] [Claude Code arguments...]'
  exit 0
fi

directory=/workspace
if [[ ${1:-} == --dir ]]; then
  [[ -n ${2:-} ]] || { echo 'Expected a relative path after --dir.' >&2; exit 2; }
  directory=$(workspace_dir "$2")
  shift 2
fi
if [[ ${1:-} == -- ]]; then shift; fi

# The provider key configured for OpenCode must not override Claude Code's native login.
exec docker compose exec --user dev --workdir "$directory" ai-workspace \
  env -u ANTHROPIC_API_KEY -u OPENROUTER_API_KEY claude "$@"
