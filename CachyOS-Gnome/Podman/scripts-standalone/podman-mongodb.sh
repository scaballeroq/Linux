#!/bin/bash
# podman-mongodb.sh - MongoDB 8 Standalone en Podman Rootless

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONTAINER_NAME="mongo-dev"
IMAGE="${MONGO_IMAGE:-docker.io/library/mongo:8}"
HOST_PORT="${MONGO_PORT:-27017}"
VOLUME_NAME="cachy-mongo-data"

# shellcheck source=_common.sh
source "$SCRIPT_DIR/_common.sh"

start_container() {
    ensure_network
    check_port_free "$HOST_PORT"
    echo "ℹ️ Iniciando MongoDB 8..."
    podman run -d --replace \
        --name "$CONTAINER_NAME" \
        --network "$NETWORK_NAME" \
        -v "$VOLUME_NAME:/data/db:Z" \
        -p "${BIND_ADDR}:${HOST_PORT}:27017" \
        "$IMAGE"
    echo "✅ MongoDB iniciado en ${BIND_ADDR}:${HOST_PORT} (volumen: $VOLUME_NAME)"
}

dispatch_standalone_cli "${1:-}"
