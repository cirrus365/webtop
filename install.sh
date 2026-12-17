#!/usr/bin/env bash
# ============================================================================
# webtop — one-paste installer
#
#   curl -sSL https://raw.githubusercontent.com/cirrus365/webtop/main/install.sh | bash
#
# Works on a fresh Debian/Ubuntu VPS. Requires nothing pre-installed except
# root. Installs Docker if missing, fetches the stack files, generates all
# secrets locally, and brings the stack up.
#
# Flags (pass through the pipe with `bash -s --`):
#   curl -sSL .../install.sh | bash -s -- --subdomain mydesktop --token UUID --yes
#
#   --dir PATH        install location (default: /opt/webtop-stack)
#   --branch NAME     repo branch/tag to fetch (default: main)
#   --src PATH        (internal) use stack files from this directory
#   Everything else is forwarded to deploy.sh — notably:
#   --provider duckdns|noipat, --subdomain NAME, --token TOKEN,
#   --update-url URL, --yes, --disable-sudo (see deploy.sh --help).
#
# Run from a clone without piping:
#   sudo ./install.sh          (same behavior, uses the local files)
# ============================================================================
set -euo pipefail

REPO="cirrus365/webtop"
DEFAULT_DIR="/opt/webtop-stack"

# Preserve the original arguments before parsing consumes them — the
# bootstrap re-exec and the sudo re-exec both need to forward them.
ORIG_ARGS=("${@+"$@"}")

# ---------------------------------------------------------------------------
# Pretty helpers
# ---------------------------------------------------------------------------
bold() { printf '\033[1m%s\033[0m\n' "$*"; }
info() { printf '  \033[36m›\033[0m %s\n' "$*"; }
ok()   { printf '  \033[32m✔\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }
die()  { printf '\033[31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# Argument parsing (no stdin interaction — safe to do first)
# ---------------------------------------------------------------------------
INSTALL_DIR="$DEFAULT_DIR"
BRANCH="main"
DCD_SRC=""     # stack files source dir (--src, local clone, or downloaded)
PASSTHROUGH=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dir)    INSTALL_DIR="$2"; shift 2 ;;
    --branch) BRANCH="$2";      shift 2 ;;
    --src)    DCD_SRC="$2";     shift 2 ;;
    --subdomain|--token|--update-url|--authelia-user|--authelia-password|--webtop-user|--webtop-password|--provider)
      PASSTHROUGH+=("$1" "$2"); shift 2 ;;
    --yes|--reset|--skip-duckdns|--disable-sudo)
      PASSTHROUGH+=("$1");      shift ;;
    -h|--help)
      sed -n '2,24p' "${BASH_SOURCE[0]:-/dev/stdin}"; exit 0 ;;
    *)
      echo "Unknown flag: $1 (see --help)" >&2; exit 1 ;;
  esac
done

# ---------------------------------------------------------------------------
# Piped execution (curl | bash).
#
# bash reads this script FROM the pipe, so the top of the file is already
# consumed and we can never re-read ourselves from stdin. Instead: download
# the repo tarball and re-execute install.sh from disk, with the user's
# terminal as stdin so deploy.sh can prompt.
# ---------------------------------------------------------------------------
if [[ ! -t 0 && -z "${DCD_BOOTSTRAPPED:-}" && -z "$DCD_SRC" ]]; then
  command -v curl >/dev/null 2>&1 || die "curl is not installed. Run 'apt-get update && apt-get install -y curl' first, then re-run this command."
  TMP="$(mktemp -d)"
  curl -fsSL "https://github.com/${REPO}/archive/refs/heads/${BRANCH}.tar.gz" | tar -xz -C "$TMP"
  SRC="$(find "$TMP" -maxdepth 1 -type d -name "$(basename "$REPO")-*" | head -n 1)"
  [[ -n "$SRC" && -f "$SRC/install.sh" ]] || die "Could not download the stack from github.com/${REPO} (branch: ${BRANCH})."
  if ( exec 0</dev/tty ) 2>/dev/null; then
    DCD_BOOTSTRAPPED=1 exec bash "$SRC/install.sh" --src "$SRC" ${ORIG_ARGS[@]+"${ORIG_ARGS[@]}"} < /dev/tty
  else
    # No terminal (CI / fully automated): fine as long as all required
    # flags are supplied — deploy.sh errors out if input is missing.
    DCD_BOOTSTRAPPED=1 exec bash "$SRC/install.sh" --src "$SRC" ${ORIG_ARGS[@]+"${ORIG_ARGS[@]}"} < /dev/null
  fi
fi

# ---------------------------------------------------------------------------
# Root / sudo handling (BASH_SOURCE is a real file from here on)
# ---------------------------------------------------------------------------
if [[ "$(id -u)" -ne 0 ]]; then
  if command -v sudo >/dev/null 2>&1; then
    echo "Not running as root — re-executing with sudo…"
    exec sudo bash "${BASH_SOURCE[0]}" ${ORIG_ARGS[@]+"${ORIG_ARGS[@]}"}
  fi
  echo "ERROR: run this as root (e.g. curl ... | sudo bash)" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

bold "webtop — installer"
warn "This deploys a full remote desktop with passwordless sudo inside the"
warn "container. Anyone who passes the login screens effectively gets root on"
warn "the box — use a strong password and never reuse it elsewhere."

# ---------------------------------------------------------------------------
# Preflight: OS + basic tools
# ---------------------------------------------------------------------------
if [[ -r /etc/os-release ]]; then
  # shellcheck disable=SC1091
  . /etc/os-release
  case "${ID:-unknown}" in
    debian|ubuntu|raspbian|elementary|pop|neon|zorin|kali|linuxmint)
      ok "Detected ${PRETTY_NAME:-$ID}" ;;
    *)
      warn "Unsupported distro '${ID:-unknown}' — continuing, but Docker install may fail."
      ;;
  esac
else
  warn "Could not read /etc/os-release — assuming Debian-family."
fi

ensure_pkg() {
  command -v "$1" >/dev/null 2>&1 && return 0
  info "Installing missing tool: $1"
  apt-get update -qq && apt-get install -y -qq "$2" >/dev/null
  command -v "$1" >/dev/null 2>&1 || die "Failed to install '$1'."
}
ensure_pkg openssl openssl
ok "openssl available"

# ---------------------------------------------------------------------------
# Locate the stack files: --src flag, local clone, or fresh download
# ---------------------------------------------------------------------------
if [[ -z "$DCD_SRC" ]]; then
  if [[ -f "$SCRIPT_DIR/docker-compose.yml" ]]; then
    DCD_SRC="$SCRIPT_DIR"
    ok "Using stack files next to this script: $DCD_SRC"
  else
    command -v curl >/dev/null 2>&1 || die "curl is required to download the stack."
    info "Downloading stack files (branch: ${BRANCH})…"
    TMP="$(mktemp -d)"
    curl -fsSL "https://github.com/${REPO}/archive/refs/heads/${BRANCH}.tar.gz" | tar -xz -C "$TMP"
    DCD_SRC="$(find "$TMP" -maxdepth 1 -type d -name "$(basename "$REPO")-*" | head -n 1)"
  fi
fi
[[ -f "$DCD_SRC/docker-compose.yml" && -f "$DCD_SRC/deploy.sh" ]] \
  || die "Stack files not found (looked in: ${DCD_SRC:-unset})."

# ---------------------------------------------------------------------------
# Docker (auto-installed)
# ---------------------------------------------------------------------------
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  ok "Docker is installed and running"
else
  warn "Docker is missing or not running."
  if [[ -t 0 ]]; then
    read -r -p "Install Docker now via get.docker.com? [Y/n] " yn
    [[ "${yn:-Y}" =~ ^[Yy] ]] || die "Install Docker manually, then re-run this script."
  else
    info "Non-interactive mode — installing Docker automatically."
  fi
  curl -fsSL https://get.docker.com | sh
  systemctl enable --now docker 2>/dev/null || true
  docker info >/dev/null 2>&1 || die "Docker was installed but is not responding."
  ok "Docker installed and running"
fi
docker compose version >/dev/null 2>&1 || die "docker compose plugin missing (get.docker.com installs it; re-run after install)."

# ---------------------------------------------------------------------------
# Place the stack files and hand off to deploy.sh
# (all secret generation happens there, on this machine)
# ---------------------------------------------------------------------------
mkdir -p "$INSTALL_DIR"
cp -a "$DCD_SRC"/. "$INSTALL_DIR"/
ok "Stack files placed in ${INSTALL_DIR}"

cd "$INSTALL_DIR"
info "Configuring and starting the stack…"
echo
exec bash ./deploy.sh "${PASSTHROUGH[@]+"${PASSTHROUGH[@]}"}"
