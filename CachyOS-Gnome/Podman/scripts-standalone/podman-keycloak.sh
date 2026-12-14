#!/bin/bash
# podman-keycloak.sh - Keycloak 26 Standalone en Podman Rootless

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONTAINER_NAME="keycloak-dev"
IMAGE="${KEYCLOAK_IMAGE:-quay.io/keycloak/keycloak:26}"
HOST_PORT="${KEYCLOAK_PORT:-8083}"

# shellcheck source=_common.sh
source "$SCRIPT_DIR/_common.sh"

start_container() {
    ensure_network
    check_port_free "$HOST_PORT"
    echo "ℹ️ Iniciando Keycloak 26..."
    podman run -d --replace \
        --name "$CONTAINER_NAME" \
        --network "$NETWORK_NAME" \
        -e KC_BOOTSTRAP_ADMIN_USERNAME=admin \
        -e KC_BOOTSTRAP_ADMIN_PASSWORD=admin \
        -e KEYCLOAK_ADMIN=admin \
        -e KEYCLOAK_ADMIN_PASSWORD=admin \
        -e KC_HEALTH_ENABLED=true \
        -p "${BIND_ADDR}:${HOST_PORT}:8080" \
        "$IMAGE" start-dev
    echo "✅ Keycloak iniciado en http://${BIND_ADDR}:${HOST_PORT} (user: admin, pass: admin)"
}

dispatch_standalone_cli "${1:-}"
