#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ENV_FILE="$ROOT_DIR/.env"

usage() {
  cat <<'EOF'
Usage:
  ./launch.sh --prepare
  ./launch.sh [WRANGLER_ARGS...]

Reverse-bin launch wrapper for local Wrangler dev.

Commands:
  --prepare   Load .env defaults, install dependencies under data/, create runtime dirs/symlinks, then exit.
  --help      Show this help without installing dependencies or mutating the checkout.

Normal launch:
  Expects reverse-bin/discover-app to provide REVERSE_BIN_HOST and REVERSE_BIN_PORT.
  Does not load .env, install dependencies, or run prepare.
  Run ./launch.sh --prepare once before launching inside reverse-bin's landrun sandbox.

Environment:
  REVERSE_BIN_HOST       Host Wrangler should bind to. Defaults to 127.0.0.1.
  REVERSE_BIN_PORT       Port Wrangler should bind to. Defaults to 9999 outside reverse-bin.
  COREPACK_PNPM_VERSION  pnpm version to install via Corepack during --prepare. Defaults to 10.6.2.

Dependency tooling:
  Corepack installs pnpm under data/corepack, and pnpm uses data/pnpm/store as its store.
  The prepare install runs with CI=true so it never prompts for confirmation.
EOF
}

load_env_defaults() {
  [ -f "$ENV_FILE" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      ''|'#'*) continue ;;
    esac
    key=${line%%=*}
    value=${line#*=}
    case "$key" in
      ''|*[!A-Za-z0-9_]*) continue ;;
    esac
    if [ -z "${!key+x}" ]; then
      export "$key=$value"
    fi
  done < "$ENV_FILE"
}

abs_path() {
  case "$1" in
    /*) printf '%s\n' "$1" ;;
    *) printf '%s\n' "$ROOT_DIR/$1" ;;
  esac
}

case "${1:-}" in
  --help|-h)
    usage
    exit 0
    ;;
  --prepare)
    load_env_defaults
    ;;
esac

cd "$ROOT_DIR"

DATA_DIR=$(abs_path "${DATA_DIR:-data}")
WRANGLER_ENV="${WRANGLER_ENV:-dev}"
WRANGLER_CONFIG="${WRANGLER_CONFIG:-wrangler.toml}"
HOST="${REVERSE_BIN_HOST:-${HOST:-127.0.0.1}}"
PORT="${REVERSE_BIN_PORT:-${PORT:-9999}}"
INSPECTOR_PORT="${INSPECTOR_PORT:-}"
WRANGLER_BIN=$(abs_path "${WRANGLER_BIN:-node_modules/.bin/wrangler}")
HOME_DIR=$(abs_path "${HOME_DIR:-data/home}")
TMP_DIR=$(abs_path "${TMP_DIR:-data/tmp}")
STATE_DIR=$(abs_path "${STATE_DIR:-data/state}")
WRANGLER_DIR=$(abs_path "${WRANGLER_DIR:-data/wrangler}")
MINIFLARE_DIR=$(abs_path "${MINIFLARE_DIR:-data/miniflare}")
XDG_CONFIG_DIR=$(abs_path "${XDG_CONFIG_DIR:-data/xdg/config}")
XDG_CACHE_DIR=$(abs_path "${XDG_CACHE_DIR:-data/xdg/cache}")
XDG_DATA_DIR=$(abs_path "${XDG_DATA_DIR:-data/xdg/data}")
WRANGLER_LOG_DIR=$(abs_path "${WRANGLER_LOG_DIR:-data/xdg/config/.wrangler/logs}")
COREPACK_HOME_DIR=$(abs_path "${COREPACK_HOME:-data/corepack}")
PNPM_HOME_DIR=$(abs_path "${PNPM_HOME:-data/pnpm}")
PNPM_STORE_DIR=$(abs_path "${PNPM_STORE_DIR:-data/pnpm/store}")

export HOME="$HOME_DIR"
export TMPDIR="$TMP_DIR"
export XDG_CONFIG_HOME="$XDG_CONFIG_DIR"
export XDG_CACHE_HOME="$XDG_CACHE_DIR"
export XDG_DATA_HOME="$XDG_DATA_DIR"
export COREPACK_HOME="$COREPACK_HOME_DIR"
export PNPM_HOME="$PNPM_HOME_DIR"
export PATH="$PNPM_HOME:$PATH"

install_deps() {
  local pnpm_version="${COREPACK_PNPM_VERSION:-10.6.2}"

  if ! command -v corepack >/dev/null 2>&1; then
    echo "error: corepack not found; install Node.js with Corepack support" >&2
    exit 1
  fi

  corepack prepare "pnpm@$pnpm_version" --activate
  CI=true corepack pnpm install --frozen-lockfile --store-dir "$PNPM_STORE_DIR"
}

prepare() {
  if [ ! -f "$WRANGLER_CONFIG" ]; then
    if [ -f "$WRANGLER_CONFIG.example" ]; then
      cp "$WRANGLER_CONFIG.example" "$WRANGLER_CONFIG"
    elif [ "$WRANGLER_CONFIG" = "wrangler.toml" ] && [ -f wrangler.toml.example ]; then
      cp wrangler.toml.example wrangler.toml
    else
      echo "error: missing $WRANGLER_CONFIG" >&2
      exit 1
    fi
  fi

  mkdir -p \
    "$HOME_DIR" \
    "$TMP_DIR" \
    "$STATE_DIR" \
    "$WRANGLER_DIR" \
    "$MINIFLARE_DIR" \
    "$XDG_CONFIG_DIR" \
    "$XDG_CACHE_DIR" \
    "$XDG_DATA_DIR" \
    "$WRANGLER_LOG_DIR" \
    "$COREPACK_HOME_DIR" \
    "$PNPM_HOME_DIR" \
    "$PNPM_STORE_DIR" \
    node_modules

  install_deps

  rm -f .wrangler node_modules/.mf
  ln -s "$WRANGLER_DIR" .wrangler
  ln -s "$MINIFLARE_DIR" node_modules/.mf
}

if [ "${1:-}" = "--prepare" ]; then
  prepare
  exit 0
fi

export WRANGLER_LOG_PATH="$WRANGLER_LOG_DIR"
export WRANGLER_SEND_METRICS="${WRANGLER_SEND_METRICS:-false}"
export NODE_ENV="${NODE_ENV:-development}"

args=(
  --config "$WRANGLER_CONFIG"
  --env "$WRANGLER_ENV" dev
  --ip "$HOST"
  --port "$PORT"
  --persist-to "$STATE_DIR"
  --show-interactive-dev-session=false
)

if [ -n "$INSPECTOR_PORT" ] && [ "$INSPECTOR_PORT" != "0" ]; then
  args+=(--inspector-port "$INSPECTOR_PORT")
fi

exec "$WRANGLER_BIN" "${args[@]}" "$@"
