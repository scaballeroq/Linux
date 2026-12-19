#!/bin/bash
# =============================================================================
# Quadlets Setup - Configura systemd para gestionar contenedores
# =============================================================================
# Crea la estructura de directorios necesaria para que systemd gestione
# contenedores Podman mediante archivos .container (Quadlets).
# =============================================================================

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

log_info()  { echo -e "${YELLOW}[INFO]${NC} $1"; }
log_ok()    { echo -e "${GREEN}[OK]${NC}   $1"; }
log_error() { echo -e "${RED}[ERR]${NC}  $1"; }

show_help() {
    cat <<EOF
Uso: $(basename "$0") [opcion]

Configura la estructura de directorios de systemd para Quadlets de Podman
e instala la red compartida global (proxy-net).

Opciones:
  --status    Muestra el estado de los directorios y unidades Quadlet
  --help, -h  Muestra esta ayuda
EOF
}

show_status() {
    local systemd_dir="$HOME/.config/containers/systemd"
    local systemd_global="$systemd_dir/global"

    echo "=== Estado de Quadlets ==="
    if command -v podman &>/dev/null; then
        echo "Podman: $(podman --version)"
    else
        echo "Podman: no instalado"
    fi
    echo "Directorio proyectos: $([ -d "$systemd_dir" ] && echo "existe ($systemd_dir)" || echo "no existe")"
    echo "Directorio global:    $([ -d "$systemd_global" ] && echo "existe ($systemd_global)" || echo "no existe")"

    if [ -d "$systemd_global" ]; then
        echo "Unidades globales instaladas:"
        ls -1 "$systemd_global" 2>/dev/null | sed 's/^/  - /' || echo "  (ninguna)"
    fi
}

require_podman() {
    if ! command -v podman &>/dev/null; then
        log_error "Podman no esta instalado. Ejecuta primero: ./Podman/install/podman-install.sh"
        exit 1
    fi
}

setup_systemd_dirs() {
    log_info "Creando directorios de systemd para Quadlets..."

    mkdir -p "$HOME/.config/containers/systemd"
    mkdir -p "$HOME/.config/containers/systemd/global"

    log_ok "Directorios creados:"
    echo "  ~/.config/containers/systemd/        -> proyectos activos"
    echo "  ~/.config/containers/systemd/global/ -> servicios compartidos"
}

setup_podman_dirs() {
    local script_dir
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

    log_info "Creando estructura de directorios de proyectos..."

    mkdir -p "$script_dir/projects"
    mkdir -p "$script_dir/services-shared"

    touch "$script_dir/projects/.gitkeep"

    log_ok "Estructura lista en: $script_dir"
}

install_global_network() {
    local script_dir
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    local shared_dir="$script_dir/services-shared"
    local systemd_global="$HOME/.config/containers/systemd/global"

    if [ -f "$shared_dir/proxy-net.network" ]; then
        log_info "Instalando red compartida global (proxy-net)..."
        cp "$shared_dir/proxy-net.network" "$systemd_global/proxy-net.network"
        systemctl --user daemon-reload
        log_ok "proxy-net.network -> global/"
    fi

    log_info "Para instalar servicios globales bajo demanda usa: podman-utils install-global <servicio>"
}

verify_quadlets() {
    log_info "Verificando Quadlets..."

    local podman_version
    podman_version=$(podman --version | grep -oP '\d+\.\d+' | head -1)
    local major
    major=$(echo "$podman_version" | cut -d. -f1)

    if [ "$major" -lt 4 ]; then
        log_error "Quadlets requiere Podman 4.0+. Tu version: $podman_version"
        exit 1
    fi

    log_ok "Quadlets soportado (Podman $podman_version)"
    echo ""
    echo "============================================"
    log_ok "Quadlets configurado correctamente"
    echo "============================================"
    echo ""
    echo "Uso:"
    echo "  export PATH=\"$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd):\$PATH\""
    echo "  podman-utils create python-postgres mi-api"
    echo "  podman-utils start mi-api"
    echo ""
}

main() {
    case "${1:-}" in
        --help|-h)
            show_help
            exit 0
            ;;
        --status)
            show_status
            exit 0
            ;;
        "")
            ;;
        *)
            log_error "Opcion desconocida: $1"
            show_help
            exit 1
            ;;
    esac

    echo "============================================"
    echo "  Quadlets Setup"
    echo "============================================"
    echo ""

    require_podman

    setup_systemd_dirs
    setup_podman_dirs
    install_global_network
    verify_quadlets
}

main "$@"
