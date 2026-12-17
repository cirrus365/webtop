# debian-cloud-desktop

A full Linux desktop in your browser, on your own VPS, behind real
authentication. One paste, from bare metal to logged in:

```bash
curl -sSL https://raw.githubusercontent.com/cirrus365/debian-cloud-desktop/main/install.sh | bash
```

## What you get

```
Browser ──443──> SWAG (Let's Encrypt TLS)
                   ├─ auth.<sub>.duckdns.org   -> Authelia (login + TOTP 2FA)
                   └─ desktop.<sub>.duckdns.org -> Authelia check -> webtop:3000
```

- **[webtop](https://docs.linuxserver.io/images/docker-webtop/)** (LinuxServer.io) — full Ubuntu desktop streamed to any modern browser. Ports 3000/3001 are **never** published; webtop is only reachable through the reverse proxy.
- **[SWAG](https://github.com/linuxserver/docker-swag)** — nginx reverse proxy with automatic Let's Encrypt wildcard certificates (DNS validation via DuckDNS; no port 80 needed). Port 443 is the only public port.
- **[Authelia](https://www.authelia.com/)** — the front door: username + password + TOTP 2FA, brute-force ban, 30-day "remember me". webtop's own basic auth sits behind it as a second gate.

⚠️ **Understand what this is**: the web interface includes a terminal with
passwordless sudo inside the container. Anyone who passes both login screens
effectively has root on that container. Use strong, unique passwords.

## Requirements

- A VPS with **Debian or Ubuntu** (fresh is fine — Docker is installed for you)
- Root access
- A free **[DuckDNS](https://www.duckdns.org)** subdomain pointing at the VPS
  (sign in, add a subdomain, copy the token from the top of the page)

## Usage

### One paste (interactive)

```bash
curl -sSL https://raw.githubusercontent.com/cirrus365/debian-cloud-desktop/main/install.sh | bash
```

The installer asks for your DuckDNS subdomain + token and your login
passwords, generates all random secrets itself (nothing sensitive comes from
this repo), and starts the stack. Credentials are saved to
`/opt/webtop-stack/.env` (chmod 600) and shown in the final summary — save the
generated passwords somewhere safe.

### One paste (non-interactive)

Supply everything via flags so nothing prompts:

```bash
curl -sSL https://raw.githubusercontent.com/cirrus365/debian-cloud-desktop/main/install.sh | \
  bash -s -- --subdomain mydesktop --token YOUR-DUCKDNS-TOKEN --yes
```

Passwords omitted in `--yes` mode are generated randomly and printed at the
end (and stored in `.env`). Add `--disable-sudo` to remove the passwordless
root terminal inside the desktop.

### All flags (install.sh + deploy.sh)

| Flag | Meaning |
|---|---|
| `--subdomain NAME` | DuckDNS subdomain (`mydesktop` → `mydesktop.duckdns.org`) |
| `--token TOKEN` | DuckDNS account token |
| `--authelia-user NAME` | Authelia login username (default `admin`) |
| `--authelia-password PW` | Authelia password (default: random) |
| `--webtop-user NAME` | webtop basic-auth username (default `webtop`) |
| `--webtop-password PW` | webtop basic-auth password (default: random) |
| `--disable-sudo` | harden the desktop: no passwordless sudo terminal |
| `--dir PATH` | install location (default `/opt/webtop-stack`) |
| `--branch NAME` | repo branch/tag to install (default `main`) |
| `--yes` | non-interactive: fill any missing values with random secrets |
| `--reset` | discard `.env` and reconfigure from scratch |
| `--skip-duckdns` | don't update the DuckDNS A record |

### Manual (no piping)

```bash
git clone https://github.com/cirrus365/debian-cloud-desktop.git
cd debian-cloud-desktop
sudo ./deploy.sh
```

### Re-running

Running the one-paste command again on the same VPS **updates the container
images and keeps all credentials**. To redo configuration from scratch:
`deploy.sh --reset` (or answer `R` at the prompt).

## First login

1. Browse to `https://desktop.<sub>.duckdns.org`
2. Authelia login: your username + password
3. First time only: register a **TOTP device** — scan the QR with any
   authenticator app (Aegis, Google Authenticator, 1Password…)
4. webtop's own basic-auth prompt: webtop user + password
5. Desktop appears. Subsequent logins stay valid ~30 days.

## Security notes

- Only port 443 is open; `SELKIES_ALLOWED_ORIGINS` pins the streaming
  socket to your own origin; session sharing links are disabled (they
  bypass auth upstream).
- Authelia bans after 3 failed attempts in 2 minutes.
- `DISABLE_SUDO=true` (via `--disable-sudo`) removes passwordless sudo
  inside the desktop.
- VPS firewall: the installer doesn't manage your firewall — allow SSH and
  443/tcp (`ufw allow OpenSSH && ufw allow 443/tcp && ufw enable`).
- SSH hardening is on you: key-only auth, no password logins.
- All credentials live in `<install-dir>/.env` — back it up and keep it
  private.

## Uninstall

```bash
cd /opt/webtop-stack
docker compose down -v
sudo rm -rf /opt/webtop-stack
```

(Optionally delete the subdomain on duckdns.org.)

## Troubleshooting

- **Black screen / no video**: almost always a blocked WebSocket upgrade or
  a plain-HTTP page. Confirm you're on `https://` and check SWAG's shared
  `proxy.conf` passes `Upgrade` headers (its bundled conf does).
- **Authelia "bad request" on redirect**: the `domain:`/`authelia_url:`
  values in `authelia/config/configuration.yml` don't match your subdomain —
  re-run with `--reset`.
- **Authelia endpoint 404 in SWAG logs**: SWAG ships `authelia-location.conf`
  and `authelia-server.conf` under `<install-dir>/swag/config/nginx/`. If
  your SWAG version calls a different endpoint path than `forward-auth`,
  open `authelia-location.conf`, check its `proxy_pass` URL, and rename the
  matching key under `server.endpoints.authz:` in
  `authelia/config/configuration.yml`.
- **Cert failed**: check `docker logs swag`; confirm the DuckDNS token and
  that `<sub>.duckdns.org` resolves to the VPS IP (`dig <sub>.duckdns.org`).

## Credits

Built on [LinuxServer.io](https://linuxserver.io) webtop/SWAG images and
[Authelia](https://www.authelia.com). Stack design follows the LinuxServer
[Selkies security guide](https://docs.linuxserver.io/selkies/user-guide/security/).
