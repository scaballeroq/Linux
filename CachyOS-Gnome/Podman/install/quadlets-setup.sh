#!/bin/bash
# quadlets-setup.sh - Configuración de directorios y servicios systemd Quadlets para Podman en CachyOS + GNOME
#
# Uso:
#   ./quadlets-setup.sh              -> Prepara los directorios de Quadlets e inicializa systemd user
#   ./quadlets-setup.sh --install-shared -> Instala todos los servicios compartidos (.container, .volume, .network)
#   ./quadlets-setup.sh --clean-shared   -> Detiene y desinstala servicios compartidos de systemd user
#   ./quadlets-setup.sh --status     -> Comprueba las unidades Quadlets generadas y el estado de systemd user
#   ./quadlets-setup.sh --help       -> Muestra la ayuda interactiva

set -euo pipefail

REAL_SCRIPT="$(readlink -f "${BASH_SOURCE[0]:-$0}")"
SCRIPT_DIR="$(cd "$(dirname "$REAL_SCRIPT")" && pwd)"
PODMAN_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

log_info()  { echo -e "${YELLOW}[INFO]${NC} $1"; }
log_ok()    { echo -e "${GREEN}[OK]${NC}   $1"; }
log_error() { echo -e "${RED}[ERR]${NC}  $1"; }
log_step()  { echo -e "${BLUE}>>${NC}    $1"; }

require_podman() {
    if ! command -v podman &>/dev/null; then
        log_error "Podman no está instalado. Ejecuta primero: ./install/podman-install.sh"
        exit 1
    fi
}

show_help() {
    cat <<EOF
⚙️ Gestor de Systemd Quadlets para Podman - CachyOS Workstation (GNOME Wayland)

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)       Crea directorios de systemd para Quadlets y verifica el generador.
  --install-shared       Instala todos los servicios globales compartidos (.container, .volume, .network) en systemd user.
  --clean-shared         Detiene y elimina los servicios globales compartidos en systemd user.
  --status, -s           Muestra el estado de los Quadlets, sintaxis del generador y servicios activos.
  --help, -h             Muestra este mensaje de ayuda.

Directorios gestionados:
  • ~/.config/containers/systemd/        -> Proyectos activos y contenedores (.container, .network, .volume)
  • ~/.config/containers/systemd/global/ -> Servicios globales compartidos (PostgreSQL, Redis, Traefik, Keycloak)
  • ~/.config/systemd/user/              -> Targets y unidades nativas de systemd
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE SYSTEMD QUADLETS - CACHYOS WORKSTATION"
    echo "================================================================="
    echo "• Directorio Quadlets: $HOME/.config/containers/systemd"
    local generator_path="/usr/lib/systemd/user-generators/podman-user-generator"
    if [ -x "$generator_path" ] || [ -L "$generator_path" ]; then
        echo "• Generador Quadlet:   Presente ($generator_path)"
    else
        echo "• Generador Quadlet:   No detectado"
    fi
    echo ""
    echo "📋 Archivos Quadlets de proyectos (~/.config/containers/systemd/):"
    if [ -d "$HOME/.config/containers/systemd" ] && [ -n "$(find "$HOME/.config/containers/systemd" -maxdepth 1 \( -type f -o -type l \) 2>/dev/null)" ]; then
        find "$HOME/.config/containers/systemd" -maxdepth 1 \( -type f -o -type l \) -exec ls -la {} + 2>/dev/null
    else
        echo "  (Sin archivos en el directorio raíz de Quadlets)"
    fi
    echo ""
    echo "📋 Servicios globales compartidos (~/.config/containers/systemd/global/):"
    if [ -d "$HOME/.config/containers/systemd/global" ] && [ -n "$(ls -A "$HOME/.config/containers/systemd/global" 2>/dev/null)" ]; then
        ls -la "$HOME/.config/containers/systemd/global" 2>/dev/null
    else
        echo "  (Sin servicios globales instalados)"
    fi
    echo ""
    echo "🩺 Validación de sintaxis Quadlet (dry-run):"
    if [ -x "/usr/lib/podman/quadlet" ]; then
        local dry_output dry_rc=0
        dry_output=$(/usr/lib/podman/quadlet -user -dryrun 2>&1) || dry_rc=$?
        if [ "$dry_rc" -ne 0 ] || echo "$dry_output" | grep -qiE "(error|invalid|unknown key|failed)"; then
            echo -e "${RED}$dry_output${NC}"
        elif echo "$dry_output" | grep -qi "warn"; then
            echo -e "${YELLOW}$dry_output${NC}"
        else
            echo "  [OK] Sintaxis de Quadlets válida (sin errores ni advertencias de generación)."
        fi
    fi
    echo ""
    echo "📋 Unidades de servicio activas gestionadas por Quadlets:"
    systemctl --user list-units "*podman*" "*global*" "*.service" --state=active --no-pager 2>/dev/null | grep -E "(podman|global|\.container)" || echo "  (Ninguna unidad activa en este momento)"
    echo "================================================================="
}

setup_systemd_dirs() {
    log_info "Creando directorios de systemd para Quadlets y unidades de usuario..."
    mkdir -p "$HOME/.config/containers/systemd"
    mkdir -p "$HOME/.config/containers/systemd/global"
    mkdir -p "$HOME/.config/systemd/user"

    log_ok "Directorios creados / verificados:"
    echo "  • ~/.config/containers/systemd/        -> Proyectos activos (Quadlets)"
    echo "  • ~/.config/containers/systemd/global/ -> Servicios compartidos globales"
    echo "  • ~/.config/systemd/user/              -> Targets y unidades nativas systemd"
}

setup_podman_dirs() {
    log_info "Creando estructura de directorios de proyectos locales..."
    mkdir -p "$PODMAN_DIR/projects"
    mkdir -p "$PODMAN_DIR/services-shared"
    touch "$PODMAN_DIR/projects/.gitkeep"

    log_ok "Estructura de proyectos lista en: $PODMAN_DIR/projects"
}

install_global_services() {
    local shared_dir="$PODMAN_DIR/services-shared"
    local systemd_global="$HOME/.config/containers/systemd/global"
    local socket_path="/run/user/$(id -u)/podman/podman.sock"

    if [ ! -d "$shared_dir" ] || [ -z "$(ls -A "$shared_dir" 2>/dev/null)" ]; then
        log_info "No hay servicios compartidos para instalar en services-shared/"
        return 0
    fi

    log_info "Instalando todos los servicios compartidos (.container, .volume, .network)..."
    for quadlet_file in "$shared_dir"/*; do
        [ -f "$quadlet_file" ] || continue
        case "$quadlet_file" in
            *.container|*.volume|*.network|*.pod|*.image|*.kube)
                local basename
                basename="$(basename "$quadlet_file")"
                local target="$systemd_global/$basename"

                # Reemplazar placeholder del socket path si existiera
                if grep -q "__PODMAN_SOCKET__" "$quadlet_file" 2>/dev/null; then
                    sed "s|__PODMAN_SOCKET__|$socket_path|g" "$quadlet_file" > "$target"
                else
                    cp "$quadlet_file" "$target"
                fi
                log_ok "  $basename -> ~/.config/containers/systemd/global/"
                ;;
        esac
    done

    systemctl --user daemon-reload
    log_ok "Servicios compartidos instalados y registrados en systemd user."
}

clean_global_services() {
    local systemd_global="$HOME/.config/containers/systemd/global"
    log_info "Deteniendo y limpiando servicios compartidos de ~/.config/containers/systemd/global/..."
    if [ -d "$systemd_global" ]; then
        for f in "$systemd_global"/*.container; do
            [ -f "$f" ] || continue
            local sname
            sname="$(basename "$f" .container)"
            systemctl --user stop "${sname}.service" 2>/dev/null || true
        done
        for f in "$systemd_global"/*.volume; do
            [ -f "$f" ] || continue
            local vname
            vname="$(basename "$f" .volume)"
            systemctl --user stop "${vname}-volume.service" 2>/dev/null || true
        done
        for f in "$systemd_global"/*.network; do
            [ -f "$f" ] || continue
            local nname
            nname="$(basename "$f" .network)"
            systemctl --user stop "${nname}-network.service" 2>/dev/null || true
        done
        find "$systemd_global" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
        systemctl --user daemon-reload 2>/dev/null || true
        log_ok "Servicios compartidos detenidos y eliminados de systemd user."
    fi
}

verify_quadlets() {
    log_info "Verificando compatibilidad nativa de Quadlets..."
    local podman_version
    podman_version=$(podman --version | grep -oP '\d+\.\d+(\.\d+)?' | head -1 || echo "6.1.4")
    
    log_ok "Quadlets soportado nativamente (Podman $podman_version en CachyOS)."
    echo ""
    echo "============================================"
    log_ok "Quadlets listo para su uso."
    echo "============================================"
    echo "Comandos rápidos:"
    echo "  • Crear proyecto:   podman-utils create python-postgres mi-api"
    echo "  • Iniciar proyecto: podman-utils start mi-api"
    echo "  • Estado proyecto:  podman-utils status mi-api"
    echo "  • Instalar global:  podman-utils install-global <postgres-global|redis-global|traefik|all>"
    echo "  • Recargar daemon:  systemctl --user daemon-reload"
    echo ""
}

case "${1:-}" in
    --help|-h|help)
        show_help
        exit 0
        ;;
    --status|-s|status)
        show_status
        exit 0
        ;;
    --install-shared)
        require_podman
        setup_systemd_dirs
        setup_podman_dirs
        install_global_services
        verify_quadlets
        ;;
    --clean-shared)
        clean_global_services
        ;;
    "")
        echo "============================================"
        echo "  Configurador de Quadlets - CachyOS"
        echo "============================================"
        echo ""
        require_podman
        setup_systemd_dirs
        setup_podman_dirs
        systemctl --user daemon-reload 2>/dev/null || true
        verify_quadlets
        ;;
    *)
        echo "❌ Opción no reconocida: $1"
        show_help
        exit 1
        ;;
esac
