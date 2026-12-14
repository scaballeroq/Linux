#!/bin/bash
# _common.sh - Librería compartida para contenedores standalone en Podman Rootless (CachyOS Workstation)
# Nota: Este archivo es importado (source) por los scripts podman-*.sh de este directorio.

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    echo "ℹ️  _common.sh es una librería auxiliar compartida para scripts-standalone/podman-*.sh"
    exit 0
fi

NETWORK_NAME="${NETWORK_NAME:-cachy-net}"
BIND_ADDR="${PODMAN_BIND_ADDR:-127.0.0.1}"
VOLUME_NAME="${VOLUME_NAME:-}"

ensure_network() {
    if ! podman network exists "$NETWORK_NAME" 2>/dev/null; then
        podman network create "$NETWORK_NAME" >/dev/null
    fi
}

ensure_socket() {
    if ! systemctl --user is-active podman.socket &>/dev/null; then
        echo "ℹ️ Activando podman.socket para el usuario actual..."
        systemctl --user enable --now podman.socket
    fi
}

check_port_free() {
    local host_port="$1"
    if command -v ss &>/dev/null && ss -tlnH 2>/dev/null | awk '{print $4}' | grep -qE "(^|:)${host_port}$"; then
        # Si el puerto lo ocupa el propio contenedor que vamos a reemplazar (--replace), no bloquear
        if ! podman port "$CONTAINER_NAME" 2>/dev/null | grep -q ":${host_port}$"; then
            echo "⚠️  Advertencia: El puerto local ${host_port}/tcp ya está en uso en el host."
        fi
    fi
}

show_status() {
    echo "================================================================="
    echo "📊 ESTADO DE ${CONTAINER_NAME} (${IMAGE})"
    echo "================================================================="
    if podman container exists "$CONTAINER_NAME" 2>/dev/null; then
        podman ps -a --filter "name=^/${CONTAINER_NAME}$" --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
    else
        echo "Contenedor '$CONTAINER_NAME' no está creado actualmente."
    fi
    if [ -n "$VOLUME_NAME" ]; then
        if podman volume exists "$VOLUME_NAME" 2>/dev/null; then
            echo "• Volumen de datos: $VOLUME_NAME (presente)"
        else
            echo "• Volumen de datos: $VOLUME_NAME (no creado)"
        fi
    fi
    echo "================================================================="
}

stop_container() {
    echo "🛑 Deteniendo $CONTAINER_NAME..."
    podman stop "$CONTAINER_NAME" 2>/dev/null || true
    podman rm "$CONTAINER_NAME" 2>/dev/null || true
    echo "✅ $CONTAINER_NAME detenido y eliminado."
}

purge_container() {
    stop_container
    if [ -n "$VOLUME_NAME" ] && podman volume exists "$VOLUME_NAME" 2>/dev/null; then
        echo "🗑️  Eliminando volumen persistente '$VOLUME_NAME'..."
        podman volume rm "$VOLUME_NAME" >/dev/null
        echo "✅ Volumen '$VOLUME_NAME' eliminado."
    fi
}

restart_container() {
    stop_container
    start_container
}

show_logs() {
    if ! podman container exists "$CONTAINER_NAME" 2>/dev/null; then
        echo "❌ El contenedor '$CONTAINER_NAME' no existe."
        exit 1
    fi
    podman logs -f "$CONTAINER_NAME"
}

show_standalone_help() {
    cat <<EOF
🐳 Contenedor Standalone: ${CONTAINER_NAME} (${IMAGE})

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)   Inicia o recrea el contenedor en la red '${NETWORK_NAME}' (bind: ${BIND_ADDR})
  -s, --status       Muestra el estado del contenedor y su volumen asociado
  --stop             Detiene y elimina el contenedor (conserva el volumen de datos)
  -r, --restart      Reinicia el contenedor recreándolo limpiamente
  --purge            Detiene el contenedor y elimina también su volumen de datos
  -l, --logs         Muestra los logs del contenedor en tiempo real
  -h, --help         Muestra esta ayuda

Variables de entorno opcionales:
  PODMAN_BIND_ADDR   IP de escucha en el host (por defecto: 127.0.0.1; usa 0.0.0.0 para acceso en LAN)
EOF
}

dispatch_standalone_cli() {
    case "${1:-}" in
        --status|-s|status)   show_status ;;
        --stop|stop)          stop_container ;;
        --restart|-r|restart) restart_container ;;
        --purge|purge)        purge_container ;;
        --logs|-l|logs)       show_logs ;;
        --help|-h|help)       show_standalone_help ;;
        "")                   start_container ;;
        *)
            echo "❌ Opción no reconocida: $1"
            show_standalone_help
            exit 1
            ;;
    esac
}
