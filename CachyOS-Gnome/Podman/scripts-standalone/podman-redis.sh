#!/bin/bash
# podman-redis.sh - Redis 7 Alpine Standalone en Podman Rootless

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONTAINER_NAME="redis-dev"
IMAGE="${REDIS_IMAGE:-docker.io/library/redis:7-alpine}"
HOST_PORT="${REDIS_PORT:-6379}"
VOLUME_NAME="cachy-redis-data"

# shellcheck source=_common.sh
source "$SCRIPT_DIR/_common.sh"

start_container() {
    ensure_network
    check_port_free "$HOST_PORT"
    echo "ℹ️ Iniciando Redis (7-alpine con persistencia AOF)..."
    podman run -d --replace \
        --name "$CONTAINER_NAME" \
        --network "$NETWORK_NAME" \
        -v "$VOLUME_NAME:/data:Z" \
        --health-cmd "redis-cli ping" \
        --health-interval 10s \
        -p "${BIND_ADDR}:${HOST_PORT}:6379" \
        "$IMAGE" redis-server --appendonly yes
    echo "✅ Redis iniciado en ${BIND_ADDR}:${HOST_PORT} (volumen: $VOLUME_NAME)"
}

dispatch_standalone_cli "${1:-}"
