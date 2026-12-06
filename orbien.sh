#!/usr/bin/env bash
set -euo pipefail

PROGRAM_NAME="$(basename -- "$0")"
REPO="${ORBIEN_REPO:-orbien-org/orbien}"

ROLE=""
MODE=""
VERSION="latest"
DIR=""
PACKAGE=""
EXPECTED_SHA256="${ORBIEN_SHA256:-}"
VERIFY=1
START=1
FORCE=0
FORCE_CONFIG=0
AUTH_ENABLED="${ORBIEN_AUTH_ENABLED:-0}"

CLIENT_SERVER="${ORBIEN_SERVER_ADDR:-127.0.0.1:9527}"
CLIENT_TOKEN="${ORBIEN_CLIENT_TOKEN:-}"
SERVER_LISTEN="${ORBIEN_SERVER_LISTEN:-0.0.0.0:9527}"
SERVER_TOKEN="${ORBIEN_SERVER_TOKEN:-}"
DASHBOARD_ENABLED="${ORBIEN_DASHBOARD_ENABLED:-0}"
DASHBOARD_ADDR="${ORBIEN_DASHBOARD_ADDR:-}"
DASHBOARD_PORT="${ORBIEN_DASHBOARD_PORT:-}"
DASHBOARD_USER="${ORBIEN_DASHBOARD_USER:-}"
DASHBOARD_PASSWORD="${ORBIEN_DASHBOARD_PASSWORD:-}"

# A provided token or any dashboard setting implies the feature is enabled.
if [ -n "$SERVER_TOKEN" ]; then
  AUTH_ENABLED=1
fi
if [ -n "$DASHBOARD_ADDR$DASHBOARD_PORT$DASHBOARD_USER$DASHBOARD_PASSWORD" ]; then
  DASHBOARD_ENABLED=1
fi

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/orbien.XXXXXX")"
cleanup() { rm -rf "$TMP_DIR"; }
trap cleanup EXIT

info() { printf '%s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<EOF
Usage: ${PROGRAM_NAME} [client|server] [install|update] [OPTIONS]

Install or update Orbien from the official GitHub releases.

Commands:
  client install             Install the Orbien client
  client update              Update the Orbien client
  server install             Install the Orbien server
  server update              Update the Orbien server

Common options:
  --version <version>        Release version (default: latest)
  --dir <dir>                Put the binary and the config in <dir>
                             (default: /usr/local/bin and /etc/orbien[|server])
  --package <file>           Use a local .tar.gz package instead of downloading
  --sha256 <digest>          Expected SHA256 digest for the package
  --no-verify                Skip SHA256 verification
  --no-start                 Do not start the service after install/update
  --force                    Reinstall even when the target version is already installed
  --force-config             Overwrite the existing config (backed up first)
  -h, --help                 Show this help

Client options:
  --server <addr>            Orbien server address (default: 127.0.0.1:9527)
  --token <token>            Server auth token (only written when given)

Server options:
  --listen <addr>            Server listen address (default: 0.0.0.0:9527)
  --auth                     Enable client authentication (generates a token when none is given)
  --token <token>            Auth token; implies --auth (a random one is generated with --auth only)
  --dashboard-addr <addr>    Enable the dashboard and set its listen address (default: 127.0.0.1)
  --dashboard-port <port>    Dashboard port (default: 8020)
  --dashboard-user <user>    Dashboard username (default: admin)
  --dashboard-password <pwd> Dashboard password (randomly generated when not provided)
                             Any --dashboard-* option enables the dashboard

Environment:
  ORBIEN_START_TIMEOUT      Seconds to wait for the service to start (default: 15)
  ORBIEN_LIBC               Linux libc override: gnu or musl
  ORBIEN_AUTH_ENABLED=1     Enable server authentication (same as --auth)
  ORBIEN_DASHBOARD_ENABLED=1 Enable the server dashboard
  ORBIEN_DRY_RUN=1          Validate the workflow without writing system files
  GITHUB_TOKEN              GitHub API token used when rate limited
  ORBIEN_SELF_TEST=1        Run built-in unit checks and exit

Examples:
  ./orbien.sh --self-test
  sudo ./orbien.sh client install --server tunnel.example.com:9527 --token '<token>'
  sudo ./orbien.sh client update
  sudo ./orbien.sh server install
  sudo ./orbien.sh server install --auth --dashboard-port 8020
  sudo ./orbien.sh server update --version 3.10.0
  sudo ./orbien.sh server install --package ./orbien-server_3.10.0_linux_amd64_gnu.tar.gz

Supported platforms:
  Linux amd64/arm64 (systemd)
  macOS amd64/arm64 (launchd)
EOF
}

parse_args() {
  if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
    usage
    exit 0
  fi
  if [ "${1:-}" = "--self-test" ] || [ "${ORBIEN_SELF_TEST:-0}" = 1 ]; then
    self_test
    exit 0
  fi

  [ "$#" -ge 1 ] || { usage >&2; exit 1; }
  case "$1" in
    client|server)
      ROLE="$1"
      shift
      ;;
    *)
      die "Expected 'client' or 'server', got: $1"
      ;;
  esac

  [ "$#" -ge 1 ] || { usage >&2; exit 1; }
  case "$1" in
    install|update)
      MODE="$1"
      shift
      ;;
    *)
      die "Expected 'install' or 'update', got: $1"
      ;;
  esac

  while [ "$#" -gt 0 ]; do
    case "$1" in
      --version)
        [ "$#" -ge 2 ] || die "--version requires a value"
        VERSION="$2"
        shift 2
        ;;
      --dir)
        [ "$#" -ge 2 ] || die "--dir requires a value"
        DIR="$2"
        shift 2
        ;;
      --package)
        [ "$#" -ge 2 ] || die "--package requires a value"
        PACKAGE="$2"
        shift 2
        ;;
      --sha256)
        [ "$#" -ge 2 ] || die "--sha256 requires a value"
        EXPECTED_SHA256="$2"
        shift 2
        ;;
      --no-verify)
        VERIFY=0
        shift
        ;;
      --no-start)
        START=0
        shift
        ;;
      --force)
        FORCE=1
        shift
        ;;
      --force-config)
        FORCE_CONFIG=1
        shift
        ;;
      --server)
        [ "$#" -ge 2 ] || die "--server requires a value"
        [ "$ROLE" = client ] || die "--server is only valid for the client"
        CLIENT_SERVER="$2"
        shift 2
        ;;
      --token)
        [ "$#" -ge 2 ] || die "--token requires a value"
        if [ "$ROLE" = client ]; then
          CLIENT_TOKEN="$2"
        else
          SERVER_TOKEN="$2"
          AUTH_ENABLED=1
        fi
        shift 2
        ;;
      --auth)
        [ "$ROLE" = server ] || die "--auth is only valid for the server"
        AUTH_ENABLED=1
        shift
        ;;
      --listen)
        [ "$#" -ge 2 ] || die "--listen requires a value"
        [ "$ROLE" = server ] || die "--listen is only valid for the server"
        SERVER_LISTEN="$2"
        shift 2
        ;;
      --dashboard-addr)
        [ "$#" -ge 2 ] || die "--dashboard-addr requires a value"
        [ "$ROLE" = server ] || die "--dashboard-addr is only valid for the server"
        DASHBOARD_ADDR="$2"
        DASHBOARD_ENABLED=1
        shift 2
        ;;
      --dashboard-port)
        [ "$#" -ge 2 ] || die "--dashboard-port requires a value"
        [ "$ROLE" = server ] || die "--dashboard-port is only valid for the server"
        DASHBOARD_PORT="$2"
        DASHBOARD_ENABLED=1
        shift 2
        ;;
      --dashboard-user)
        [ "$#" -ge 2 ] || die "--dashboard-user requires a value"
        [ "$ROLE" = server ] || die "--dashboard-user is only valid for the server"
        DASHBOARD_USER="$2"
        DASHBOARD_ENABLED=1
        shift 2
        ;;
      --dashboard-password)
        [ "$#" -ge 2 ] || die "--dashboard-password requires a value"
        [ "$ROLE" = server ] || die "--dashboard-password is only valid for the server"
        DASHBOARD_PASSWORD="$2"
        DASHBOARD_ENABLED=1
        shift 2
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        die "Unknown option: $1"
        ;;
    esac
  done
}

require_root() {
  if [ "$(id -u)" -ne 0 ] && [ "${ORBIEN_DRY_RUN:-0}" != 1 ]; then
    die "Run ${PROGRAM_NAME} with sudo or as root"
  fi
}

validate_inputs() {
  if [ -n "$DIR" ]; then
    case "$DIR" in
      /*) ;;
      *) die "--dir must be an absolute path" ;;
    esac
    case "$DIR" in
      *[!A-Za-z0-9._/-]*) die "--dir may only contain letters, digits, dot, underscore, slash, and hyphen" ;;
    esac
  fi
  if [ -n "$DASHBOARD_PORT" ]; then
    case "$DASHBOARD_PORT" in
      *[!0-9]*) die "--dashboard-port must be numeric" ;;
    esac
  fi
  if [ -n "$PACKAGE" ]; then
    case "$PACKAGE" in
      /*) ;;
      *) PACKAGE="$(pwd)/$PACKAGE" ;;
    esac
  fi
  case "${ORBIEN_START_TIMEOUT:-15}" in
    ''|*[!0-9]*) die "ORBIEN_START_TIMEOUT must be numeric" ;;
  esac
  if [ "$PLATFORM_OS" = linux ]; then
    for cmd in curl tar systemctl; do
      command -v "$cmd" >/dev/null 2>&1 || die "Missing required command: $cmd"
    done
  else
    for cmd in curl tar launchctl; do
      command -v "$cmd" >/dev/null 2>&1 || die "Missing required command: $cmd"
    done
  fi
}

detect_platform() {
  local os arch libc
  os="${ORBIEN_OS:-$(uname -s)}"
  case "$os" in
    Linux|linux) PLATFORM_OS="linux" ;;
    Darwin|darwin) PLATFORM_OS="darwin" ;;
    *) die "Unsupported OS: $os (expected Linux or macOS)" ;;
  esac

  arch="${ORBIEN_ARCH:-$(uname -m)}"
  case "$arch" in
    x86_64|amd64) PLATFORM_ARCH="amd64" ;;
    arm64|aarch64) PLATFORM_ARCH="arm64" ;;
    *) die "Unsupported architecture: $arch (expected x86_64/amd64 or arm64/aarch64)" ;;
  esac

  PLATFORM_LIBC=""
  if [ "$PLATFORM_OS" = linux ]; then
    libc="${ORBIEN_LIBC:-}"
    if [ -z "$libc" ]; then
      if ls /lib/ld-musl-*.so.1 >/dev/null 2>&1 || { command -v ldd >/dev/null 2>&1 && ldd --version 2>&1 | grep -qi musl; }; then
        libc="musl"
      else
        libc="gnu"
      fi
    fi
    case "$libc" in
      gnu|musl) PLATFORM_LIBC="$libc" ;;
      *) die "ORBIEN_LIBC must be either gnu or musl" ;;
    esac
  fi
}

setup_role() {
  case "$ROLE" in
    client)
      BIN_NAME="orbien"
      CONFIG_NAME="orbien.toml"
      SERVICE_NAME="orbien"
      LABEL="com.orbien.client"
      DEFAULT_CONFIG_DIR="/etc/orbien"
      DEFAULT_LOG_DIR="/var/log/orbien"
      LABEL_DESC="client"
      ;;
    server)
      BIN_NAME="orbien-server"
      CONFIG_NAME="orbien-server.toml"
      SERVICE_NAME="orbien-server"
      LABEL="com.orbien.server"
      DEFAULT_CONFIG_DIR="/etc/orbien-server"
      DEFAULT_LOG_DIR="/var/log/orbien-server"
      LABEL_DESC="server"
      ;;
  esac
  if [ -n "$DIR" ]; then
    BIN_DIR="$DIR"
    CONFIG_DIR="$DIR"
    LOG_DIR="$DIR/logs"
  else
    BIN_DIR="/usr/local/bin"
    CONFIG_DIR="$DEFAULT_CONFIG_DIR"
    LOG_DIR="$DEFAULT_LOG_DIR"
  fi
  BIN_PATH="$BIN_DIR/$BIN_NAME"
  CONFIG_PATH="$CONFIG_DIR/$CONFIG_NAME"
  VERSION_FILE="$CONFIG_DIR/VERSION"
  BACKUP_ROOT="$CONFIG_DIR/backups"
  if [ "$PLATFORM_OS" = linux ]; then
    SERVICE_FILE="/etc/systemd/system/${SERVICE_NAME}.service"
    FILE_GROUP="root"
  else
    SERVICE_FILE="/Library/LaunchDaemons/${LABEL}.plist"
    FILE_GROUP="wheel"
  fi
}

normalize_version() {
  local version="$1"
  case "$version" in
    v*) printf '%s\n' "${version#v}" ;;
    *) printf '%s\n' "$version" ;;
  esac
}

build_asset_name() {
  local version="$1" suffix
  if [ "$PLATFORM_OS" = linux ]; then
    suffix="_${PLATFORM_ARCH}_${PLATFORM_LIBC}"
  else
    suffix="_${PLATFORM_ARCH}"
  fi
  if [ "$ROLE" = server ]; then
    printf 'orbien-server_%s_%s%s.tar.gz\n' "$version" "$PLATFORM_OS" "$suffix"
  else
    printf 'orbien_%s_%s%s.tar.gz\n' "$version" "$PLATFORM_OS" "$suffix"
  fi
}

version_from_package() {
  local name version
  name="$(basename -- "$1")"
  case "$name" in
    orbien-server_*) version="${name#orbien-server_}" ;;
    orbien_*) version="${name#orbien_}" ;;
    *) return 1 ;;
  esac
  version="${version%%_*}"
  case "$version" in
    ''|*[!0-9A-Za-z._-]*) return 1 ;;
  esac
  printf '%s\n' "$version"
}

fetch_release_json() {
  local tag="$1" url
  local headers=(-H 'Accept: application/vnd.github+json' -H 'User-Agent: orbien-install-script')
  if [ "$tag" = latest ]; then
    url="https://api.github.com/repos/${REPO}/releases/latest"
  else
    url="https://api.github.com/repos/${REPO}/releases/tags/v${tag}"
  fi
  if [ -n "${GITHUB_TOKEN:-}" ]; then
    headers[${#headers[@]}]=-H
    headers[${#headers[@]}]="Authorization: Bearer ${GITHUB_TOKEN}"
  fi
  if ! curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 30 "${headers[@]}" "$url"; then
    return 4
  fi
}

json_string_field() {
  # Extract the first JSON string value for a key, tolerating escaped characters.
  local key="$1"
  LC_ALL=C sed -n 's/.*"'"$key"'"[[:space:]]*:[[:space:]]*"\([^"\\]*\(\\.[^"\\]*\)*\)".*/\1/p' \
    | head -n 1 \
    | sed -e 's/\\//g'
}

find_python() {
  # ORBIEN_NO_PYTHON=1 forces the pure shell fallback; --self-test uses it.
  if [ "${ORBIEN_NO_PYTHON:-0}" = 1 ]; then
    return 1
  fi
  if command -v python3 >/dev/null 2>&1; then
    printf 'python3\n'
  elif command -v python >/dev/null 2>&1; then
    printf 'python\n'
  else
    return 1
  fi
}

parse_release_tag() {
  local tag
  tag="$(json_string_field tag_name)"
  [ -n "$tag" ] || return 0
  normalize_version "$tag"
}

parse_json_asset_field() {
  # Print a string field from the JSON object that declares the given asset
  # name. Position based, so it works on the single-line GitHub API payload
  # without python, jq, or pretty-printed JSON.
  local asset="$1" key="$2"
  LC_ALL=C awk -v asset="$asset" -v key="$key" '
    function string_value(window, key,    p, rest, q) {
      p = index(window, "\"" key "\":")
      if (p == 0) return ""
      rest = substr(window, p + length(key) + 3)
      sub(/^[[:space:]]*/, "", rest)
      if (substr(rest, 1, 1) != "\"") return ""
      rest = substr(rest, 2)
      q = index(rest, "\"")
      if (q == 0) return ""
      return substr(rest, 1, q - 1)
    }
    {
      doc = $0
      start = index(doc, "\"name\":\"" asset "\"")
      if (start == 0) start = index(doc, "\"name\": \"" asset "\"")
      if (start == 0) exit 3
      rest = substr(doc, start + 1)
      # Limit the search to this asset object so a later asset cannot leak in.
      boundary = index(rest, "\"name\":")
      if (boundary == 0) boundary = length(rest) + 1
      window = substr(rest, 1, boundary - 1)
      print string_value(window, key)
      exit
    }
  '
}

parse_release_asset() {
  local py input url digest
  input="$(cat)"
  if py="$(find_python)"; then
    printf '%s\n' "$input" | "$py" -c '
import json, sys
target = sys.argv[1]
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(2)
asset = next((item for item in (data.get("assets") or []) if item.get("name") == target), None)
if asset is None:
    sys.exit(3)
print(asset.get("browser_download_url") or "")
print(str(asset.get("digest") or "").replace("sha256:", "", 1))
' "$1"
    return
  fi

  url="$(printf '%s\n' "$input" | tr -d '\n' | parse_json_asset_field "$1" browser_download_url || true)"
  [ -n "$url" ] || return 3
  digest="$(printf '%s\n' "$input" | tr -d '\n' | parse_json_asset_field "$1" digest || true)"
  printf '%s\n' "$url"
  printf '%s\n' "${digest#sha256:}"
}

resolve_latest_tag_from_redirect() {
  local tag
  tag="$(curl -fsSL --retry 3 --connect-timeout 15 -o /dev/null -w '%{url_effective}' "https://github.com/${REPO}/releases/latest" || true)"
  tag="${tag##*/}"
  case "$tag" in
    v[0-9]*) normalize_version "$tag" ;;
    *) return 1 ;;
  esac
}

resolve_source() {
  local release_json parsed
  release_json=""
  ASSET_URL=""
  ASSET_DIGEST=""
  RESOLVED_VERSION=""

  if [ -n "$PACKAGE" ]; then
    [ -f "$PACKAGE" ] || die "Package not found: $PACKAGE"
    ASSET_NAME="$(basename -- "$PACKAGE")"
    case "$ASSET_NAME" in
      *.tar.gz|*.tgz) ;;
      *) die "Local package must be a .tar.gz or .tgz archive" ;;
    esac
    if [ "$ROLE" = server ] && [ "${ASSET_NAME#orbien-server_}" = "$ASSET_NAME" ]; then
      die "Server package name must start with orbien-server_: $ASSET_NAME"
    fi
    if [ "$ROLE" = client ] && [ "${ASSET_NAME#orbien_}" = "$ASSET_NAME" ]; then
      die "Client package name must start with orbien_: $ASSET_NAME"
    fi
    if [ "$VERSION" = latest ]; then
      RESOLVED_VERSION="$(version_from_package "$ASSET_NAME" || true)"
      [ -n "$RESOLVED_VERSION" ] || RESOLVED_VERSION="unknown"
    else
      RESOLVED_VERSION="$(normalize_version "$VERSION")"
    fi
    return 0
  fi

  if [ "$VERSION" = latest ]; then
    release_json="$(fetch_release_json latest)" || release_json=""
  else
    release_json="$(fetch_release_json "$(normalize_version "$VERSION")")" || release_json=""
  fi

  if [ "$VERSION" = latest ]; then
    if [ -n "$release_json" ]; then
      RESOLVED_VERSION="$(printf '%s' "$release_json" | parse_release_tag || true)"
    fi
    if [ -z "${RESOLVED_VERSION:-}" ]; then
      RESOLVED_VERSION="$(resolve_latest_tag_from_redirect || true)"
    fi
    [ -n "${RESOLVED_VERSION:-}" ] || die "Unable to resolve the latest Orbien version; check connectivity or pass --version"
  else
    RESOLVED_VERSION="$(normalize_version "$VERSION")"
  fi

  case "$RESOLVED_VERSION" in
    ''|*[!0-9A-Za-z._-]*) die "Invalid version: $RESOLVED_VERSION" ;;
  esac

  ASSET_NAME="$(build_asset_name "$RESOLVED_VERSION")"
  if [ -n "$release_json" ]; then
    parsed="$(printf '%s\n' "$release_json" | parse_release_asset "$ASSET_NAME" || true)"
    ASSET_URL="$(printf '%s\n' "$parsed" | sed -n '1p')"
    ASSET_DIGEST="$(printf '%s\n' "$parsed" | sed -n '2p')"
  fi
  if [ -z "$ASSET_URL" ]; then
    ASSET_URL="https://github.com/${REPO}/releases/download/v${RESOLVED_VERSION}/${ASSET_NAME}"
  fi
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    return 1
  fi
}

verify_checksum() {
  local file="$1" expected actual
  expected="${EXPECTED_SHA256:-${ASSET_DIGEST:-}}"
  if [ "$VERIFY" -eq 0 ]; then
    info "SHA256 verification skipped"
    return 0
  fi
  if [ -z "$expected" ]; then
    if [ -n "$PACKAGE" ]; then
      warn "Local package has no SHA256 digest; skipping verification (use --sha256 to provide one)"
      return 0
    fi
    die "Unable to obtain the official SHA256 digest; check connectivity, set GITHUB_TOKEN, pass --sha256, or use --no-verify for a trusted package"
  fi
  expected="${expected#sha256:}"
  case "$expected" in
    *[!0-9A-Fa-f]*) die "Invalid SHA256 digest format" ;;
  esac
  [ "${#expected}" -eq 64 ] || die "SHA256 digest must contain exactly 64 hexadecimal characters"
  actual="$(sha256_of "$file" || true)"
  [ -n "$actual" ] || die "Missing sha256sum or shasum; cannot verify the package"
  if [ "$(printf '%s' "$actual" | tr 'A-F' 'a-f')" != "$(printf '%s' "$expected" | tr 'A-F' 'a-f')" ]; then
    die "SHA256 verification failed: $file"
  fi
  info "SHA256 verification passed"
}

current_version() {
  if [ -f "$VERSION_FILE" ]; then
    sed -n 's/^version=//p' "$VERSION_FILE" | head -n 1
  fi
}

prepare_layout() {
  if [ "${ORBIEN_DRY_RUN:-0}" = 1 ]; then
    mkdir -p "$CONFIG_DIR" "$BIN_DIR"
    return 0
  fi
  mkdir -p "$CONFIG_DIR" "$BACKUP_ROOT" "$LOG_DIR" "$BIN_DIR"
  chown root:"$FILE_GROUP" "$CONFIG_DIR"
  chown root:root "$BACKUP_ROOT"
  chown root:"$FILE_GROUP" "$LOG_DIR"
  chmod 0755 "$CONFIG_DIR"
  chmod 0700 "$BACKUP_ROOT"
  chmod 0750 "$LOG_DIR"
}

install_root_file() {
  local src="$1" dest="$2" mode="$3" tmp
  tmp="${dest}.orbien-new.$$"
  cp "$src" "$tmp"
  chmod "$mode" "$tmp"
  chown "root:${FILE_GROUP}" "$tmp"
  mv -f "$tmp" "$dest"
  if command -v restorecon >/dev/null 2>&1; then
    restorecon "$dest" >/dev/null 2>&1 || true
  fi
}

toml_escape() {
  printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}

random_hex() {
  local bytes="${1:-16}"
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex "$bytes"
  else
    od -An -N"$bytes" -tx1 /dev/urandom | tr -d ' \n'
  fi
}

write_client_config() {
  if [ -f "$CONFIG_PATH" ] && [ "$FORCE_CONFIG" -ne 1 ]; then
    info "Keeping existing config $CONFIG_PATH"
    return 0
  fi
  {
    printf 'server = "%s"\n\n' "$(toml_escape "$CLIENT_SERVER")"
    if [ -n "$CLIENT_TOKEN" ]; then
      printf '[auth]\n'
      printf 'token = "%s"\n\n' "$(toml_escape "$CLIENT_TOKEN")"
    else
      printf '# [auth]\n'
      printf '# token = "YOUR_TOKEN"\n\n'
    fi
    cat <<'EOF'
# [[tunnels]]
# name = "ssh"
# protocol = "tcp"
# service = "127.0.0.1:22"
# remotePort = 9000
EOF
  } > "$CONFIG_PATH.tmp"
  if [ "${ORBIEN_DRY_RUN:-0}" = 1 ]; then
    chmod 0640 "$CONFIG_PATH.tmp"
    mv -f "$CONFIG_PATH.tmp" "$CONFIG_PATH"
  else
    install_root_file "$CONFIG_PATH.tmp" "$CONFIG_PATH" 0640
    rm -f "$CONFIG_PATH.tmp"
  fi
  info "Generated client config $CONFIG_PATH"
}

write_server_config() {
  local token="" password="" dash_addr dash_port dash_user
  if [ -f "$CONFIG_PATH" ] && [ "$FORCE_CONFIG" -ne 1 ]; then
    info "Keeping existing config $CONFIG_PATH"
    return 0
  fi
  if [ "$AUTH_ENABLED" -eq 1 ]; then
    token="$SERVER_TOKEN"
    [ -n "$token" ] || token="$(random_hex 32)"
  fi
  if [ "$DASHBOARD_ENABLED" -eq 1 ]; then
    dash_addr="${DASHBOARD_ADDR:-127.0.0.1}"
    dash_port="${DASHBOARD_PORT:-8020}"
    dash_user="${DASHBOARD_USER:-admin}"
    password="$DASHBOARD_PASSWORD"
    [ -n "$password" ] || password="$(random_hex 16)"
  fi
  {
    printf 'listen = "%s"\n\n' "$(toml_escape "$SERVER_LISTEN")"
    printf '# httpGwPort = 80\n'
    printf '# httpsGwPort = 443\n'
    printf '# rootDomain = "example.com"\n\n'
    if [ "$AUTH_ENABLED" -eq 1 ]; then
      printf '[auth]\n'
      printf 'token = "%s"\n\n' "$(toml_escape "$token")"
    else
      printf '# [auth]\n'
      printf '# token = "YOUR_TOKEN"\n\n'
    fi
    if [ "$DASHBOARD_ENABLED" -eq 1 ]; then
      printf '[dashboard]\n'
      printf 'addr = "%s"\n' "$(toml_escape "$dash_addr")"
      printf 'port = %s\n' "$dash_port"
      printf 'user = "%s"\n' "$(toml_escape "$dash_user")"
      printf 'password = "%s"\n' "$(toml_escape "$password")"
    else
      printf '# [dashboard]\n'
      printf '# addr = "127.0.0.1"\n'
      printf '# port = 8020\n'
      printf '# user = "admin"\n'
      printf '# password = "CHANGE_ME"\n'
    fi
  } > "$CONFIG_PATH.tmp"
  if [ "${ORBIEN_DRY_RUN:-0}" = 1 ]; then
    chmod 0640 "$CONFIG_PATH.tmp"
    mv -f "$CONFIG_PATH.tmp" "$CONFIG_PATH"
  else
    install_root_file "$CONFIG_PATH.tmp" "$CONFIG_PATH" 0640
    rm -f "$CONFIG_PATH.tmp"
  fi
  info "Generated server config $CONFIG_PATH"
  if [ "$AUTH_ENABLED" -eq 1 ]; then
    info "Server auth token: $token"
  else
    info "Authentication disabled (pass --auth or --token to enable)"
  fi
  if [ "$DASHBOARD_ENABLED" -eq 1 ]; then
    info "Dashboard username: $dash_user"
    info "Dashboard password: $password"
  else
    info "Dashboard disabled (pass --dashboard-port or another --dashboard-* option to enable)"
  fi
  warn "Store these credentials securely; config permissions are root:${FILE_GROUP} 0640"
}

write_systemd_service() {
  if [ "${ORBIEN_DRY_RUN:-0}" = 1 ]; then
    info "[dry-run] Would write systemd unit $SERVICE_FILE"
    return 0
  fi
  {
    printf '[Unit]\n'
    printf 'Description=Orbien %s\n' "$LABEL_DESC"
    printf 'After=network.target syslog.target\n'
    printf 'Wants=network.target\n'
    printf '\n[Service]\n'
    printf 'Type=simple\n'
    # printf 'User=%s\n' "$SERVICE_USER"        # set ORBIEN_SERVICE_USER and create the user first
    # printf 'Group=%s\n' "$SERVICE_USER"
    # printf 'WorkingDirectory=%s\n' "$CONFIG_DIR"
    printf 'ExecStart=%s -c %s\n' "$BIN_PATH" "$CONFIG_PATH"
    # printf 'Restart=on-failure\n'
    # printf 'RestartSec=3\n'
    # printf 'LimitNOFILE=1048576\n'
    # printf 'UMask=0077\n'
    # printf 'NoNewPrivileges=true\n'
    # printf 'PrivateTmp=true\n'
    # printf 'ProtectSystem=full\n'
    # printf 'ProtectHome=true\n'
    # if [ "$ROLE" = server ]; then
    #   printf 'AmbientCapabilities=CAP_NET_BIND_SERVICE\n'
    #   printf 'CapabilityBoundingSet=CAP_NET_BIND_SERVICE\n'
    # fi
    printf '\n[Install]\n'
    printf 'WantedBy=multi-user.target\n'
  } > "$SERVICE_FILE.tmp"
  chmod 0644 "$SERVICE_FILE.tmp"
  mv -f "$SERVICE_FILE.tmp" "$SERVICE_FILE"
  if command -v systemctl >/dev/null 2>&1; then
    systemctl daemon-reload
  fi
}

write_launchd_service() {
  if [ "${ORBIEN_DRY_RUN:-0}" = 1 ]; then
    info "[dry-run] Would write launchd service $SERVICE_FILE"
    return 0
  fi
  {
    printf '<?xml version="1.0" encoding="UTF-8"?>\n'
    printf '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n'
    printf '<plist version="1.0">\n'
    printf '<dict>\n'
    printf '  <key>Label</key>\n  <string>%s</string>\n' "$LABEL"
    printf '  <key>ProgramArguments</key>\n  <array>\n'
    printf '    <string>%s</string>\n    <string>-c</string>\n    <string>%s</string>\n' "$BIN_PATH" "$CONFIG_PATH"
    printf '  </array>\n'
    printf '  <key>WorkingDirectory</key>\n  <string>%s</string>\n' "$CONFIG_DIR"
    printf '  <key>RunAtLoad</key>\n  <true/>\n'
    printf '  <key>KeepAlive</key>\n  <true/>\n'
    printf '  <key>ThrottleInterval</key>\n  <integer>3</integer>\n'
    printf '  <key>StandardOutPath</key>\n  <string>%s/stdout.log</string>\n' "$LOG_DIR"
    printf '  <key>StandardErrorPath</key>\n  <string>%s/stderr.log</string>\n' "$LOG_DIR"
    printf '</dict>\n'
    printf '</plist>\n'
  } > "$SERVICE_FILE.tmp"
  chmod 0644 "$SERVICE_FILE.tmp"
  chown root:wheel "$SERVICE_FILE.tmp"
  mv -f "$SERVICE_FILE.tmp" "$SERVICE_FILE"
}

write_service_definition() {
  if [ "$PLATFORM_OS" = linux ]; then
    write_systemd_service
  else
    write_launchd_service
  fi
}

wait_systemd_active() {
  local timeout="${ORBIEN_START_TIMEOUT:-15}" i=0
  while [ "$i" -lt "$timeout" ]; do
    if systemctl is-active --quiet "$SERVICE_NAME"; then
      return 0
    fi
    sleep 1
    i=$((i + 1))
  done
  return 1
}

wait_launchd_running() {
  local timeout="${ORBIEN_START_TIMEOUT:-15}" i=0
  while [ "$i" -lt "$timeout" ]; do
    if pgrep -f "$BIN_PATH" >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
    i=$((i + 1))
  done
  return 1
}

service_restart() {
  if [ "${ORBIEN_DRY_RUN:-0}" = 1 ]; then
    info "[dry-run] Skipping service restart"
    return 0
  fi
  if [ "$PLATFORM_OS" = linux ]; then
    command -v systemctl >/dev/null 2>&1 || return 1
    systemctl enable "$SERVICE_NAME" >/dev/null 2>&1 || true
    systemctl restart "$SERVICE_NAME" || return 1
    wait_systemd_active
  else
    launchctl bootout "system/$LABEL" >/dev/null 2>&1 || true
    launchctl bootstrap system "$SERVICE_FILE" || return 1
    launchctl enable "system/$LABEL" >/dev/null 2>&1 || true
    wait_launchd_running
  fi
}

service_stop() {
  if [ "$PLATFORM_OS" = linux ]; then
    command -v systemctl >/dev/null 2>&1 || return 0
    [ "${ORBIEN_DRY_RUN:-0}" = 1 ] && return 0
    systemctl stop "$SERVICE_NAME" >/dev/null 2>&1 || true
  else
    launchctl bootout "system/$LABEL" >/dev/null 2>&1 || launchctl unload -w "$SERVICE_FILE" >/dev/null 2>&1 || true
  fi
}

service_status_hint() {
  if [ "$PLATFORM_OS" = linux ]; then
    printf '  systemctl status %s\n' "$SERVICE_NAME"
    printf '  journalctl -u %s -f\n' "$SERVICE_NAME"
  else
    printf '  launchctl print system/%s\n' "$LABEL"
    printf '  tail -f %s/stderr.log\n' "$LOG_DIR"
  fi
}

backup_current() {
  if [ "${ORBIEN_DRY_RUN:-0}" = 1 ]; then
    BACKUP_BIN=""
    return 0
  fi
  BACKUP_DIR="$BACKUP_ROOT/$(date -u '+%Y%m%dT%H%M%SZ')"
  BACKUP_BIN=""
  mkdir -p "$BACKUP_DIR"
  chmod 0700 "$BACKUP_DIR"
  if [ -f "$BIN_PATH" ]; then
    cp -p "$BIN_PATH" "$BACKUP_DIR/$BIN_NAME"
    BACKUP_BIN="$BACKUP_DIR/$BIN_NAME"
  fi
  if [ -f "$CONFIG_PATH" ]; then
    cp -p "$CONFIG_PATH" "$BACKUP_DIR/$CONFIG_NAME"
  fi
  if [ -f "$SERVICE_FILE" ]; then
    cp -p "$SERVICE_FILE" "$BACKUP_DIR/$(basename -- "$SERVICE_FILE")"
  fi
  if [ -f "$VERSION_FILE" ]; then
    cp -p "$VERSION_FILE" "$BACKUP_DIR/VERSION"
  fi
  chmod 0700 "$BACKUP_DIR" 2>/dev/null || true
  info "Backed up current installation to $BACKUP_DIR"
}

download_package() {
  local dest="$TMP_DIR/$ASSET_NAME"
  if [ -n "$PACKAGE" ]; then
    cp "$PACKAGE" "$dest"
    info "Using local package $PACKAGE" >&2
  else
    info "Downloading $ASSET_URL" >&2
    curl -fL --retry 4 --retry-delay 2 --connect-timeout 20 --progress-bar -o "$dest" "$ASSET_URL" >&2 || die "Download failed: $ASSET_URL"
  fi
  verify_checksum "$dest" >&2
  DOWNLOADED_ARCHIVE="$dest"
}

extract_binary() {
  local archive="$1" extracted
  extracted="$TMP_DIR/extract"
  mkdir -p "$extracted"
  tar -xzf "$archive" -C "$extracted" || die "Failed to extract archive: $archive"
  local found
  found="$(find "$extracted" -type f -name "$BIN_NAME" -print | head -n 1)"
  [ -n "$found" ] || die "Archive does not contain $BIN_NAME"
  printf '%s\n' "$found"
}

validate_binary_config() {
  local candidate="$1"
  if [ "$ROLE" = client ]; then
    if ! "$candidate" verify -c "$CONFIG_PATH" >/dev/null 2>&1; then
      warn "Client config validation failed: $CONFIG_PATH"
      return 1
    fi
    info "Client config validation passed"
  else
    if ! "$candidate" -h >/dev/null 2>&1; then
      warn "Server binary is not executable"
      return 1
    fi
  fi
}

check_binary_exec() {
  local candidate="$1"
  "$candidate" -h >/dev/null 2>&1 || die "Downloaded $BIN_NAME cannot run on this platform; check the architecture or libc variant"
}

write_version_file() {
  local version="$1"
  if [ "${ORBIEN_DRY_RUN:-0}" = 1 ]; then
    return 0
  fi
  {
    printf 'role=%s\n' "$ROLE"
    printf 'version=%s\n' "$version"
    printf 'asset=%s\n' "${ASSET_NAME:-}"
    printf 'installed_at=%s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  } > "$VERSION_FILE.tmp"
  install_root_file "$VERSION_FILE.tmp" "$VERSION_FILE" 0644
  rm -f "$VERSION_FILE.tmp"
}

install_binary() {
  local src="$1" tmp
  if [ "${ORBIEN_DRY_RUN:-0}" = 1 ]; then
    info "[dry-run] Would install binary $src -> $BIN_PATH"
    return 0
  fi
  tmp="${BIN_PATH}.orbien-new.$$"
  cp "$src" "$tmp"
  chmod 0755 "$tmp"
  chown "root:${FILE_GROUP}" "$tmp"
  if command -v restorecon >/dev/null 2>&1; then
    restorecon "$tmp" >/dev/null 2>&1 || true
  fi
  mv -f "$tmp" "$BIN_PATH"
}

rollback() {
  warn "Startup failed; attempting rollback to the previous version"
  service_stop
  if [ -n "${BACKUP_BIN:-}" ] && [ -f "${BACKUP_BIN}" ]; then
    cp -p "$BACKUP_BIN" "$BIN_PATH"
    chmod 0755 "$BIN_PATH"
    if [ -f "$BACKUP_DIR/$CONFIG_NAME" ]; then
      cp -p "$BACKUP_DIR/$CONFIG_NAME" "$CONFIG_PATH"
    fi
    if [ -f "$BACKUP_DIR/VERSION" ]; then
      cp -p "$BACKUP_DIR/VERSION" "$VERSION_FILE"
    fi
    if [ -f "$BACKUP_DIR/$(basename -- "$SERVICE_FILE")" ]; then
      cp -p "$BACKUP_DIR/$(basename -- "$SERVICE_FILE")" "$SERVICE_FILE"
      if [ "$PLATFORM_OS" = linux ]; then
        systemctl daemon-reload
      fi
    fi
    if service_restart; then
      warn "Rollback completed and the previous version is running"
    else
      warn "Service is still not running after rollback; inspect the logs"
    fi
  else
    warn "No previous binary available for rollback"
  fi
  printf 'Check status with:\n'
  service_status_hint
}

perform_install() {
  local candidate old_version
  old_version="$(current_version || true)"

  # [ "$MODE" = update ] &&
  if [ "$FORCE" -ne 1 ] && [ -n "$old_version" ] && [ "$VERSION" != latest ] && [ "$old_version" = "$(normalize_version "$VERSION")" ]; then
    info "Version $old_version is already installed; nothing to do (use --force to reinstall)"
    return 0
  fi

  info "Target: Orbien ${ROLE}"
  info "Platform: ${PLATFORM_OS}/${PLATFORM_ARCH}${PLATFORM_LIBC:+/$PLATFORM_LIBC}"
  resolve_source
  # [ "$MODE" = update ] &&
  if [ "$FORCE" -ne 1 ] && [ -n "$old_version" ] && [ "$old_version" = "$RESOLVED_VERSION" ]; then
    info "Version $old_version is already installed; nothing to do (use --force to reinstall)"
    return 0
  fi
  info "Version: $RESOLVED_VERSION"
  info "Package: ${ASSET_NAME}"

  download_package
  candidate="$(extract_binary "$DOWNLOADED_ARCHIVE")"
  chmod 0755 "$candidate"
  check_binary_exec "$candidate"

  backup_current
  prepare_layout
  install_binary "$candidate"
  if [ "$ROLE" = client ]; then
    write_client_config
  else
    write_server_config
  fi
  write_service_definition
  if ! validate_binary_config "$candidate"; then
    rollback
    die "Config validation failed; rollback attempted"
  fi
  write_version_file "$RESOLVED_VERSION"

  if [ "$START" -eq 1 ]; then
    if ! service_restart; then
      rollback
      die "Service failed to start"
    fi
    if [ "${ORBIEN_DRY_RUN:-0}" = 1 ]; then
      info "[dry-run] Startup workflow validated"
    else
      info "Service started: $SERVICE_NAME"
    fi
  else
  info "Service start skipped; start it manually with:"
    if [ "${ORBIEN_DRY_RUN:-0}" = 1 ]; then
      info "[dry-run] Skipping service start"
    elif [ "$PLATFORM_OS" = linux ]; then
      systemctl start "$SERVICE_NAME"
    else
      launchctl bootstrap system "$SERVICE_FILE"
    fi
  fi

  info "Installation complete: $BIN_PATH (version $RESOLVED_VERSION)"
  printf 'Check status with:\n'
  service_status_hint
}

self_test() {
  local failures=0

  check() {
    local name="$1" expected="$2" actual="$3"
    if [ "$expected" = "$actual" ]; then
      printf 'ok   %s\n' "$name"
    else
      printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$name" "$expected" "$actual" >&2
      failures=$((failures + 1))
    fi
  }

  check "normalize v prefix" "3.10.0" "$(normalize_version v3.10.0)"
  check "normalize plain" "3.10.0" "$(normalize_version 3.10.0)"

  PLATFORM_OS=linux PLATFORM_ARCH=amd64 PLATFORM_LIBC=gnu ROLE=client
  check "linux client asset" "orbien_3.10.0_linux_amd64_gnu.tar.gz" "$(build_asset_name 3.10.0)"
  ROLE=server
  check "linux server asset" "orbien-server_3.10.0_linux_amd64_gnu.tar.gz" "$(build_asset_name 3.10.0)"

  PLATFORM_ARCH=arm64 PLATFORM_LIBC=musl
  check "linux arm64 musl server asset" "orbien-server_3.10.0_linux_arm64_musl.tar.gz" "$(build_asset_name 3.10.0)"

  PLATFORM_OS=darwin PLATFORM_ARCH=arm64 PLATFORM_LIBC= ROLE=client
  check "darwin client asset" "orbien_3.10.0_darwin_arm64.tar.gz" "$(build_asset_name 3.10.0)"
  ROLE=server
  check "darwin server asset" "orbien-server_3.10.0_darwin_arm64.tar.gz" "$(build_asset_name 3.10.0)"

  check "version from client package" "3.10.0" "$(version_from_package orbien_3.10.0_linux_amd64_gnu.tar.gz)"
  check "version from server package" "3.10.0" "$(version_from_package orbien-server_3.10.0_darwin_arm64.tar.gz)"
  if version_from_package unrelated.tar.gz >/dev/null 2>&1; then
    check "reject unrelated package" "failure" "success"
  else
    check "reject unrelated package" "failure" "failure"
  fi

  local release_fixture expected_asset
  release_fixture='{"tag_name":"v3.10.0","assets":[{"name":"orbien-server_3.10.0_linux_amd64_gnu.tar.gz","digest":"sha256:d91ae558c3000bd18eb1c15c85ddc1772e5fb4cff2cc123cada19cb0f09a1ad5","browser_download_url":"https://example.invalid/server.tar.gz"}]}'
  check "parse release tag" "3.10.0" "$(printf '%s\n' "$release_fixture" | parse_release_tag)"
  expected_asset="$(
    printf 'https://example.invalid/server.tar.gz\n'
    printf 'd91ae558c3000bd18eb1c15c85ddc1772e5fb4cff2cc123cada19cb0f09a1ad5\n'
  )"
  check "parse release asset" "$expected_asset" "$(printf '%s\n' "$release_fixture" | parse_release_asset orbien-server_3.10.0_linux_amd64_gnu.tar.gz)"
  check "parse release asset (no python)" "$expected_asset" \
    "$(printf '%s\n' "$release_fixture" | (ORBIEN_NO_PYTHON=1; parse_release_asset orbien-server_3.10.0_linux_amd64_gnu.tar.gz))"
  if printf '{"assets":[]}' | parse_release_asset orbien-server_3.10.0_linux_amd64_gnu.tar.gz >/dev/null 2>&1; then
    check "reject missing release asset" "failure" "success"
  else
    check "reject missing release asset" "failure" "failure"
  fi

  if ( parse_args server client ) >/dev/null 2>&1; then
    check "reject reversed argument order" "failure" "success"
  else
    check "reject reversed argument order" "failure" "failure"
  fi

  if ( parse_args server install ) >/dev/null 2>&1; then
    check "accept client|server install|update order" "success" "success"
  else
    check "accept client|server install|update order" "success" "failure"
  fi

  if ( DIR=""; parse_args server install --dir /tmp/orbien-test >/dev/null 2>&1; [ "$DIR" = /tmp/orbien-test ] ); then
    check "accept --dir" "success" "success"
  else
    check "accept --dir" "success" "failure"
  fi

  if ( ROLE=server; PLATFORM_OS=linux; DIR=""; DASHBOARD_ENABLED=0; setup_role; \
       [ "$BIN_PATH" = /usr/local/bin/orbien-server ] && [ "$CONFIG_PATH" = /etc/orbien-server/orbien-server.toml ] ); then
    check "default server dirs" "success" "success"
  else
    check "default server dirs" "success" "failure"
  fi

  if ( ROLE=client; PLATFORM_OS=linux; DIR=""; setup_role; \
       [ "$BIN_PATH" = /usr/local/bin/orbien ] && [ "$CONFIG_PATH" = /etc/orbien/orbien.toml ] ); then
    check "default client dirs" "success" "success"
  else
    check "default client dirs" "success" "failure"
  fi

  if ( ROLE=server; PLATFORM_OS=linux; DIR=/opt/x; setup_role; \
       [ "$BIN_PATH" = /opt/x/orbien-server ] && [ "$CONFIG_PATH" = /opt/x/orbien-server.toml ] ); then
    check "--dir uses one dir for binary and config" "success" "success"
  else
    check "--dir uses one dir for binary and config" "success" "failure"
  fi

  if ( ROLE=server; AUTH_ENABLED=0; SERVER_TOKEN=; parse_args server install --auth >/dev/null 2>&1; [ "$AUTH_ENABLED" -eq 1 ] ); then
    check "--auth enables auth" "success" "success"
  else
    check "--auth enables auth" "success" "failure"
  fi

  if ( ROLE=server; AUTH_ENABLED=0; parse_args server install --token secret >/dev/null 2>&1; \
       [ "$AUTH_ENABLED" -eq 1 ] && [ "$SERVER_TOKEN" = secret ] ); then
    check "--token enables auth and sets token" "success" "success"
  else
    check "--token enables auth and sets token" "success" "failure"
  fi

  if ( ROLE=server; DASHBOARD_ENABLED=0; parse_args server install --dashboard-port 9000 >/dev/null 2>&1; [ "$DASHBOARD_ENABLED" -eq 1 ] ); then
    check "dashboard flag enables dashboard" "success" "success"
  else
    check "dashboard flag enables dashboard" "success" "failure"
  fi

  if ( ROLE=server; AUTH_ENABLED=0; DASHBOARD_ENABLED=0; parse_args server install >/dev/null 2>&1; \
       [ "$AUTH_ENABLED" -eq 0 ] && [ "$DASHBOARD_ENABLED" -eq 0 ] ); then
    check "auth and dashboard off by default" "success" "success"
  else
    check "auth and dashboard off by default" "success" "failure"
  fi

  local config_probe probe_dir
  probe_dir="$(mktemp -d "${TMPDIR:-/tmp}/orbien-selftest.XXXXXX")"
  config_probe="$(
    ROLE=server
    PLATFORM_OS=linux
    ORBIEN_DRY_RUN=1
    DIR="$probe_dir"
    setup_role
    AUTH_ENABLED=1
    SERVER_TOKEN=selftest-token
    DASHBOARD_ENABLED=0
    SERVER_LISTEN="0.0.0.0:9527"
    write_server_config >/dev/null 2>&1
    cat "$CONFIG_PATH"
  )"
  if printf '%s\n' "$config_probe" | grep -q '^\[auth\]$' && printf '%s\n' "$config_probe" | grep -q '^token = "selftest-token"$'; then
    check "server config uses [auth] table" "success" "success"
  else
    check "server config uses [auth] table" "success" "failure"
  fi
  if printf '%s\n' "$config_probe" | grep -q 'auth\.token'; then
    check "server config has no dotted auth.token" "failure" "success"
  else
    check "server config has no dotted auth.token" "failure" "failure"
  fi

  config_probe="$(
    ROLE=client
    PLATFORM_OS=linux
    ORBIEN_DRY_RUN=1
    DIR="$probe_dir"
    setup_role
    CLIENT_TOKEN=selftest-token
    write_client_config >/dev/null 2>&1
    cat "$CONFIG_PATH"
  )"
  if printf '%s\n' "$config_probe" | grep -q '^\[auth\]$' && printf '%s\n' "$config_probe" | grep -q '^token = "selftest-token"$'; then
    check "client config uses [auth] table" "success" "success"
  else
    check "client config uses [auth] table" "success" "failure"
  fi
  rm -rf "$probe_dir"

  if ( parse_args server install --prefix /tmp/orbien-test ) >/dev/null 2>&1; then
    check "reject --prefix" "failure" "success"
  else
    check "reject --prefix" "failure" "failure"
  fi

  if [ "$failures" -ne 0 ]; then
    printf '%d test(s) failed\n' "$failures" >&2
    return 1
  fi
  printf 'all tests passed\n'
}

main() {
  parse_args "$@"
  require_root
  detect_platform
  setup_role
  validate_inputs
  if [ "$MODE" = update ] && [ ! -f "$BIN_PATH" ]; then
    info "No existing ${ROLE} installation found; running a fresh install"
  fi
  if [ -z "${BIN_PATH:-}" ] || [ -z "${CONFIG_PATH:-}" ]; then
    die "Install paths are not initialized"
  fi
  perform_install
}

main "$@"
