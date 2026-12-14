#!/bin/bash
# podman-portainer.sh - Portainer CE Standalone en Podman Rootless

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONTAINER_NAME="portainer-dev"
IMAGE="${PORTAINER_IMAGE:-docker.io/portainer/portainer-ce:latest}"
HOST_PORT="${PORTAINER_PORT:-9443}"
VOLUME_NAME="cachy-portainer-data"
SOCKET_PATH="/run/user/$(id -u)/podman/podman.sock"

# shellcheck source=_common.sh
source "$SCRIPT_DIR/_common.sh"

start_container() {
    ensure_network
    ensure_socket
    check_port_free "$HOST_PORT"
    echo "ℹ️ Iniciando Portainer (CE)..."
    podman run -d --replace \
        --name "$CONTAINER_NAME" \
        --network "$NETWORK_NAME" \
        --security-opt label=disable \
        -v "$SOCKET_PATH:/var/run/docker.sock:ro" \
        -v "$VOLUME_NAME:/data:Z" \
        -p "${BIND_ADDR}:${HOST_PORT}:9443" \
        "$IMAGE"
    echo "✅ Portainer iniciado en https://${BIND_ADDR}:${HOST_PORT} (volumen: $VOLUME_NAME)"
}

dispatch_standalone_cli "${1:-}"
