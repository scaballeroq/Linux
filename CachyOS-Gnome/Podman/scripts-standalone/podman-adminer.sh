#!/bin/bash
# podman-adminer.sh - Adminer DB UI Standalone en Podman Rootless

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONTAINER_NAME="adminer-dev"
IMAGE="${ADMINER_IMAGE:-docker.io/library/adminer:latest}"
HOST_PORT="${ADMINER_PORT:-8081}"

# shellcheck source=_common.sh
source "$SCRIPT_DIR/_common.sh"

start_container() {
    ensure_network
    check_port_free "$HOST_PORT"
    echo "ℹ️ Iniciando Adminer..."
    podman run -d --replace \
        --name "$CONTAINER_NAME" \
        --network "$NETWORK_NAME" \
        -p "${BIND_ADDR}:${HOST_PORT}:8080" \
        "$IMAGE"
    echo "✅ Adminer iniciado en http://${BIND_ADDR}:${HOST_PORT} (DB Admin UI en red '$NETWORK_NAME')"
}

dispatch_standalone_cli "${1:-}"
