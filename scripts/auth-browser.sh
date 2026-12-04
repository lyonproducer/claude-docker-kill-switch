#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"

if [[ ${1:-} == --help ]]; then
  echo 'Usage: auth-browser.sh (opens a disposable Chrome profile through Gluetun)'
  exit 0
fi
if (( $# )); then echo 'Unexpected argument; see --help.' >&2; exit 2; fi

address=$(loopback_port 8888)
TZ=$(docker compose exec -T ai-workspace printenv TZ)
export TZ

browser=
case "$(uname -s)" in
  Darwin)
    for candidate in '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' \
                     '/Applications/Chromium.app/Contents/MacOS/Chromium'; do
      if [[ -x $candidate ]]; then browser=$candidate; break; fi
    done ;;
  Linux)
    for candidate in google-chrome google-chrome-stable chromium chromium-browser; do
      if browser=$(command -v "$candidate"); then break; fi
    done ;;
esac
[[ -n $browser ]] || { echo 'Chrome or Chromium not found.' >&2; exit 1; }

profile=$(mktemp -d "${TMPDIR:-/tmp}/ai-vpn-chrome.XXXXXXXX")
trap 'rm -rf -- "$profile"' EXIT
mkdir -- "$profile/Default"
printf '%s\n' '{"webrtc":{"ip_handling_policy":"disable_non_proxied_udp"}}' > "$profile/Default/Preferences"
"$browser" --user-data-dir="$profile" --proxy-server="http://$address" \
  --lang=en-US --no-first-run --disable-quic \
  --force-webrtc-ip-handling-policy=disable_non_proxied_udp \
  https://ipinfo.io/ >/dev/null 2>&1
