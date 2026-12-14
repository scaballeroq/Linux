#!/bin/bash
# podman-browserless.sh - Browserless Chromium Headless Standalone en Podman Rootless

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONTAINER_NAME="browserless-dev"
IMAGE="${BROWSERLESS_IMAGE:-ghcr.io/browserless/chromium:latest}"
HOST_PORT="${BROWSERLESS_PORT:-3003}"

# shellcheck source=_common.sh
source "$SCRIPT_DIR/_common.sh"

start_container() {
    ensure_network
    check_port_free "$HOST_PORT"
    echo "ℹ️ Iniciando Browserless (Chromium Headless)..."
    podman run -d --replace \
        --name "$CONTAINER_NAME" \
        --network "$NETWORK_NAME" \
        -e CONCURRENT=8 \
        -p "${BIND_ADDR}:${HOST_PORT}:3000" \
        "$IMAGE"
    echo "✅ Browserless iniciado en http://${BIND_ADDR}:${HOST_PORT}"
}

dispatch_standalone_cli "${1:-}"
