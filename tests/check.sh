#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

scratch=$(mktemp -d "${TMPDIR:-/tmp}/docker-ai-test.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT

if [[ ${1:-} == auth-browser ]]; then
  :
elif command -v docker >/dev/null && command -v jq >/dev/null; then
  cat > "$scratch/fixture.env" <<'EOF'
WIREGUARD_PRIVATE_KEY=fixture
WIREGUARD_ADDRESSES=192.0.2.10/32
WIREGUARD_PRESHARED_KEY=fixture
OPENCODE_SERVER_PASSWORD=placeholder-password
OPENCODE_PORT=14096
HTTP_PROXY_PORT=18888
EOF
  compose_config() {
    env -u WIREGUARD_PRIVATE_KEY -u WIREGUARD_ADDRESSES -u WIREGUARD_PRESHARED_KEY \
      -u OPENCODE_SERVER_PASSWORD -u OPENCODE_PORT -u HTTP_PROXY_PORT \
      -u VPN_SERVICE_PROVIDER -u VPN_CITY -u VPN_REGION \
      -u WIREGUARD_ENDPOINT_IP -u WIREGUARD_PUBLIC_KEY -u WIREGUARD_ENDPOINT_PORT \
      "$@" docker compose --env-file "$scratch/fixture.env" config --format json
  }
  compose_config |
    jq -e '
      (.services.gluetun.ports | length == 2 and all(.host_ip == "127.0.0.1")) and
      ([.services.gluetun.ports[].published] | sort == ["14096", "18888"]) and
      (.services."ai-workspace" | has("ports") or has("networks") | not) and
      (.services."ai-workspace".network_mode == "service:gluetun") and
      (.services."ai-workspace".depends_on.gluetun.condition == "service_healthy") and
      (.services.gluetun.environment.FIREWALL == "on") and
      (.services.gluetun.environment.VPN_SERVICE_PROVIDER == "windscribe") and
      (.services.gluetun.environment.SERVER_CITIES == "Atlanta") and
      (.services.gluetun.environment.DNS_UPSTREAM_RESOLVER_TYPE == "dot") and
      (.services."ai-workspace".environment | has("WIREGUARD_PRIVATE_KEY") | not)
    ' >/dev/null
  echo 'PASS: Compose loopback, firewall and workspace network'
  cat >> "$scratch/fixture.env" <<'EOF'
VPN_SERVICE_PROVIDER=windscribe
VPN_REGION=US Central
VPN_CITY=Atlanta
EOF
  compose_config VPN_SERVICE_PROVIDER=custom VPN_REGION= VPN_CITY= \
    WIREGUARD_ENDPOINT_IP=198.51.100.9 WIREGUARD_ENDPOINT_PORT=443 WIREGUARD_PUBLIC_KEY=fixture-peer-key |
    jq -e '.services.gluetun.environment |
      .VPN_SERVICE_PROVIDER == "custom" and .SERVER_REGIONS == "" and .SERVER_CITIES == "" and
      .WIREGUARD_ENDPOINT_IP == "198.51.100.9" and .WIREGUARD_ENDPOINT_PORT == "443" and
      .WIREGUARD_PUBLIC_KEY == "fixture-peer-key" and .WIREGUARD_PRIVATE_KEY == "fixture" and
      .FIREWALL == "on"
    ' >/dev/null
  echo 'PASS: custom WireGuard peer overrides env-file catalog filters'
else
  echo 'SKIP: Compose configuration (requires Docker and jq)'
fi

mkdir "$scratch/home" "$scratch/bin"
export HOME="$scratch/home" TZ=America/New_York OPENCODE_PASSWORD=placeholder-password
export PATH="$scratch/bin:$PATH" TRACE="$scratch/trace"

cat > "$scratch/bin/curl" <<'EOF'
#!/usr/bin/env bash
printf '{"ip":"192.0.2.10","country":"%s","city":"Test"}\n' "${MOCK_COUNTRY:-US}"
EOF
cat > "$scratch/bin/opencode" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$TRACE"
EOF
cat > "$scratch/bin/docker" <<'EOF'
#!/usr/bin/env bash
if [[ $* == 'compose port gluetun 4096' ]]; then
  echo '127.0.0.1:14096'
elif [[ $* == 'compose port gluetun 8888' ]]; then
  echo '127.0.0.1:18888'
elif [[ $* == 'compose exec -T ai-workspace printenv TZ' ]]; then
  echo 'America/Chicago'
elif [[ $* == *'printenv OPENCODE_PASSWORD' ]]; then
  echo 'placeholder-password'
elif [[ $* == 'compose exec -T ai-workspace true' ]]; then
  exit "${MOCK_EXEC_STATUS:-0}"
elif [[ $* == 'compose exec -T ai-workspace curl '* ]]; then
  exit "${MOCK_CURL_STATUS:-0}"
else
  printf '%s\n' "$@" > "$TRACE"
fi
EOF
cat > "$scratch/bin/uname" <<'EOF'
#!/usr/bin/env bash
echo Linux
EOF
cat > "$scratch/bin/google-chrome" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$@" > "$TRACE"
profile=${1#--user-data-dir=}
test "${TZ:-}" = America/Chicago
prefs="$profile/Default/Preferences"
if ! grep -Fxq '{"webrtc":{"ip_handling_policy":"disable_non_proxied_udp"}}' "$prefs"; then
  echo 'FAIL: Chrome started without the temporary WebRTC preference' > "$TRACE.error"
  exit 1
fi
EOF
chmod +x "$scratch/bin/"*

check_auth_browser() {
  local profile
  if ! env -u TZ TMPDIR="$scratch" bash scripts/auth-browser.sh; then
    cat "$TRACE.error" >&2 || true
    exit 1
  fi
  grep -Fxq -- '--proxy-server=http://127.0.0.1:18888' "$TRACE"
  grep -Fxq -- '--disable-quic' "$TRACE"
  grep -Fxq -- '--force-webrtc-ip-handling-policy=disable_non_proxied_udp' "$TRACE"
  grep -Fxq 'https://ipinfo.io/' "$TRACE"
  profile=$(sed -n 's/^--user-data-dir=//p' "$TRACE")
  test -n "$profile"
  test ! -e "$profile"
  echo 'PASS: disposable browser preferences, proxy, timezone and cleanup'
}

if [[ ${1:-} == auth-browser ]]; then
  check_auth_browser
  exit 0
fi

if MOCK_COUNTRY=VE bash entrypoint.sh > "$scratch/output" 2>&1; then
  echo 'FAIL: startup accepted non-US egress' >&2
  exit 1
fi
grep -q 'Expected US egress' "$scratch/output"
test ! -e "$TRACE"

if OPENCODE_PASSWORD=replace_this_example_password bash entrypoint.sh > "$scratch/output" 2>&1; then
  echo 'FAIL: startup accepted the public example password' >&2
  exit 1
fi
grep -q 'Set a unique OPENCODE_SERVER_PASSWORD' "$scratch/output"
test ! -e "$TRACE"

bash entrypoint.sh > "$scratch/output"
grep -q '192.0.2.10 (US, Test)' "$scratch/output"
test "$(cat "$TRACE")" = $'serve\n--hostname\n0.0.0.0\n--port\n4096'

bash scripts/attach-opencode.sh --host
test "$(cat "$TRACE")" = $'--server\nhttp://127.0.0.1:14096'
bash scripts/attach-opencode.sh
grep -Fxq '/workspace' "$TRACE"
bash scripts/attach-opencode.sh 'my project'
grep -Fxq '/workspace/my project' "$TRACE"
if bash scripts/attach-opencode.sh '../outside' > "$scratch/output" 2>&1; then
  echo 'FAIL: attachment accepted a traversal path' >&2
  exit 1
fi
grep -q 'Use a relative workspace path' "$scratch/output"
grep -Fxq '/workspace/my project' "$TRACE"

bash scripts/claude.sh --dir 'my project' -- --version
grep -Fxq '/workspace/my project' "$TRACE"
test "$(tail -7 "$TRACE")" = $'env\n-u\nANTHROPIC_API_KEY\n-u\nOPENROUTER_API_KEY\nclaude\n--version'

MOCK_CURL_STATUS=28 bash scripts/verify.sh --expect-blocked | grep -q '^PASS:'
if bash scripts/verify.sh --expect-blocked > "$scratch/output" 2>&1; then
  echo 'FAIL: outage probe accepted reachable egress' >&2
  exit 1
fi
grep -q 'did not prove blocking (exit 0)' "$scratch/output"
if MOCK_EXEC_STATUS=1 MOCK_CURL_STATUS=28 bash scripts/verify.sh --expect-blocked > "$scratch/output"; then
  echo 'FAIL: outage probe accepted a failed Docker exec' >&2
  exit 1
fi
test ! -s "$scratch/output"
printf 'PASS: startup guard, both CLI wrappers and outage classification\n'
check_auth_browser
