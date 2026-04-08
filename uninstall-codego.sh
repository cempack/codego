#!/usr/bin/env bash
set -Eeuo pipefail

APP_HOME="${CODEGO_HOME:-$HOME/.codego}"
BIN_DIR="${CODEGO_BIN_DIR:-$HOME/.local/bin}"
CONFIG_FILE="$APP_HOME/config.env"
PROXY_PID_FILE="$APP_HOME/proxy.pid"
LEGACY_APP_HOME="$HOME/.claude-zen-glm51"
LEGACY_PROXY_PID_FILE="$LEGACY_APP_HOME/proxy.pid"
API_SERVICE="codego-api-key"
LOCAL_SERVICE="codego-local-auth-token"
LEGACY_API_SERVICE="cc-glm-zen-api-key"
LEGACY_LOCAL_SERVICE="cc-glm-local-auth-token"
DEFAULT_SECRET_BACKEND="${CODEGO_SECRET_BACKEND:-auto}"

note() { printf '%s\n' "$*"; }
have_cmd() { command -v "$1" >/dev/null 2>&1; }
is_macos() { [[ "$(uname -s)" == "Darwin" ]]; }
is_linux() { [[ "$(uname -s)" == "Linux" ]]; }

if [[ -f "$CONFIG_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$CONFIG_FILE"
fi

resolve_secret_backend() {
  local requested="${CODEGO_SECRET_BACKEND:-$DEFAULT_SECRET_BACKEND}"
  case "$requested" in
    macos-keychain)
      if ! (is_macos && have_cmd security); then requested="auto"; fi
      ;;
    secret-tool)
      have_cmd secret-tool || requested="auto"
      ;;
    pass)
      have_cmd pass || requested="auto"
      ;;
    config-file|auto|'')
      ;;
    *)
      requested="auto"
      ;;
  esac

  if [[ "$requested" == "auto" || -z "$requested" ]]; then
    if is_macos && have_cmd security; then
      CODEGO_SECRET_BACKEND="macos-keychain"
    elif is_linux && have_cmd secret-tool; then
      CODEGO_SECRET_BACKEND="secret-tool"
    elif is_linux && have_cmd pass; then
      CODEGO_SECRET_BACKEND="pass"
    else
      CODEGO_SECRET_BACKEND="config-file"
    fi
  else
    CODEGO_SECRET_BACKEND="$requested"
  fi
}

secret_delete() {
  local item="$1"
  case "${CODEGO_SECRET_BACKEND:-config-file}" in
    macos-keychain)
      security delete-generic-password -a "$USER" -s "$item" >/dev/null 2>&1 || true
      ;;
    secret-tool)
      secret-tool clear app codego user "$USER" item "$item" >/dev/null 2>&1 || true
      ;;
    pass)
      pass rm -f "codego/$USER/$item" >/dev/null 2>&1 || true
      ;;
    config-file)
      ;;
  esac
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

resolve_secret_backend
stop_proxy_file "$PROXY_PID_FILE"
stop_proxy_file "$LEGACY_PROXY_PID_FILE"
secret_delete "$API_SERVICE"
secret_delete "$LOCAL_SERVICE"

if is_macos && have_cmd security; then
  security delete-generic-password -a "$USER" -s "$LEGACY_API_SERVICE" >/dev/null 2>&1 || true
  security delete-generic-password -a "$USER" -s "$LEGACY_LOCAL_SERVICE" >/dev/null 2>&1 || true
fi

rm -f \
  "$BIN_DIR/codego" \
  "$BIN_DIR/codego-uninstall" \
  "$BIN_DIR/cc-glm" \
  "$BIN_DIR/cc-glm-uninstall"
rm -rf "$APP_HOME" "$LEGACY_APP_HOME"

note "Codego uninstalled."
