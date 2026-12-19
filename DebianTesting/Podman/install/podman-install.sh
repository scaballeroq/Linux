#!/bin/bash
# =============================================================================
# Podman Professional Installation - Debian Testing (Forky)
# =============================================================================
# Instala Podman rootless (5.x+) con pasta/netavark/aardvark-dns y
# configuracion optimizada para usar Quadlets (systemd integration).
# =============================================================================

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

log_info()  { echo -e "${YELLOW}[INFO]${NC} $1"; }
log_ok()    { echo -e "${GREEN}[OK]${NC}   $1"; }
log_error() { echo -e "${RED}[ERR]${NC}  $1"; }

REQUIRED_PKGS=(
    podman
    podman-compose
    podman-docker
    uidmap
    passt
    netavark
    aardvark-dns
    dbus-user-session
)

show_help() {
    cat <<EOF
Uso: $(basename "$0") [opcion]

Instala y configura Podman rootless optimizado para Debian Testing (Forky).

Opciones:
  --status    Muestra el estado actual de Podman y su configuracion rootless
  --help, -h  Muestra esta ayuda
EOF
}

show_status() {
    echo "=== Estado de Podman Rootless ==="
    if command -v podman &>/dev/null; then
        echo "Podman: $(podman --version)"
        echo "Network backend: $(podman info --format '{{.Host.NetworkBackend}}' 2>/dev/null || echo 'desconocido')"
        echo "Storage driver:  $(podman info --format '{{.Store.GraphDriverName}}' 2>/dev/null || echo 'desconocido')"
        echo "Cgroup manager:  $(podman info --format '{{.Host.CgroupsVersion}}' 2>/dev/null || echo 'desconocido')"
    else
        echo "Podman: no instalado"
    fi

    echo "Linger ($USER): $(loginctl show-user "$USER" -p Linger --value 2>/dev/null || echo 'desconocido')"
    echo "Podman socket:  $(systemctl --user is-active podman.socket 2>/dev/null || echo 'inactivo')"
    echo "Unpriv ports:   $(sysctl -n net.ipv4.ip_unprivileged_port_start 2>/dev/null || echo 'desconocido')"

    local missing=()
    for pkg in "${REQUIRED_PKGS[@]}"; do
        if ! dpkg -s "$pkg" &>/dev/null; then
            missing+=("$pkg")
        fi
    done
    if [ ${#missing[@]} -eq 0 ]; then
        echo "Paquetes:       todos instalados"
    else
        echo "Paquetes faltantes: ${missing[*]}"
    fi
}

require_non_root() {
    if [ "$EUID" -eq 0 ]; then
        log_error "Este script NO debe ejecutarse como root."
        log_error "Podman rootless se instala y configura como usuario normal."
        exit 1
    fi
}

check_debian() {
    if [ ! -f /etc/debian_version ]; then
        log_error "Este script solo soporta Debian."
        exit 1
    fi
}

install_podman() {
    local missing=()
    for pkg in "${REQUIRED_PKGS[@]}"; do
        if ! dpkg -s "$pkg" &>/dev/null; then
            missing+=("$pkg")
        fi
    done

    if [ ${#missing[@]} -eq 0 ]; then
        log_ok "Podman y dependencias ya estan instalados: $(podman --version)"
        return 0
    fi

    log_info "Actualizando repositorios..."
    sudo apt-get update -qq

    log_info "Instalando paquetes faltantes para Debian Testing (${missing[*]})..."
    sudo apt-get install -y "${missing[@]}"

    log_ok "Podman instalado: $(podman --version)"
}

configure_storage() {
    log_info "Configurando almacenamiento (overlay nativo)..."

    local storage_conf="$HOME/.config/containers/storage.conf"
    mkdir -p "$(dirname "$storage_conf")"

    if [ ! -f "$storage_conf" ]; then
        cat > "$storage_conf" <<'EOF'
[storage]
driver = "overlay"
EOF
        log_ok "storage.conf creado (overlay nativo del kernel)"
    else
        log_info "storage.conf ya existe, se mantiene"
    fi
}

configure_unprivileged_ports() {
    log_info "Habilitando puertos no privilegiados (>=80) para rootless Podman (Traefik)..."
    local sysctl_conf="/etc/sysctl.d/99-podman-rootless.conf"
    if [ ! -f "$sysctl_conf" ] || ! grep -q "ip_unprivileged_port_start" "$sysctl_conf" 2>/dev/null; then
        echo "net.ipv4.ip_unprivileged_port_start = 80" | sudo tee "$sysctl_conf" > /dev/null
        sudo sysctl --system >/dev/null 2>&1 || true
        log_ok "Puertos >= 80 habilitados para usuarios no root"
    else
        log_info "Puertos no privilegiados ya configurados"
    fi
}

configure_registries() {
    log_info "Configurando registros de imagenes..."

    local registries_conf="$HOME/.config/containers/registries.conf"
    mkdir -p "$(dirname "$registries_conf")"

    if [ ! -f "$registries_conf" ]; then
        cat > "$registries_conf" <<'EOF'
unqualified-search-registries = ["docker.io", "quay.io", "ghcr.io"]
EOF
        log_ok "registries.conf creado"
    else
        log_info "registries.conf ya existe, se mantiene"
    fi
}

configure_network() {
    log_info "Configurando red rootless (pasta + netavark)..."

    local containers_conf="$HOME/.config/containers/containers.conf"
    mkdir -p "$(dirname "$containers_conf")"

    if [ ! -f "$containers_conf" ]; then
        cat > "$containers_conf" <<'EOF'
[containers]
netns = "private"

[network]
default_network = "podman"
default_rootless_network_cmd = "pasta"

[engine]
compose_warning_logs = false
EOF
        log_ok "containers.conf creado (pasta + netavark)"
    else
        log_info "containers.conf ya existe, se mantiene"
    fi
}

enable_linger() {
    log_info "Verificando linger para contenedores persistentes..."
    local linger_state
    linger_state=$(loginctl show-user "$USER" -p Linger --value 2>/dev/null || echo "no")
    if [ "$linger_state" = "yes" ]; then
        log_info "Linger ya esta habilitado para $USER"
        return 0
    fi

    if loginctl enable-linger "$USER" 2>/dev/null || sudo loginctl enable-linger "$USER"; then
        log_ok "Linger habilitado para $USER"
    else
        log_error "No se pudo habilitar linger para $USER"
    fi
}

configure_subuids() {
    log_info "Verificando limites de recursos (subuid/subgid)..."
    local changed=0

    if ! grep -q "^${USER}:" /etc/subuid 2>/dev/null; then
        sudo usermod --add-subuids 100000-165535 "$USER" 2>/dev/null || true
        changed=1
    fi

    if ! grep -q "^${USER}:" /etc/subgid 2>/dev/null; then
        sudo usermod --add-subgids 100000-165535 "$USER" 2>/dev/null || true
        changed=1
    fi

    if [ "$changed" -eq 1 ]; then
        log_ok "subuid/subgid configurados para $USER"
    else
        log_info "subuid/subgid ya estan configurados"
    fi

    podman system migrate 2>/dev/null || true
}

enable_podman_socket() {
    log_info "Habilitando socket de Podman (compatibilidad Docker)..."
    systemctl --user enable --now podman.socket 2>/dev/null || true
    log_ok "Socket de Podman habilitado"
}

configure_docker_host() {
    local export_line='export DOCKER_HOST="unix://$XDG_RUNTIME_DIR/podman/podman.sock"'
    local bashrc_d="$HOME/.bashrc.d/podman.sh"

    if [ -d "$HOME/.bashrc.d" ] || [ -d /etc/bashrc.d ]; then
        mkdir -p "$HOME/.bashrc.d"
        if [ ! -f "$bashrc_d" ]; then
            echo "$export_line" > "$bashrc_d"
            log_ok "DOCKER_HOST configurado en ~/.bashrc.d/podman.sh"
        fi
    else
        if ! grep -q "DOCKER_HOST=" "$HOME/.bashrc" 2>/dev/null; then
            {
                echo ""
                echo "# Podman Docker Host"
                echo "$export_line"
            } >> "$HOME/.bashrc"
            log_ok "DOCKER_HOST anadido a ~/.bashrc"
        fi
    fi

    local zshrc="$HOME/.zshrc"
    if [ -f "$zshrc" ] || [ "${SHELL##*/}" = "zsh" ]; then
        if ! grep -q "DOCKER_HOST=" "$zshrc" 2>/dev/null; then
            {
                echo ""
                echo "# Podman Docker Host"
                echo "$export_line"
            } >> "$zshrc"
            log_ok "DOCKER_HOST anadido a ~/.zshrc"
        fi
    fi
}

verify_installation() {
    log_info "Verificando instalacion..."

    if ! podman info &>/dev/null; then
        log_error "Podman no funciona correctamente. Ejecuta 'podman info' para diagnosticar."
        exit 1
    fi

    log_ok "Podman funciona correctamente"
    echo ""
    echo "============================================"
    log_ok "Podman instalado y configurado"
    echo "============================================"
    echo ""
    echo "Siguientes pasos:"
    echo "  1. Reinicia tu terminal o ejecuta: source ~/.bashrc"
    echo "  2. Configura Quadlets: ./Podman/install/quadlets-setup.sh"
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
    echo "  Podman Professional Installation"
    echo "============================================"
    echo ""

    require_non_root
    check_debian

    install_podman
    configure_storage
    configure_unprivileged_ports
    configure_registries
    configure_network
    enable_linger
    configure_subuids
    enable_podman_socket
    configure_docker_host
    verify_installation
}

main "$@"
