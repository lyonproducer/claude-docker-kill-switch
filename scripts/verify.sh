#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"

egress_probe=https://1.1.1.1/cdn-cgi/trace
inside() { docker compose exec -T ai-workspace "$@"; }

case "${*:-}" in
  --help) echo 'Usage: verify.sh [--expect-blocked]'; exit 0 ;;
  --expect-blocked)
    # Docker/exec failures are not a successful kill-switch probe.
    inside true
    status=0
    inside curl -q -4fsS --noproxy '*' --max-time 8 "$egress_probe" >/dev/null || status=$?
    case "$status" in
      7|28) echo 'PASS: direct IPv4 HTTPS blocked during the outage'; exit 0 ;;
      *) echo "FAIL: direct IPv4 probe did not prove blocking (exit $status)" >&2; exit 1 ;;
    esac ;;
  '') ;;
  *) echo 'Unexpected argument; see --help.' >&2; exit 2 ;;
esac

command -v jq >/dev/null || { echo 'Install jq on the host to run this audit.' >&2; exit 1; }
failed=0
check() {
  local description=$1
  shift
  if "$@"; then
    printf 'PASS: %s\n' "$description"
  else
    printf 'FAIL: %s\n' "$description"
    failed=1
  fi
}

vpn_healthy() {
  local id
  id=$(docker compose ps -q gluetun) && [[ -n $id ]] &&
    [[ $(docker inspect --format '{{.State.Health.Status}}' "$id") == healthy ]]
}
firewall_enabled() {
  docker compose exec -T gluetun iptables -S OUTPUT | grep -Fx -- '-P OUTPUT DROP' >/dev/null
}
ipv4_baseline() {
  inside curl -q -4fsS --noproxy '*' --max-time 8 "$egress_probe" >/dev/null
}
check 'Gluetun healthy' vpn_healthy
check 'Workspace running as dev (UID 1000)' test "$(inside id -u)" = 1000
check 'Gluetun IPv4 OUTPUT defaults to DROP' firewall_enabled

inside_location=$(inside curl -q -4fsS --noproxy '*' --max-time 15 https://ipinfo.io/json) || inside_location=
container_ip=$(jq -er '.ip | strings | select(length > 0)' <<< "$inside_location") || container_ip=
country=$(jq -r '.country // empty' <<< "$inside_location") || country=
us_egress() { [[ -n $container_ip && $country == US ]]; }
check "Workspace egress in US (${container_ip:-unknown})" us_egress

proxy=$(loopback_port 8888) || proxy=
proxy_ip=
if [[ -n $proxy ]]; then
  proxy_ip=$(curl -q -fsS --noproxy '' --proxy "http://$proxy" --max-time 15 https://ipinfo.io/json |
    jq -er '.ip | strings | select(length > 0)') || proxy_ip=
fi
matching_egress() { [[ -n $container_ip && $container_ip == "$proxy_ip" ]]; }
check 'Loopback proxy and workspace have the same exit IP' matching_egress

printf 'Host time:      %s\n' "$(date '+%F %T %Z %z')"
printf 'Workspace time: %s\n' "$(inside date '+%F %T %Z %z')"
timezone=$(inside printenv TZ) || timezone=
time_matches() {
  local offset workspace_epoch host_epoch
  [[ $timezone == America/* ]] || return 1
  offset=$(inside date '+%Z %z') && [[ $offset == "$(TZ="$timezone" date '+%Z %z')" ]] || return 1
  workspace_epoch=$(inside date '+%s') && [[ $workspace_epoch =~ ^[0-9]+$ ]] || return 1
  host_epoch=$(date '+%s') || return
  (( workspace_epoch >= host_epoch - 10 && workspace_epoch <= host_epoch + 10 ))
}
locale_matches() {
  [[ $(inside printenv LC_ALL) == en_US.UTF-8 && $(inside locale charmap) == UTF-8 ]]
}
check "Workspace clock uses configured US time zone (${timezone:-unknown})" time_matches
check 'Workspace locale is en_US.UTF-8' locale_matches

opencode_auth() {
  local address password http_status
  address=$(loopback_port 4096) || return
  password=$(inside printenv OPENCODE_PASSWORD) || return
  [[ $password =~ ^[A-Za-z0-9_-]{16,}$ ]] || return 1
  http_status=$(curl -q --noproxy '*' -sS --max-time 8 -o /dev/null -w '%{http_code}' \
    "http://$address/api/info") || return
  [[ $http_status == 401 ]] || return 1
  printf 'user = "opencode:%s"\n' "$password" |
    curl -q --config - --noproxy '*' -fsS --max-time 8 "http://$address/api/info" |
    jq -e 'type == "object"' >/dev/null
}
check 'OpenCode V2 rejects anonymous access and accepts Basic auth' opencode_auth
check 'Direct IPv4 HTTPS baseline for outage test' ipv4_baseline

echo 'NOT TESTED here: actual tunnel loss. Run the separate outage check before relying on the kill switch.'
exit "$failed"
