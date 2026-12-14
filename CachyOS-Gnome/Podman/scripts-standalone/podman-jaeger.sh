#!/bin/bash
# podman-jaeger.sh - Jaeger OpenTelemetry Tracing Standalone en Podman Rootless

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONTAINER_NAME="jaeger-dev"
IMAGE="${JAEGER_IMAGE:-docker.io/jaegertracing/all-in-one:latest}"
UI_PORT="${JAEGER_UI_PORT:-16686}"

# shellcheck source=_common.sh
source "$SCRIPT_DIR/_common.sh"

start_container() {
    ensure_network
    check_port_free "$UI_PORT"
    check_port_free 4317
    check_port_free 4318
    echo "ℹ️ Iniciando Jaeger (Tracing + OpenTelemetry OTLP)..."
    podman run -d --replace \
        --name "$CONTAINER_NAME" \
        --network "$NETWORK_NAME" \
        -e COLLECTOR_OTLP_ENABLED=true \
        -p "${BIND_ADDR}:${UI_PORT}:16686" \
        -p "${BIND_ADDR}:4317:4317" \
        -p "${BIND_ADDR}:4318:4318" \
        -p "${BIND_ADDR}:14268:14268" \
        -p "${BIND_ADDR}:14250:14250" \
        -p "${BIND_ADDR}:9411:9411" \
        "$IMAGE"
    echo "✅ Jaeger iniciado (UI: http://${BIND_ADDR}:${UI_PORT} | OTLP gRPC: 4317 | OTLP HTTP: 4318)"
}

dispatch_standalone_cli "${1:-}"
