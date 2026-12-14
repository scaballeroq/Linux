#!/bin/bash
# podman-rabbitmq.sh - RabbitMQ 4 Management Standalone en Podman Rootless

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONTAINER_NAME="rabbitmq-dev"
IMAGE="${RABBITMQ_IMAGE:-docker.io/library/rabbitmq:4-management-alpine}"
AMQP_PORT="${RABBITMQ_PORT:-5672}"
UI_PORT="${RABBITMQ_UI_PORT:-15672}"
VOLUME_NAME="cachy-rabbitmq-data"

# shellcheck source=_common.sh
source "$SCRIPT_DIR/_common.sh"

start_container() {
    ensure_network
    check_port_free "$AMQP_PORT"
    check_port_free "$UI_PORT"
    echo "ℹ️ Iniciando RabbitMQ 4 (Management Alpine)..."
    podman run -d --replace \
        --name "$CONTAINER_NAME" \
        --network "$NETWORK_NAME" \
        -v "$VOLUME_NAME:/var/lib/rabbitmq:Z" \
        -p "${BIND_ADDR}:${AMQP_PORT}:5672" \
        -p "${BIND_ADDR}:${UI_PORT}:15672" \
        "$IMAGE"
    echo "✅ RabbitMQ iniciado (AMQP: ${BIND_ADDR}:${AMQP_PORT}, Management UI: http://${BIND_ADDR}:${UI_PORT}, user/pass: guest/guest, volumen: $VOLUME_NAME)"
}

dispatch_standalone_cli "${1:-}"
