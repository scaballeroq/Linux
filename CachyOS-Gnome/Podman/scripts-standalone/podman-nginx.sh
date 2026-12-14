#!/bin/bash
# podman-nginx.sh - Nginx Alpine Standalone en Podman Rootless

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONTAINER_NAME="nginx-dev"
IMAGE="${NGINX_IMAGE:-docker.io/library/nginx:alpine}"
HOST_PORT="${NGINX_PORT:-8082}"

# shellcheck source=_common.sh
source "$SCRIPT_DIR/_common.sh"

start_container() {
    ensure_network
    check_port_free "$HOST_PORT"
    echo "ℹ️ Iniciando Nginx..."
    podman run -d --replace \
        --name "$CONTAINER_NAME" \
        --network "$NETWORK_NAME" \
        -p "${BIND_ADDR}:${HOST_PORT}:80" \
        "$IMAGE"
    echo "✅ Nginx iniciado en http://${BIND_ADDR}:${HOST_PORT}"
}

dispatch_standalone_cli "${1:-}"
