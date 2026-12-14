#!/bin/bash
# podman-storybook.sh - Storybook Runner / UI Sandbox en Podman Rootless (Node 22 Alpine)
# Si STORYBOOK_DIR contiene un proyecto con script "storybook" en package.json, lo ejecuta;
# en caso contrario levanta un servidor Node 22 de previsualización en el puerto 6006.

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONTAINER_NAME="storybook-dev"
IMAGE="${STORYBOOK_IMAGE:-docker.io/library/node:22-alpine}"
HOST_PORT="${STORYBOOK_PORT:-6006}"
STORYBOOK_DIR="${STORYBOOK_DIR:-}"

# shellcheck source=_common.sh
source "$SCRIPT_DIR/_common.sh"

start_container() {
    ensure_network
    check_port_free "$HOST_PORT"
    if [ -n "$STORYBOOK_DIR" ] && [ -f "$STORYBOOK_DIR/package.json" ]; then
        echo "ℹ️ Iniciando Storybook sobre el proyecto '$STORYBOOK_DIR'..."
        podman run -d --replace \
            --name "$CONTAINER_NAME" \
            --network "$NETWORK_NAME" \
            -v "$STORYBOOK_DIR:/app:z" \
            -w /app \
            -p "${BIND_ADDR}:${HOST_PORT}:6006" \
            "$IMAGE" sh -c "[ -d node_modules ] || npm install; exec npm run storybook -- --host 0.0.0.0 --port 6006 --no-open"
        echo "✅ Storybook ejecutándose en http://${BIND_ADDR}:${HOST_PORT} (proyecto: $STORYBOOK_DIR)"
    else
        echo "ℹ️ Iniciando Storybook Sandbox en Node 22 (define STORYBOOK_DIR=/ruta/proyecto para montar tu app)..."
        podman run -d --replace \
            --name "$CONTAINER_NAME" \
            --network "$NETWORK_NAME" \
            -p "${BIND_ADDR}:${HOST_PORT}:6006" \
            "$IMAGE" node -e 'require("node:http").createServer((_,r)=>{r.writeHead(200,{"Content-Type":"text/html;charset=utf-8"});r.end("<h1>Storybook Node 22 Sandbox (:6006)</h1><p>Exporta <code>STORYBOOK_DIR=/ruta/a/tu/frontend</code> antes de lanzar <code>podman-storybook.sh</code> para montar tu proyecto real.</p>")}).listen(6006,"0.0.0.0")'
        echo "✅ Storybook Sandbox activo en http://${BIND_ADDR}:${HOST_PORT}"
    fi
}

dispatch_standalone_cli "${1:-}"
