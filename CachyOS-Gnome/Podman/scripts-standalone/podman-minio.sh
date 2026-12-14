#!/bin/bash
# podman-minio.sh - MinIO S3 Standalone en Podman Rootless

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONTAINER_NAME="minio-dev"
IMAGE="${MINIO_IMAGE:-docker.io/minio/minio:latest}"
API_PORT="${MINIO_API_PORT:-9000}"
CONSOLE_PORT="${MINIO_CONSOLE_PORT:-9001}"
VOLUME_NAME="cachy-minio-data"

# shellcheck source=_common.sh
source "$SCRIPT_DIR/_common.sh"

start_container() {
    ensure_network
    check_port_free "$API_PORT"
    check_port_free "$CONSOLE_PORT"
    echo "ℹ️ Iniciando MinIO (S3 Compatible)..."
    podman run -d --replace \
        --name "$CONTAINER_NAME" \
        --network "$NETWORK_NAME" \
        -e MINIO_ROOT_USER="${MINIO_ROOT_USER:-minioadmin}" \
        -e MINIO_ROOT_PASSWORD="${MINIO_ROOT_PASSWORD:-minioadmin}" \
        -v "$VOLUME_NAME:/data:Z" \
        -p "${BIND_ADDR}:${API_PORT}:9000" \
        -p "${BIND_ADDR}:${CONSOLE_PORT}:9001" \
        "$IMAGE" server /data --console-address ":9001"
    echo "✅ MinIO iniciado (API: http://${BIND_ADDR}:${API_PORT}, Console: http://${BIND_ADDR}:${CONSOLE_PORT}, user/pass: minioadmin, volumen: $VOLUME_NAME)"
}

dispatch_standalone_cli "${1:-}"
