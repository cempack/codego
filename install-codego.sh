#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
APP_HOME="${CODEGO_HOME:-$HOME/.codego}"
BIN_DIR="${CODEGO_BIN_DIR:-$HOME/.local/bin}"
LAUNCHER_PATH="$APP_HOME/codego"
UNINSTALLER_PATH="$APP_HOME/codego-uninstall"
LEGACY_APP_HOME="$HOME/.claude-zen-glm51"
CONFIG_FILE="$APP_HOME/config.env"
LEGACY_CONFIG_FILE="$LEGACY_APP_HOME/config.env"
DEFAULT_PORT="${CODEGO_PORT:-4317}"
DEFAULT_MODEL="${CODEGO_MODEL:-glm-5.1}"
DEFAULT_CLAUDE_MODEL="${CODEGO_CLAUDE_MODEL:-claude-sonnet-4-6}"
DEFAULT_UPSTREAM_BASE_URL="${CODEGO_UPSTREAM_BASE_URL:-https://opencode.ai/zen/go/v1/chat/completions}"
INSTALL_ONLY=0
MIGRATE_PORT="$DEFAULT_PORT"
MIGRATE_MODEL="$DEFAULT_MODEL"
MIGRATE_CLAUDE_MODEL="$DEFAULT_CLAUDE_MODEL"
MIGRATE_UPSTREAM_BASE_URL="$DEFAULT_UPSTREAM_BASE_URL"
MIGRATE_SECRET_BACKEND="auto"
MIGRATE_API_KEY=""
MIGRATE_LOCAL_TOKEN=""

usage() {
  cat <<'USAGE'
install-codego.sh — install Codego locally

Usage:
  ./install-codego.sh
  ./install-codego.sh --install-only
  ./install-codego.sh --help
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --install-only) INSTALL_ONLY=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
  esac
  shift
done

note() { printf '%s\n' "$*"; }
is_macos() { [[ "$(uname -s)" == "Darwin" ]]; }

config_write_var() {
  local key="$1"
  local value="${2:-}"
  printf '%s=%q\n' "$key" "$value"
}

stop_proxy_file() {
  local pid_file="$1"
  if [[ -f "$pid_file" ]]; then
    local pid
    pid="$(cat "$pid_file" 2>/dev/null || true)"
    if [[ -n "${pid:-}" ]] && kill -0 "$pid" 2>/dev/null; then
      kill "$pid" >/dev/null 2>&1 || true
      sleep 0.5
      kill -9 "$pid" >/dev/null 2>&1 || true
    fi
    rm -f "$pid_file"
  fi
}

cleanup_existing_installation() {
  stop_proxy_file "$APP_HOME/proxy.pid"
  stop_proxy_file "$LEGACY_APP_HOME/proxy.pid"
  rm -f \
    "$BIN_DIR/codego" \
    "$BIN_DIR/codego-uninstall" \
    "$BIN_DIR/cc-glm" \
    "$BIN_DIR/cc-glm-uninstall"
  rm -rf "$APP_HOME" "$LEGACY_APP_HOME"
}

migrate_legacy_state() {
  if [[ -f "$LEGACY_CONFIG_FILE" ]]; then
    # shellcheck disable=SC1090
    source "$LEGACY_CONFIG_FILE"
    MIGRATE_PORT="${CC_GLM_PORT:-$MIGRATE_PORT}"
    MIGRATE_MODEL="${CC_GLM_MODEL:-$MIGRATE_MODEL}"
    MIGRATE_CLAUDE_MODEL="${CC_GLM_CLAUDE_MODEL:-$MIGRATE_CLAUDE_MODEL}"
    MIGRATE_UPSTREAM_BASE_URL="${CC_GLM_UPSTREAM_BASE_URL:-$MIGRATE_UPSTREAM_BASE_URL}"
    MIGRATE_API_KEY="${CC_GLM_API_KEY:-}"
    MIGRATE_LOCAL_TOKEN="${CC_GLM_LOCAL_AUTH_TOKEN:-}"
    if [[ -n "$MIGRATE_API_KEY" || -n "$MIGRATE_LOCAL_TOKEN" ]]; then
      MIGRATE_SECRET_BACKEND="config-file"
    fi
  fi

  if is_macos && command -v security >/dev/null 2>&1; then
    local old_key=""
    local old_token=""
    old_key="$(security find-generic-password -a "$USER" -s cc-glm-zen-api-key -w 2>/dev/null || true)"
    old_token="$(security find-generic-password -a "$USER" -s cc-glm-local-auth-token -w 2>/dev/null || true)"
    if [[ -n "$old_key" ]]; then
      security add-generic-password -U -a "$USER" -s codego-api-key -w "$old_key" >/dev/null 2>&1 || true
      MIGRATE_SECRET_BACKEND="macos-keychain"
    fi
    if [[ -n "$old_token" ]]; then
      security add-generic-password -U -a "$USER" -s codego-local-auth-token -w "$old_token" >/dev/null 2>&1 || true
      MIGRATE_SECRET_BACKEND="macos-keychain"
    fi
  fi
}

write_migrated_config() {
  {
    config_write_var "CODEGO_PORT" "$MIGRATE_PORT"
    config_write_var "CODEGO_MODEL" "$MIGRATE_MODEL"
    config_write_var "CODEGO_CLAUDE_MODEL" "$MIGRATE_CLAUDE_MODEL"
    config_write_var "CODEGO_UPSTREAM_BASE_URL" "$MIGRATE_UPSTREAM_BASE_URL"
    config_write_var "CODEGO_SECRET_BACKEND" "$MIGRATE_SECRET_BACKEND"
    if [[ "$MIGRATE_SECRET_BACKEND" == "config-file" ]]; then
      config_write_var "CODEGO_API_KEY" "$MIGRATE_API_KEY"
      config_write_var "CODEGO_LOCAL_AUTH_TOKEN" "$MIGRATE_LOCAL_TOKEN"
    fi
  } > "$CONFIG_FILE"
  chmod 600 "$CONFIG_FILE"
}

ensure_path_line() {
  local file="$1"
  local line='export PATH="$HOME/.local/bin:$PATH"'
  touch "$file"
  if ! grep -Fqs "$line" "$file"; then
    printf '\n%s\n' "$line" >> "$file"
  fi
}

[[ -x "$SCRIPT_DIR/codego" ]] || { echo "Missing launcher source: $SCRIPT_DIR/codego" >&2; exit 1; }
[[ -x "$SCRIPT_DIR/uninstall-codego.sh" ]] || { echo "Missing uninstall source: $SCRIPT_DIR/uninstall-codego.sh" >&2; exit 1; }

note "Installing Codego..."
migrate_legacy_state
cleanup_existing_installation
mkdir -p "$APP_HOME" "$BIN_DIR"
install -m 755 "$SCRIPT_DIR/codego" "$LAUNCHER_PATH"
install -m 755 "$SCRIPT_DIR/uninstall-codego.sh" "$UNINSTALLER_PATH"
write_migrated_config
ln -sf "$LAUNCHER_PATH" "$BIN_DIR/codego"
ln -sf "$UNINSTALLER_PATH" "$BIN_DIR/codego-uninstall"

ensure_path_line "$HOME/.profile"
ensure_path_line "$HOME/.bashrc"
ensure_path_line "$HOME/.bash_profile"
ensure_path_line "$HOME/.zshrc"
ensure_path_line "$HOME/.zprofile"

note "Installed launcher: $LAUNCHER_PATH"
note "Installed uninstall script: $UNINSTALLER_PATH"
note "Commands: codego / codego-uninstall"

if [[ $INSTALL_ONLY -eq 1 ]]; then
  exit 0
fi

exec "$LAUNCHER_PATH"
