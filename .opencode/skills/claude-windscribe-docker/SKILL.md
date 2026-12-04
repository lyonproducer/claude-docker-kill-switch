---
name: claude-windscribe-docker
description: "Trigger: docker ai vpn, windscribe docker, gluetun claude, opencode docker, isolated browser. Replicate, verify, and troubleshoot the Docker workspace."
license: "UNLICENSED"
metadata:
  author: "Project maintainers"
  version: "1.0"
---

# Claude Code + OpenCode behind Windscribe (Gluetun)

## Activation Contract

Use for setup, operation, and troubleshooting of the Claude Code and OpenCode stack. For a shareable copy, use the separate sharing skill.

## Hard Rules

- `gluetun` (container `ai-vpn`): Windscribe WireGuard tunnel, firewall `on`, DNS over TLS, HTTP proxy, ports published only on `127.0.0.1`.
- `ai-workspace` (container `ai-workspace`): Node 22, official `claude` CLI and OpenCode V2 server, non-root user `dev` (UID 1000), shared network namespace via `network_mode: service:gluetun`.
- Host wrappers: `scripts/claude.sh` (official Claude Code TUI in the container), `scripts/attach-opencode.sh` (OpenCode TUI in the container for `/workspace` paths, `--host` for the native client), `scripts/auth-browser.sh` (isolated Chrome through the HTTP proxy), `scripts/verify.sh` (audit).

Keep the two tools separate: Claude Code uses its native OAuth login; OpenCode runs on API credentials from the provider. Never move Claude subscription tokens into OpenCode.

## Decision Gates

- If the host browser is requested, use `scripts/auth-browser.sh`. Keep `disable_non_proxied_udp` scoped to the disposable profile. No WebRTC address in a test means the route was not measured.
- The host browser's HTTP proxy is not the containers' kill switch. Never claim that a proxy IP check proves WebRTC, DNS, or IPv6 isolation.

### Prerequisites

1. Docker Desktop on macOS: disable **Settings → Resources → Network → "Use kernel networking for UDP"** (`KernelForUDP`) and restart Docker Desktop. It is documented as possibly incompatible with VPN software and it silently breaks container UDP: TCP works, WireGuard receives zero packets forever. Verify with `docker run --rm busybox nslookup github.com 1.1.1.1`.
2. Windscribe WireGuard profile from https://windscribe.com/getconfig/wireguard (paid account). Copy `PrivateKey`, IPv4 `Address` (with `/32`), `PresharedKey`, `PublicKey` from `[Peer]`, and the `Endpoint` port.
3. Pass the skill's language contract: technical artifacts in English; user-facing messages in the user's language.

## Execution Steps

1. `.env` from `.env.example` with `umask 077`; fill the three WireGuard values, `PROJECTS_DIR`, and a unique `OPENCODE_SERVER_PASSWORD` (16+ chars, `openssl rand -hex 24`). Never print or echo the file.
2. Match the profile: `WIREGUARD_ENDPOINT_PORT` equals the profile port; `CONTAINER_TZ` matches the city.
3. Catalog mode (default): `VPN_SERVICE_PROVIDER=windscribe`, `VPN_REGION` for the city, `VPN_CITY`. Atlanta is `"US Central"` in the current Gluetun catalog, not `US East`.
4. Exact-peer mode (when the catalog fails): export **per terminal** `VPN_SERVICE_PROVIDER=custom VPN_REGION= VPN_CITY= WIREGUARD_ENDPOINT_IP=<numeric IPv4> WIREGUARD_ENDPOINT_PORT=<profile port> WIREGUARD_PUBLIC_KEY=<[Peer] PublicKey>`. Gluetun requires a numeric IP and blank catalog filters in custom mode.
5. `docker compose config --quiet && docker compose up -d --build`, then `./scripts/verify.sh` until every check passes.

### Verification

- `./scripts/verify.sh`: healthy VPN, US egress, loopback proxy with the **same** exit IP, US time zone clock, `en_US.UTF-8`, firewall `OUTPUT DROP`, OpenCode rejects anonymous and accepts Basic auth (`opencode:<password>`).
- OpenCode executes in Docker (proves code runs in the container, not on the host): authenticate with Basic auth, create a session via `POST /api/session`, send `POST /api/session/{id}/shell` with `{"command":"pwd; uname -s; id -un"}` and confirm `/workspace`, `Linux`, `dev`.
- Kill switch: pass the normal audit, insert `iptables -I OUTPUT 1 -p udp --dport <wg-port> -m comment --comment ai-vpn-outage-probe -j DROP` inside gluetun, run `./scripts/verify.sh --expect-blocked`, remove the rule, confirm recovery with the normal audit. Stopping gluetun is **not** kill-switch proof (the namespace disappears).

### Known pitfalls

- Invisible Unicode (U+2028) in exported env values: retype `export WIREGUARD_ENDPOINT_PORT=443` by hand; symptoms are `strconv.ParseUint`.
- Windscribe regenerates configs: private key, address and preshared key must all come from the **same** profile. A mismatched pair silently drops handshakes.
- OpenCode V2: fixed Basic username `opencode`, `OPENCODE_PASSWORD` (legacy `OPENCODE_SERVER_PASSWORD` accepted), `/api/info` for readiness. The native client validates positional paths on the host, so use the in-container TUI for `/workspace` subpaths; `--host` connects the native TUI.
- `claude.sh` unsets API-key variables so Claude Code keeps its native login.
- Mount only a dedicated project directory; never the home directory or the Docker socket.

## Output Contract

Report each observed check and any gap. Keep secrets, real IP addresses, and raw logs out of shareable output.

A VPN exit IP, US time zone and locale do not change where a user is physically located and do not create eligibility. Check the provider's supported-regions policy; Venezuela is not listed by Anthropic as of 2026-12. Do not promise account safety.

## References

- [Spanish walkthrough](../../../GUIA.md) and [README](../../../README.md)
- [Sharing skill](../claude-windscribe-docker-share/SKILL.md)
