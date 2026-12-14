#!/bin/bash
# podman-mailhog.sh - Testing SMTP Local (Mailpit, reemplazo moderno drop-in de MailHog) en Podman Rootless

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONTAINER_NAME="mailhog-dev"
IMAGE="${MAIL_IMAGE:-docker.io/axllent/mailpit:latest}"
SMTP_PORT="${SMTP_PORT:-1025}"
UI_PORT="${MAIL_UI_PORT:-8025}"

# shellcheck source=_common.sh
source "$SCRIPT_DIR/_common.sh"

start_container() {
    ensure_network
    check_port_free "$SMTP_PORT"
    check_port_free "$UI_PORT"
    echo "ℹ️ Iniciando servidor de pruebas SMTP (Mailpit compatible MailHog)..."
    podman run -d --replace \
        --name "$CONTAINER_NAME" \
        --network "$NETWORK_NAME" \
        -p "${BIND_ADDR}:${SMTP_PORT}:1025" \
        -p "${BIND_ADDR}:${UI_PORT}:8025" \
        "$IMAGE"
    echo "✅ Servidor SMTP de desarrollo activo (SMTP: ${BIND_ADDR}:${SMTP_PORT}, Web UI: http://${BIND_ADDR}:${UI_PORT})"
}

dispatch_standalone_cli "${1:-}"
