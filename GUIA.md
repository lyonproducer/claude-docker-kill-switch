# Claude Code y OpenCode en Docker detrás de Windscribe

Guía para montar Claude Code (CLI oficial) y un servidor OpenCode V2 dentro de Docker. Ambos comparten la red de Gluetun, que usa un túnel WireGuard de Windscribe y un firewall para bloquear la salida si falla el túnel. El navegador opcional corre en el host, no dentro de esa red.

> **Alcance y límites.** Una IP de salida en EE. UU., una zona horaria y un locale no cambian la ubicación física del usuario ni otorgan elegibilidad. Anthropic publica su [política de regiones soportadas](https://www.anthropic.com/supported-countries); Venezuela no figura en la lista (verificado en diciembre de 2026) y la política también cubre la API y los revendedores autorizados. Esta guía arma el aislamiento técnico; no garantiza el acceso ni protege la cuenta de acciones del proveedor.

## Arquitectura

```
Mac (terminal / navegador)
   │  127.0.0.1:4096 (OpenCode)   127.0.0.1:8888 (proxy HTTP)
   ▼
ai-vpn (gluetun)  ── WireGuard UDP ──►  Windscribe (Atlanta)
   │  firewall OUTPUT DROP, DNS over TLS
   └── network_mode: service:gluetun
         ai-workspace (usuario dev, /workspace)
         ├── claude  (login OAuth nativo)
         └── opencode serve (API keys del proveedor)
```

- **gluetun** levanta el túnel y aplica su firewall de iptables: si el túnel cae, corta la salida.
- **ai-workspace** comparte la red de gluetun, arranca solo cuando el túnel está sano y ejecuta OpenCode en `0.0.0.0:4096` con autenticación.
- **El host** solo abre puertos en loopback y se conecta como cliente.

## Requisitos

- Docker Engine 28+ o Docker Desktop, Docker Compose v2+, Bash, curl, jq.
- Cuenta paga de Windscribe y un perfil WireGuard.
- **Docker Desktop en macOS:** desactivar **Settings → Resources → Network → "Use kernel networking for UDP"** y reiniciar Docker Desktop. Docker la documenta como posiblemente incompatible con VPN: rompe el UDP de los contenedores, y WireGuard es solo UDP. Síntoma típico: TCP funciona, pero todo handshake recibe cero paquetes.
- Verificación rápida del punto anterior: `docker run --rm busybox nslookup github.com 1.1.1.1` debe responder.

## Paso a paso

### 1. Perfil de Windscribe

En el [generador WireGuard](https://windscribe.com/getconfig/wireguard) elegí una ciudad de EE. UU. (Atlanta, Dallas o Seattle) y un puerto (`443`, `1194` o `65142`). Del archivo `.conf` vas a necesitar:

| En el `.conf` | En tu `.env` |
|---|---|
| `[Interface] PrivateKey` | `WIREGUARD_PRIVATE_KEY` |
| `[Interface] Address` (solo la IPv4 con `/32`) | `WIREGUARD_ADDRESSES` |
| `[Peer] PresharedKey` | `WIREGUARD_PRESHARED_KEY` |
| `Endpoint` (puerto) | `WIREGUARD_ENDPOINT_PORT` |

No compartas el `.conf` ni el `.env`: contienen credenciales.

### 2. Configuración

```bash
(umask 077; cp -n .env.example .env)
chmod 600 .env
openssl rand -hex 24   # pegalo en OPENCODE_SERVER_PASSWORD
mkdir -p workspace     # o ajustá PROJECTS_DIR (solo esa carpeta es visible para los agentes)
```

- `CONTAINER_TZ` debe coincidir con la ciudad: Atlanta/Miami → `America/New_York`, Dallas → `America/Chicago`, Seattle → `America/Los_Angeles`.
- En el catálogo actual de Gluetun, Atlanta está en la región `"US Central"` (`VPN_REGION="US Central"`).
- Montá únicamente un directorio de proyectos dedicado. Nunca el home completo ni el socket de Docker.

### 3. Arranque y auditoría

```bash
docker compose config --quiet
docker compose up -d --build
./scripts/verify.sh
```

La auditoría exige PASS en: VPN sana, salida en EE. UU., proxy en loopback con la **misma** IP de salida, reloj con la zona horaria configurada, locale `en_US.UTF-8`, firewall con `OUTPUT DROP`, y OpenCode rechazando acceso anónimo y aceptando Basic auth.

### 4. Uso

| Objetivo | Comando |
|---|---|
| Claude Code dentro de Docker | `./scripts/claude.sh` |
| Claude Code en un proyecto | `./scripts/claude.sh --dir mi-proyecto` |
| OpenCode dentro de Docker | `./scripts/attach-opencode.sh mi-proyecto` |
| Cliente nativo de OpenCode | `./scripts/attach-opencode.sh --host` |
| Navegador o app de OpenCode | `docker compose exec -T ai-workspace opencode api --server http://127.0.0.1:4096 POST /api/pair` y abrí `http://127.0.0.1:4096/auth/connect/<code>` |

**OpenCode usa credenciales de API del proveedor.** No importes tokens de la suscripción Claude: Claude Code se usa solo con su login oficial. Los dos corren bajo el mismo usuario del contenedor; no es una frontera de aislamiento entre ellos.

### 5. Probar que OpenCode ejecuta en Docker

Pedile a OpenCode que ejecute `pwd; uname -s; id -un`. En un proyecto montado debe responder `/workspace/mi-proyecto`, `Linux` y `dev`. Si responde tu ruta del Mac o `Darwin`, algo está corriendo fuera del contenedor.

### 6. Probar el kill switch

Con el stack sano y sin credenciales de proveedor configuradas:

```bash
bash <<'SH'
set -e
port=$(docker compose exec -T gluetun printenv WIREGUARD_ENDPOINT_PORT)
rule=(-p udp --dport "$port" -m comment --comment ai-vpn-outage-probe -j DROP)
firewall() { docker compose exec -T gluetun iptables "$@"; }
firewall -I OUTPUT 1 "${rule[@]}"
trap 'firewall -D OUTPUT "${rule[@]}" || echo "Restaurá la regla manualmente" >&2' EXIT
./scripts/verify.sh --expect-blocked
firewall -C OUTPUT "${rule[@]}"
SH
./scripts/verify.sh
```

Apagar Gluetun **no** demuestra el kill switch: el namespace compartido desaparece y la salida se corta por otra razón. Esta prueba interrumpe el UDP de WireGuard mientras los servicios siguen activos. Un resultado positivo solo demuestra que se bloqueó esa solicitud HTTPS directa por IPv4; no verifica DNS, IPv6 ni el tráfico del navegador del host.

### 7. Navegador opcional

1. Ejecuta `./scripts/auth-browser.sh`. Abre Chrome o Chromium con un perfil descartable y el proxy HTTP de Gluetun. No modifica el perfil de uso diario.
2. Compara la IP de la primera pestaña con la salida de `./scripts/verify.sh`. Eso verifica la salida HTTP, no WebRTC.
3. Si haces una prueba de WebRTC, usa esa ventana e interpreta el resultado por separado. El perfil restringe UDP fuera del proxy (`disable_non_proxied_udp`) sin desactivar WebRTC. En nuestra prueba, el sitio dejó de recibir una dirección WebRTC. **Sin dirección** significa que la salida WebRTC no se pudo medir, no que se probó el aislamiento completo.

El navegador del host no está cubierto por el kill switch del contenedor.

## Problemas frecuentes

| Síntoma | Causa | Solución |
|---|---|---|
| `unhealthy`, log sin `ERROR` | Región inválida o ciudad sin servidores | Atlanta es `US Central` en el catálogo; verificá con `docker compose logs --tail=50 gluetun` |
| WireGuard envía, recibe 0 | UDP bloqueado en Docker | Desactivar "Use kernel networking for UDP" y reiniciar Docker Desktop |
| `strconv.ParseUint` con el puerto | Caracteres invisibles al pegar | Escribir `export WIREGUARD_ENDPOINT_PORT=443` a mano |
| El servidor no responde con claves válidas | Mezcla de perfiles | Clave privada, address y preshared deben ser del **mismo** `.conf` |
| El catálogo elige otro servidor | Nombre distinto en el catálogo | Modo peer exacto (`custom`): IP numérica, puerto y `PublicKey` del `[Peer]`, filtros vacíos |
| `opencode attach --dir` falla con ruta del host | El cliente V2 valida rutas locales | Usar el wrapper (TUI dentro de Docker) o `--host` |
| Claude pide login en cada uso | Variables de API pisando el login | `claude.sh` ya las elimina del entorno |

## Seguridad

- Secretos solo en `.env` (permisos 600). `.gitignore` cubre `.env`, `workspace/` y `*.conf`.
- La contraseña de OpenCode viaja por HTTP en loopback; única y larga. Nunca publiques el puerto fuera de `127.0.0.1`.
- Modo peer exacto: el `PublicKey` identifica al servidor; verificalo contra el `.conf`.
- El volumen `ai-agent-home` guarda credenciales y sesiones; no lo publiques ni lo borres sin pensar.
- Claude Code y OpenCode no deben compartir credenciales de suscripción.

## Compartir por Git

1. Prepara una copia limpia con una lista explícita de archivos: `Dockerfile`, `docker-compose.yml`, `entrypoint.sh`, `scripts/`, `tests/`, `README.md`, `GUIA.md`, `AGENTS.md`, `.env.example`, `.dockerignore`, `.gitignore` y `.opencode/skills/`.
2. Excluye `.env`, los perfiles WireGuard (`*.conf`), `workspace/`, los volúmenes de Docker, los perfiles del navegador, los logs, `.atl/`, los cuadernos de trabajo y las exportaciones de memoria. Cada persona debe generar sus propias credenciales. `.gitignore` no elimina archivos ya registrados en Git.
3. Antes del primer commit, inspecciona la lista exacta de archivos staged y escanea ese contenido en busca de secretos. No uses `git add .` desde la carpeta de trabajo. Si un secreto entró a Git, detén la publicación y rótalo antes de resolver el historial.
4. Confirma el destino, la visibilidad y la cuenta autorizada antes de publicar. Si quieres permitir la reutilización del proyecto, elige una licencia.

La guía permite repetir el montaje, pero no garantiza una réplica idéntica: algunas imágenes y paquetes todavía usan versiones flotantes.

## Referencias

- [Gluetun + Windscribe](https://github.com/qdm12/gluetun-wiki/blob/main/setup/providers/windscribe.md)
- [Docker Desktop networking](https://docs.docker.com/desktop/features/networking/)
- [OpenCode V2](https://opencode.ai/docs/)
- [Anthropic: regiones soportadas](https://www.anthropic.com/supported-countries)
