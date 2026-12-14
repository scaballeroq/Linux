#!/bin/bash
# podman-mysql.sh - MySQL 8.4 LTS Standalone en Podman Rootless

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONTAINER_NAME="mysql-dev"
IMAGE="${MYSQL_IMAGE:-docker.io/library/mysql:8.4}"
HOST_PORT="${MYSQL_PORT:-3306}"
VOLUME_NAME="cachy-mysql-data"

# shellcheck source=_common.sh
source "$SCRIPT_DIR/_common.sh"

start_container() {
    ensure_network
    check_port_free "$HOST_PORT"
    echo "ℹ️ Iniciando MySQL (8.4 LTS)..."
    podman run -d --replace \
        --name "$CONTAINER_NAME" \
        --network "$NETWORK_NAME" \
        -v "$VOLUME_NAME:/var/lib/mysql:Z" \
        -e MYSQL_ROOT_PASSWORD="${MYSQL_ROOT_PASSWORD:-root}" \
        -e MYSQL_DATABASE="${MYSQL_DATABASE:-wordpress}" \
        -p "${BIND_ADDR}:${HOST_PORT}:3306" \
        "$IMAGE"
    echo "✅ MySQL iniciado en ${BIND_ADDR}:${HOST_PORT} (user: root, pass: root, db inicial: ${MYSQL_DATABASE:-wordpress}, volumen: $VOLUME_NAME)"
}

dispatch_standalone_cli "${1:-}"
