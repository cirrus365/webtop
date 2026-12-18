# webtop

A full Linux desktop in your browser, on your own VPS, behind real
authentication. One paste, from bare metal to logged in:

```bash
curl -sSL https://raw.githubusercontent.com/cirrus365/webtop/main/install.sh | bash
```

## What you get

**DuckDNS mode** (subdomains, wildcard cert via DNS validation):

```
Browser ──443──> SWAG (Let's Encrypt TLS)
                   ├─ auth.<sub>.duckdns.org   -> Authelia (login + TOTP 2FA)
                   └─ desktop.<sub>.duckdns.org -> Authelia check -> webtop:3000
```

**noip.at mode** (single hostname, HTTP cert validation):

```
Browser ──80/443──> SWAG (Let's Encrypt TLS)
                      └─ <host>.noip.at ─┬─ /auth/ -> Authelia (login + TOTP 2FA)
                                         └─ /      -> Authelia check -> webtop:3000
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
- A free dynamic-DNS hostname from either:
  - **[DuckDNS](https://www.duckdns.org)** — sign in, add a subdomain, copy the token from the top of the page (the default, and the most automated path), or
  - **[noip.at](https://noip.at)** — register a hostname, then copy your personal **update URL** from your noip.at account (the same one you use for the manual `curl` IP update)

## Usage

### One paste (interactive)

```bash
curl -sSL https://raw.githubusercontent.com/cirrus365/webtop/main/install.sh | bash
```

The installer asks for your DuckDNS subdomain + token and your login
passwords, generates all random secrets itself (nothing sensitive comes from
this repo), and starts the stack. Credentials are saved to
`/opt/webtop-stack/.env` (chmod 600) and shown in the final summary — save the
generated passwords somewhere safe.

### One paste (non-interactive)

Supply everything via flags so nothing prompts:

```bash
curl -sSL https://raw.githubusercontent.com/cirrus365/webtop/main/install.sh | \
  bash -s -- --subdomain mydesktop --token YOUR-DUCKDNS-TOKEN --yes
```

Passwords omitted in `--yes` mode are generated randomly and printed at the
end (and stored in `.env`). Add `--disable-sudo` to remove the passwordless
root terminal inside the desktop.

### Using noip.at instead of DuckDNS

```bash
curl -sSL https://raw.githubusercontent.com/cirrus365/webtop/main/install.sh | \
  bash -s -- --provider noipat --subdomain myname \
             --update-url "https://noip.at/update?u=...&p=..." --yes
```

(Interactive mode works too — choose `2` at the provider prompt and paste
your update URL when asked. The URL is the one noip.at shows in your account
for the manual IP update.)

How noip.at mode differs:

- **Single hostname** — noip.at hostnames cannot have subdomains, so the
  desktop is at `https://<host>/` and the **Authelia login lives at
  `https://<host>/auth/`** instead of a separate `auth.` subdomain.
- **Certificate via HTTP validation** — port 80 must be reachable on the
  VPS (it is published by the stack for this purpose).
- **Keep-alive updater** — noip.at deletes hosts that are inactive for 90
  days. A small `ddns-updater` sidecar container pings your update URL every
  6 hours (`DDNS_INTERVAL` in `.env`, in seconds), keeping the host active
  and the IP fresh. The first update also runs during deployment, so your
  manual curl afterwards is not needed.

### All flags (install.sh + deploy.sh)

| Flag | Meaning |
|---|---|
| `--provider duckdns\|noipat` | DNS provider (default: guessed from hostname suffix, else `duckdns`) |
| `--subdomain NAME` | hostname part: `mydesktop` → `mydesktop.duckdns.org`, or `myname` → `myname.noip.at` |
| `--token TOKEN` | DuckDNS account token (DuckDNS only) |
| `--update-url URL` | your noip.at update URL (noip.at only) |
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
git clone https://github.com/cirrus365/webtop.git
cd webtop
sudo ./deploy.sh
```

### Re-running

Running the one-paste command again on the same VPS **updates the container
images and keeps all credentials**. To redo configuration from scratch:
`deploy.sh --reset` (or answer `R` at the prompt).

## First login

**DuckDNS:** browse to `https://desktop.<sub>.duckdns.org`

**noip.at:** browse to `https://<host>/` (login portal at `https://<host>/auth/`)

Then:

1. Authelia login: your username + password
2. **2FA**: enter the 6-digit code from your authenticator app. The setup key
   was printed at deploy time (and a QR saved to
   `<install-dir>/authelia/config/first-totp-qr.png` — scan it, or use
   "Enter a setup key": SHA1, 6 digits, 30s).
3. webtop's own basic-auth prompt: webtop user + password
4. Desktop appears. Subsequent logins stay valid ~30 days.

No registration dance: the TOTP configuration is seeded server-side during
deployment. (If you ever need to re-enroll a device, Authelia's
identity-verification one-time code is written to
`<install-dir>/authelia/config/notification.txt` on the VPS — see
troubleshooting below.)

## Security notes

- Only ports 80/443 are open (80 serves HTTP→HTTPS redirect and, in noip.at
  mode, Let's Encrypt HTTP validation); `SELKIES_ALLOWED_ORIGINS` pins the
  streaming socket to your own origin; session sharing links are disabled
  (they bypass auth upstream).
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
  values in `authelia/config/configuration.yml` don't match your hostname —
  re-run with `--reset`.
- **No QR code when registering TOTP**: Authelia verifies your identity with
  a one-time code before registering a device. This stack has no mail
  server, so the "email" (containing the code) is written to
  `<install-dir>/authelia/config/notification.txt` on the VPS. Read it with:
  `ssh root@<vps> "grep -A2 'one-time code' /opt/webtop-stack/authelia/config/notification.txt"`
  and type the code into the browser prompt — the QR screen then appears.
- **Authelia 404 in SWAG logs**: SWAG's bundled snippet calls
  `/api/authz/auth-request`, which is one of Authelia's default authz
  endpoints. If a very new Authelia or SWAG version changes the endpoint
  name, open `<install-dir>/swag/config/nginx/authelia-location.conf`,
  check the `proxy_pass` URL, and align it with the authz endpoint
  documented in Authelia's "Server Authz Endpoints" guide.
- **Cert failed**: check `docker logs swag`; confirm the DuckDNS token and
  that `<sub>.duckdns.org` resolves to the VPS IP (`dig <sub>.duckdns.org`).

## Credits

Built on [LinuxServer.io](https://linuxserver.io) webtop/SWAG images and
[Authelia](https://www.authelia.com). Stack design follows the LinuxServer
[Selkies security guide](https://docs.linuxserver.io/selkies/user-guide/security/).
