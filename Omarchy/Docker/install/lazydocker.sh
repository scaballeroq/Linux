#!/usr/bin/env bash
# ==============================================================================
# lazydocker.sh - Instalador y Gestor de Lazydocker para Omarchy 4.6
# Sistema: Arch Linux / Omarchy 4.6 (Hyprland Wayland)
# ==============================================================================
# Características:
#   - Instala lazydocker desde el repositorio oficial [extra] (idempotente).
#   - Diagnóstico rootless (--status) de paquete, socket Docker/Podman y config.
#   - Despliega configuración personalizada en ~/.config/lazydocker/config.yml.
#   - Opciones CLI: --status (-s), --config (-c), --uninstall, --help (-h).
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

BOLD=$'\033[1m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[1;33m'
RED=$'\033[0;31m'
CYAN=$'\033[0;36m'
NC=$'\033[0m'

log_info() { echo -e "${CYAN}ℹ️  $1${NC}"; }
log_ok()   { echo -e "${GREEN}✅ $1${NC}"; }
log_warn() { echo -e "${YELLOW}⚠️  $1${NC}"; }
log_err()  { echo -e "${RED}❌ $1${NC}"; }

get_omarchy_version() {
    if command -v omarchy-version >/dev/null 2>&1; then
        omarchy-version 2>/dev/null || echo "4.6"
    elif [ -f /usr/share/omarchy/version ]; then
        cat /usr/share/omarchy/version 2>/dev/null || echo "4.6"
    else
        echo "4.6"
    fi
}

show_help() {
    cat << EOF
${BOLD}🐳 Gestor e Instalador de Lazydocker - Omarchy $(get_omarchy_version)${NC}

${BOLD}Uso:${NC}
  $0 [OPCIÓN]

${BOLD}Opciones:${NC}
  (sin argumentos)   Instala lazydocker (si falta) y aplica ~/.config/lazydocker/config.yml.
  -s, --status       Muestra el estado de lazydocker, configuración y socket de contenedores.
  -c, --config       Genera o verifica ~/.config/lazydocker/config.yml.
  --uninstall        Desinstala el paquete lazydocker del sistema.
  -h, --help         Muestra esta ayuda.
EOF
}

show_status() {
    local omarchy_ver pkg_ver bin_path config_file
    omarchy_ver=$(get_omarchy_version)
    config_file="${HOME}/.config/lazydocker/config.yml"

    echo -e "${BOLD}=================================================================${NC}"
    echo -e "🐳 ${BOLD}ESTADO DE LAZYDOCKER - OMARCHY ${omarchy_ver}${NC}"
    echo -e "${BOLD}=================================================================${NC}"

    if pacman -Q lazydocker &>/dev/null; then
        pkg_ver=$(pacman -Q lazydocker 2>/dev/null | awk '{print $2}')
        bin_path=$(command -v lazydocker 2>/dev/null || echo "/usr/bin/lazydocker")
        echo -e "• Paquete lazydocker:   ${GREEN}✅ Instalado ($pkg_ver)${NC} [$bin_path]"
    else
        echo -e "• Paquete lazydocker:   ${YELLOW}❌ No instalado${NC} (disponible en [extra])"
    fi

    if [ -f "$config_file" ]; then
        echo -e "• Configuración YAML:   ${GREEN}✅ Presente ($config_file)${NC}"
    else
        echo -e "• Configuración YAML:   ${YELLOW}⚠️  No configurada (usa --config)${NC}"
    fi

    if [ -S /var/run/docker.sock ]; then
        if systemctl is-active docker.service &>/dev/null; then
            echo -e "• Socket Docker:        ${GREEN}✅ Activo (/var/run/docker.sock, daemon en ejecución)${NC}"
        else
            echo -e "• Socket Docker:        ${GREEN}✅ Listo (/var/run/docker.sock, activación bajo demanda)${NC}"
        fi
    elif [ -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/podman/podman.sock" ]; then
        echo -e "• Socket Podman:        ${GREEN}✅ Activo (compatible con DOCKER_HOST)${NC}"
    else
        echo -e "• Socket Contenedores:  ${YELLOW}⚪ Inactivo (Docker/Podman no iniciado)${NC}"
    fi

    if id -nG "$USER" | grep -qw "docker"; then
        echo -e "• Permisos grupo:       ${GREEN}✅ $USER en grupo 'docker'${NC}"
    else
        echo -e "• Permisos grupo:       ${YELLOW}⚠️  $USER no está en grupo 'docker' (opcional: just docker-sudoless)${NC}"
    fi
    echo -e "${BOLD}=================================================================${NC}"
}

configure_lazydocker() {
    local config_dir="${HOME}/.config/lazydocker"
    local config_file="${config_dir}/config.yml"

    mkdir -p "$config_dir"

    if [ ! -f "$config_file" ]; then
        cat > "$config_file" <<'EOF'
gui:
  scrollHeight: 2
  theme:
    activeBorderColor:
      - green
      - bold
    inactiveBorderColor:
      - white
    selectedLineBgColor:
      - blue
  returnImmediately: false
  wrapMainPanel: true
  sidePanelWidth: 0.3333
reporting: "off"
checkForUpdates: false
commandTemplates:
  dockerCompose: docker compose
customCommands:
  containers:
    - name: bash
      attach: true
      command: docker exec -it {{ .Container.ID }} /bin/bash
      serviceNames: []
    - name: sh
      attach: true
      command: docker exec -it {{ .Container.ID }} /bin/sh
      serviceNames: []
EOF
        log_ok "Configuración de Lazydocker creada en $config_file"
    else
        log_info "Configuración de Lazydocker ya existe en $config_file"
    fi
}

install_lazydocker() {
    if pacman -Q lazydocker &>/dev/null; then
        log_ok "lazydocker ya está instalado ($(pacman -Q lazydocker | awk '{print $2}'))."
    else
        log_info "Instalando lazydocker desde el repositorio oficial [extra]..."
        if command -v omarchy-pkg-add &>/dev/null; then
            omarchy-pkg-add lazydocker
        elif [ "$EUID" -ne 0 ]; then
            sudo pacman -S --needed --noconfirm lazydocker
        else
            pacman -S --needed --noconfirm lazydocker
        fi
        log_ok "lazydocker instalado correctamente."
        if command -v omarchy-notification-send &>/dev/null; then
            omarchy-notification-send "Lazydocker instalado correctamente" >/dev/null 2>&1 || true
        fi
    fi

    configure_lazydocker
}

uninstall_lazydocker() {
    if ! pacman -Q lazydocker &>/dev/null; then
        log_info "lazydocker no estaba instalado."
        return 0
    fi
    log_info "Desinstalando lazydocker..."
    if [ "$EUID" -ne 0 ]; then
        sudo pacman -Rns --noconfirm lazydocker
    else
        pacman -Rns --noconfirm lazydocker
    fi
    log_ok "lazydocker desinstalado."
}

case "${1:-install}" in
    -s|--status|status)
        show_status
        ;;
    -c|--config|config)
        configure_lazydocker
        ;;
    --uninstall|uninstall)
        uninstall_lazydocker
        ;;
    -h|--help|help)
        show_help
        ;;
    install|"")
        install_lazydocker
        ;;
    *)
        log_err "Opción no reconocida: $1"
        show_help
        exit 1
        ;;
esac
