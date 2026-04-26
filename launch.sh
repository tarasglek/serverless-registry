#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ENV_FILE="$ROOT_DIR/.env"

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

cd "$ROOT_DIR"

IS_PREPARE=0
if [ "${1:-}" = "--prepare" ]; then
  IS_PREPARE=1
  load_env_defaults
fi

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

  mkdir -p "$HOME_DIR"
  export HOME="$HOME_DIR"

  if [ "$IS_PREPARE" = "1" ] || [ "${SKIP_PNPM_INSTALL:-0}" != "1" ]; then
    local -a pnpm_cmd
    if command -v pnpm >/dev/null 2>&1; then
      pnpm_cmd=(pnpm)
    else
      if [ -n "${COREPACK_PNPM_VERSION:-}" ]; then
        corepack prepare "pnpm@$COREPACK_PNPM_VERSION" --activate
      else
        corepack prepare pnpm@latest --activate
      fi
      pnpm_cmd=(corepack pnpm)
    fi
    "${pnpm_cmd[@]}" install --frozen-lockfile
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
    node_modules

  rm -f .wrangler node_modules/.mf
  ln -s "$WRANGLER_DIR" .wrangler
  ln -s "$MINIFLARE_DIR" node_modules/.mf
}

if [ "${1:-}" = "--prepare" ]; then
  prepare
  exit 0
fi

if [ "${LAUNCH_SKIP_BEFORE:-0}" != "1" ]; then
  prepare
fi

export HOME="$HOME_DIR"
export TMPDIR="$TMP_DIR"
export XDG_CONFIG_HOME="$XDG_CONFIG_DIR"
export XDG_CACHE_HOME="$XDG_CACHE_DIR"
export XDG_DATA_HOME="$XDG_DATA_DIR"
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
