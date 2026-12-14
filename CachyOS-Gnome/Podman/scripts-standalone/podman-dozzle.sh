#!/bin/bash
# podman-dozzle.sh - Dozzle Logs Viewer Standalone en Podman Rootless

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONTAINER_NAME="dozzle-dev"
IMAGE="${DOZZLE_IMAGE:-docker.io/amir20/dozzle:latest}"
HOST_PORT="${DOZZLE_PORT:-8888}"
SOCKET_PATH="/run/user/$(id -u)/podman/podman.sock"

# shellcheck source=_common.sh
source "$SCRIPT_DIR/_common.sh"

start_container() {
    ensure_network
    ensure_socket
    check_port_free "$HOST_PORT"
    echo "ℹ️ Iniciando Dozzle (Logs Viewer)..."
    podman run -d --replace \
        --name "$CONTAINER_NAME" \
        --network "$NETWORK_NAME" \
        --security-opt label=disable \
        -v "$SOCKET_PATH:/var/run/docker.sock:ro" \
        -p "${BIND_ADDR}:${HOST_PORT}:8080" \
        "$IMAGE"
    echo "✅ Dozzle iniciado en http://${BIND_ADDR}:${HOST_PORT}"
}

dispatch_standalone_cli "${1:-}"
