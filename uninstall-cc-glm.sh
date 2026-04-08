#!/usr/bin/env bash
set -Eeuo pipefail
DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
echo "cc-glm has been renamed to Codego. Redirecting to uninstall-codego.sh..." >&2
exec "$DIR/uninstall-codego.sh" "$@"
