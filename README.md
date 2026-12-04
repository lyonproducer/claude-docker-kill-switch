# Claude Code and OpenCode in Docker

Claude Code uses its official CLI and native sign-in. OpenCode is a separate V2 server: its model requests and agent commands run inside Docker. Both share Gluetun's Windscribe WireGuard network. The Mac is just a terminal or web client.

[Spanish setup and sharing guide](GUIA.md)

**Scope:** a VPN exit IP, time zone and language do not prove where a user is located or make access compliant. Venezuela is not listed in [Anthropic's Supported Regions Policy](https://www.anthropic.com/supported-countries). That policy also covers the API and authorized resellers. This stack does not guarantee access, prevent account action or verify that a host browser has no leaks.

## Start

1. Use a local Docker Engine 28+ (or Docker Desktop), Docker Compose v2+, Bash, curl and jq. Native host CLI use requires [OpenCode V2](https://opencode.ai/docs/), preferably the same version as the image. On macOS Docker Desktop, first turn off **Settings → Resources → Network → "Use kernel networking for UDP"**: Docker documents it as possibly incompatible with VPN software, and it breaks UDP inside containers, which WireGuard needs (symptom: TCP works, every WireGuard handshake receives zero packets).
2. Generate a [Windscribe WireGuard profile](https://windscribe.com/getconfig/wireguard). Open it locally; don't paste it into chat.
3. Copy the template and edit `.env`:

   ```bash
   (umask 077; cp -n .env.example .env)
   chmod 600 .env
   openssl rand -hex 24
   ```

   Set `WIREGUARD_PRIVATE_KEY`, `WIREGUARD_ADDRESSES` and `WIREGUARD_PRESHARED_KEY` from `PrivateKey`, `Address` and `PresharedKey`. Match the port, city and time zone to the selected profile. Put the generated password in `OPENCODE_SERVER_PASSWORD`. Use `PROJECTS_DIR` for a dedicated project directory; everything mounted there is writable by the agents. Create the directory before starting (`mkdir -p workspace` for the default). On Linux, grant UID 1000 read/write access to that directory only if needed. Do not mount your entire home, Docker socket or credential directories.

4. Check the config without printing interpolated secrets, build and start, then verify:

   ```bash
   docker compose config --quiet
   docker compose up -d --build
   ./scripts/verify.sh
   ```

   If OpenCode is still starting, check `docker compose logs --tail=40 ai-workspace` and run the audit after it starts. Image builds use the host's Docker network, not Gluetun.

## Use the workspace

| Goal | Command |
|---|---|
| Claude Code in Docker | `./scripts/claude.sh` |
| Claude Code in a mounted project | `./scripts/claude.sh --dir my-project` |
| OpenCode TUI in Docker, using the running server | `./scripts/attach-opencode.sh my-project` (omit the path for `/workspace`) |
| Native OpenCode V2 TUI on the host | `./scripts/attach-opencode.sh --host` |
| Browser or desktop connection | Use the OpenCode V2 pairing link below |

```bash
docker compose exec -T ai-workspace opencode api \
  --server http://127.0.0.1:4096 POST /api/pair
```

Open `http://127.0.0.1:4096/auth/connect/<code>` using the one-time `code` returned above. Use your configured host port in the browser or desktop URL; the container-side command always uses port `4096`. Don't share the code or use `--remote`. V2 no longer uses `opencode attach --dir`: the native client validates positional paths on the host, so the wrapper opens the TUI inside Docker for container-only paths. To verify where tools run, open a session and ask OpenCode to run `pwd; uname -s; id -un`. For `my-project` expect `/workspace/my-project`, `Linux` and `dev`.

Use official Claude Code sign-in only where eligible. Do not import Claude subscription tokens into OpenCode. Use separate API credentials from a provider that supports your location. The two tools share the same OS user and persistent home; this is not a credential isolation boundary between them. Use trusted OpenCode projects and plugins only.

To open a disposable Chrome profile through the **HTTP** proxy, run `./scripts/auth-browser.sh`, then check the first tab before any eligible login. The script sets `webrtc.ip_handling_policy` to `disable_non_proxied_udp` in that profile without disabling WebRTC or changing your regular Chrome profile. The host browser is not inside the kill switch: an HTTP IP check alone does not prove that WebRTC, DNS, IPv6 or all browser traffic are isolated. Close it after use. The configured time zone applies to processes inside the workspace; the browser may use a different time zone.

## Check the kill switch

`verify.sh` checks the default IPv4 firewall policy and normal egress. Stopping Gluetun is not enough to prove its firewall blocked traffic: Docker can tear down networking too. To test loss of the WireGuard connection while keeping Gluetun and the workspace running, use a new idle stack without provider credentials or active requests. Start with a passing normal audit. This test briefly drops outbound UDP to the configured WireGuard port; the direct HTTPS probe uses TCP, so the temporary rule does not itself block that probe.

```bash
bash <<'BASH'
set -e
port=$(docker compose exec -T gluetun printenv WIREGUARD_ENDPOINT_PORT)
[[ $port =~ ^[0-9]{1,5}$ ]]
rule=(-p udp --dport "$port" -m comment --comment ai-vpn-outage-probe -j DROP)
firewall() { docker compose exec -T gluetun iptables "$@"; }
firewall -I OUTPUT 1 "${rule[@]}"
trap 'if ! firewall -D OUTPUT "${rule[@]}"; then echo "Could not restore the temporary rule; inspect Gluetun before use." >&2; exit 1; fi' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
./scripts/verify.sh --expect-blocked
firewall -C OUTPUT "${rule[@]}"
BASH
./scripts/verify.sh
```

If the rule was lost during a Gluetun restart, the final `-C` check fails; do not count that run as proof. Rerun the regular audit after the tunnel recovers. A passing outage probe shows that this direct IPv4 HTTPS request by IP was blocked in that scenario. It is not a guarantee across IPv6, DNS, other software, or every possible failure mode. The probe deliberately targets Cloudflare (`1.1.1.1`), not an AI provider.

## Troubleshoot

- **Gluetun unhealthy:** inspect `docker compose logs --tail=50 gluetun` locally. Check your Windscribe plan, city/region and the UDP endpoint port. Don't share keys, raw configuration or unsanitized logs.
- **WireGuard nunca responde (0 paquetes recibidos):** WireGuard es solo UDP. Comprobá el UDP saliente de Docker con `docker run --rm busybox nslookup github.com 1.1.1.1`; si falla mientras el TCP funciona, el host está bloqueando el UDP de Docker. En Docker Desktop para macOS, desactivá **Settings → Resources → Network → "Use kernel networking for UDP"** (Docker la documenta como posiblemente incompatible con VPN) y reiniciá Docker Desktop. Recién después revisá la app de VPN del Mac o el firewall del sistema.
- **Try the exact WireGuard peer:** if Gluetun's Windscribe catalog is not connecting, use the peer in your downloaded `.conf` instead of a city filter. Run `dig +short A <endpoint-host>` on the host; Gluetun custom mode requires a numeric endpoint, not a hostname. Copy the IPv4 and the `PublicKey` from `[Peer]`. In the same terminal, run the following with your values. This overrides `.env` for this terminal only; the private key, address, and preshared key still come from `.env`.

  ```bash
  export VPN_SERVICE_PROVIDER=custom VPN_REGION= VPN_CITY=
  export WIREGUARD_ENDPOINT_IP='<IPv4 from dig>' WIREGUARD_ENDPOINT_PORT='<port from Endpoint>'
  export WIREGUARD_PUBLIC_KEY='<PublicKey from [Peer]>'
  docker compose up -d --wait && ./scripts/verify.sh
  ```

- **IP info or country check fails:** the entrypoint will not launch OpenCode. Check the VPN exit and whether IPinfo is reachable; API keys will not fix this.
- **Need to stop:** `docker compose down` retains the named home volume. It contains credentials and sessions; don't publish it or delete it casually.

References: [Gluetun Windscribe](https://github.com/qdm12/gluetun-wiki/blob/main/setup/providers/windscribe.md) · [OpenCode V2 server](https://opencode.ai/docs/cli/web#standalone) · [Claude Code authentication policy](https://code.claude.com/docs/en/legal-and-compliance#authentication-and-credential-use)
