#!/bin/bash
# podman-postgres.sh - PostgreSQL 17 Standalone en Podman Rootless

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONTAINER_NAME="postgres-dev"
IMAGE="${POSTGRES_IMAGE:-docker.io/library/postgres:17-alpine}"
HOST_PORT="${POSTGRES_PORT:-5432}"
VOLUME_NAME="cachy-postgres-data"

# shellcheck source=_common.sh
source "$SCRIPT_DIR/_common.sh"

start_container() {
    ensure_network
    check_port_free "$HOST_PORT"
    echo "ℹ️ Iniciando PostgreSQL (17-alpine)..."
    podman run -d --replace \
        --name "$CONTAINER_NAME" \
        --network "$NETWORK_NAME" \
        -v "$VOLUME_NAME:/var/lib/postgresql/data:Z" \
        -e POSTGRES_USER="${POSTGRES_USER:-postgres}" \
        -e POSTGRES_PASSWORD="${POSTGRES_PASSWORD:-postgres}" \
        -e POSTGRES_DB="${POSTGRES_DB:-postgres}" \
        --health-cmd "pg_isready -U ${POSTGRES_USER:-postgres} -d ${POSTGRES_DB:-postgres}" \
        --health-interval 10s \
        -p "${BIND_ADDR}:${HOST_PORT}:5432" \
        "$IMAGE"
    echo "✅ PostgreSQL iniciado en ${BIND_ADDR}:${HOST_PORT} (user: ${POSTGRES_USER:-postgres}, pass: ${POSTGRES_PASSWORD:-postgres}, volumen: $VOLUME_NAME)"
}

dispatch_standalone_cli "${1:-}"
