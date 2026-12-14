#!/bin/bash
# podman-prometheus.sh - Prometheus Standalone en Podman Rootless
# Nota: Usa el puerto local 9091 por defecto para evitar colisión con Cockpit (9090/tcp) en CachyOS Workstation.

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONTAINER_NAME="prometheus-dev"
IMAGE="${PROMETHEUS_IMAGE:-docker.io/prom/prometheus:latest}"
HOST_PORT="${PROMETHEUS_PORT:-9091}"
VOLUME_NAME="cachy-prom-data"

# shellcheck source=_common.sh
source "$SCRIPT_DIR/_common.sh"

start_container() {
    ensure_network
    check_port_free "$HOST_PORT"
    echo "ℹ️ Iniciando Prometheus..."
    podman run -d --replace \
        --name "$CONTAINER_NAME" \
        --network "$NETWORK_NAME" \
        -v "$VOLUME_NAME:/prometheus:Z" \
        -p "${BIND_ADDR}:${HOST_PORT}:9090" \
        "$IMAGE"
    echo "✅ Prometheus iniciado en http://${BIND_ADDR}:${HOST_PORT} (puerto 9091 evita conflicto con Cockpit 9090; volumen: $VOLUME_NAME)"
}

dispatch_standalone_cli "${1:-}"
