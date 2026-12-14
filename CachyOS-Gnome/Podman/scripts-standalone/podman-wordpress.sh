#!/bin/bash
# podman-wordpress.sh - WordPress Standalone en Podman Rootless
# Nota: Usa puerto 8085 por defecto para no colisionar con Traefik Dashboard (8080/tcp).

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONTAINER_NAME="wordpress-dev"
IMAGE="${WORDPRESS_IMAGE:-docker.io/library/wordpress:latest}"
HOST_PORT="${WORDPRESS_PORT:-8085}"
VOLUME_NAME="cachy-wordpress-data"

# shellcheck source=_common.sh
source "$SCRIPT_DIR/_common.sh"

check_mysql() {
    if ! podman ps --filter "name=^/mysql-dev$" --format "{{.Names}}" 2>/dev/null | grep -q "mysql-dev"; then
        echo "⚠️ Advertencia: El contenedor 'mysql-dev' no está en ejecución en la red '$NETWORK_NAME'."
        echo "   Inícialo primero con: $SCRIPT_DIR/podman-mysql.sh"
    fi
}

start_container() {
    ensure_network
    check_mysql
    check_port_free "$HOST_PORT"
    echo "ℹ️ Iniciando WordPress..."
    podman run -d --replace \
        --name "$CONTAINER_NAME" \
        --network "$NETWORK_NAME" \
        -v "$VOLUME_NAME:/var/www/html:Z" \
        -e WORDPRESS_DB_HOST=mysql-dev:3306 \
        -e WORDPRESS_DB_NAME="${WORDPRESS_DB_NAME:-wordpress}" \
        -e WORDPRESS_DB_USER="${WORDPRESS_DB_USER:-root}" \
        -e WORDPRESS_DB_PASSWORD="${WORDPRESS_DB_PASSWORD:-root}" \
        -p "${BIND_ADDR}:${HOST_PORT}:80" \
        "$IMAGE"
    echo "✅ WordPress iniciado en http://${BIND_ADDR}:${HOST_PORT} (volumen: $VOLUME_NAME)"
}

dispatch_standalone_cli "${1:-}"
