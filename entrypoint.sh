#!/usr/bin/env bash
set -euo pipefail

if [[ ! ${OPENCODE_PASSWORD:-} =~ ^[A-Za-z0-9_-]{16,}$ ||
      $OPENCODE_PASSWORD == replace_this_example_password ]]; then
  echo 'Set a unique OPENCODE_SERVER_PASSWORD of at least 16 letters, digits, underscores or hyphens.' >&2
  exit 1
fi
if [[ ! ${TZ:-} =~ ^America/[A-Za-z_/-]+$ || ! -f /usr/share/zoneinfo/$TZ ]]; then
  echo 'Set CONTAINER_TZ to a valid America/... time zone.' >&2
  exit 1
fi
mkdir -p -- "$HOME/.claude" "$HOME/.config/opencode" "$HOME/.local/share/opencode"

location=$(curl -q -4fsS --noproxy '*' --max-time 15 https://ipinfo.io/json)
jq -er '"VPN exit: \(.ip) (\(.country), \(.city // "unknown"))"' <<< "$location"
if ! jq -e '(.ip | type == "string" and length > 0) and .country == "US"' <<< "$location" >/dev/null; then
  echo 'Expected US egress; OpenCode was not started.' >&2
  exit 1
fi
printf 'Workspace time: %s\n' "$(date '+%F %T %Z %z')"

exec opencode serve --hostname 0.0.0.0 --port 4096
