#!/bin/bash
# podman-grafana.sh - Grafana Standalone en Podman Rootless

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONTAINER_NAME="grafana-dev"
IMAGE="${GRAFANA_IMAGE:-docker.io/grafana/grafana:latest}"
HOST_PORT="${GRAFANA_PORT:-3000}"
VOLUME_NAME="cachy-grafana-data"

# shellcheck source=_common.sh
source "$SCRIPT_DIR/_common.sh"

start_container() {
    ensure_network
    check_port_free "$HOST_PORT"
    echo "ℹ️ Iniciando Grafana..."
    podman run -d --replace \
        --name "$CONTAINER_NAME" \
        --network "$NETWORK_NAME" \
        -v "$VOLUME_NAME:/var/lib/grafana:Z" \
        -p "${BIND_ADDR}:${HOST_PORT}:3000" \
        "$IMAGE"
    echo "✅ Grafana iniciado en http://${BIND_ADDR}:${HOST_PORT} (user: admin, pass: admin, volumen: $VOLUME_NAME)"
}

dispatch_standalone_cli "${1:-}"
