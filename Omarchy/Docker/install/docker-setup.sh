#!/usr/bin/env bash
# =============================================================================
# docker-setup.sh - Configuración de Docker & Lazydocker para Omarchy 4.6
# Sistema: Arch Linux / Omarchy 4.6 (Hyprland Wayland)
# =============================================================================
# Características:
#   - Verifica Docker, Docker Compose, Buildx y Lazydocker (vía omarchy-pkg-add).
#   - Respeta la activación por socket (docker.socket) nativa de Omarchy 4.6
#     (o habilita docker.service con --enable-service).
#   - Respeta la seguridad por defecto de Omarchy 4.6 (el usuario NO se añade
#     al grupo 'docker' salvo que se pase --sudoless, delegando en
#     omarchy-setup-security-sudoless-docker).
#   - Preserva la configuración DNS/BIP de Omarchy en /etc/docker/daemon.json
#     (172.17.0.1 para UFW/systemd-resolved) y añade rotación de logs y live-restore.
#   - Crea la red puente global 'proxy-net' para Traefik y proyectos locales.
#   - Inicializa la configuración de Lazydocker (~/.config/lazydocker/config.yml).
#   - Opciones CLI: --status (-s), --sudoless, --enable-service, --help (-h).
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

BOLD=$'\033[1m'
RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[1;33m'
CYAN=$'\033[0;36m'
NC=$'\033[0m'

log_info() { echo -e "${CYAN}ℹ️  $1${NC}"; }
log_ok()   { echo -e "${GREEN}✅ $1${NC}"; }
log_warn() { echo -e "${YELLOW}⚠️  $1${NC}"; }
log_err()  { echo -e "${RED}❌ $1${NC}"; }

ENABLE_SERVICE=false
ENABLE_SUDOLESS=false

get_omarchy_version() {
    if command -v omarchy-version >/dev/null 2>&1; then
        omarchy-version 2>/dev/null || echo "4.6"
    elif [ -f /usr/share/omarchy/version ]; then
        cat /usr/share/omarchy/version 2>/dev/null || echo "4.6"
    else
        echo "4.6"
    fi
}

notify_omarchy() {
    local msg="$1"
    if command -v omarchy-notification-send >/dev/null 2>&1; then
        omarchy-notification-send "$msg" >/dev/null 2>&1 || true
    fi
}

show_help() {
    cat << EOF
${BOLD}🐳 Configurador de Docker & Lazydocker - Omarchy $(get_omarchy_version)${NC}

${BOLD}Uso:${NC}
  $0 [OPCIÓN]

${BOLD}Opciones:${NC}
  (sin argumentos)   Configura docker.socket, daemon.json, proxy-net y Lazydocker (sin tocar grupo docker).
  --sudoless         Habilita Docker sin sudo (vía omarchy-setup-security-sudoless-docker).
  --enable-service   Habilita también docker.service en el arranque (en lugar de solo socket).
  -s, --status       Muestra el estado de Docker, socket, grupo, daemon.json, proxy-net y Lazydocker.
  -h, --help         Muestra esta ayuda.
EOF
}

require_non_root() {
    if [ "$EUID" -eq 0 ]; then
        log_err "Este script NO debe ejecutarse como root."
        log_err "Ejecútalo con tu usuario normal (solicitará sudo cuando sea necesario)."
        exit 1
    fi
}

show_status() {
    local omarchy_ver socket_state service_state group_state net_state
    omarchy_ver=$(get_omarchy_version)

    echo -e "${BOLD}=================================================================${NC}"
    echo -e "🐳 ${BOLD}ESTADO DE DOCKER & LAZYDOCKER - OMARCHY ${omarchy_ver}${NC}"
    echo -e "${BOLD}=================================================================${NC}"

    if command -v docker &>/dev/null; then
        echo -e "• Docker CLI:           ${GREEN}✅ $(docker --version)${NC}"
    else
        echo -e "• Docker CLI:           ${RED}❌ No instalado${NC}"
    fi

    if docker compose version &>/dev/null; then
        echo -e "• Docker Compose:       ${GREEN}✅ $(docker compose version)${NC}"
    else
        echo -e "• Docker Compose:       ${YELLOW}❌ No disponible${NC}"
    fi

    if command -v lazydocker &>/dev/null; then
        echo -e "• Lazydocker:           ${GREEN}✅ $(lazydocker --version | head -1)${NC}"
    else
        echo -e "• Lazydocker:           ${YELLOW}⚠️  No instalado (usa: just lazydocker-install)${NC}"
    fi

    socket_state=$(systemctl is-enabled docker.socket 2>/dev/null || true)
    socket_state="${socket_state:-unknown}"
    if systemctl is-active docker.socket &>/dev/null; then
        echo -e "• docker.socket:        ${GREEN}✅ Activo ($socket_state)${NC}"
    else
        echo -e "• docker.socket:        ${YELLOW}⚪ Inactivo ($socket_state)${NC}"
    fi

    service_state=$(systemctl is-enabled docker.service 2>/dev/null || true)
    service_state="${service_state:-unknown}"
    if systemctl is-active docker.service &>/dev/null; then
        echo -e "• docker.service:       ${GREEN}✅ En ejecución ($service_state)${NC}"
    else
        echo -e "• docker.service:       ${CYAN}⚪ En espera / bajo demanda ($service_state)${NC}"
    fi

    if command -v omarchy-sudo-docker &>/dev/null; then
        if ! omarchy-sudo-docker --configured; then
            if ! omarchy-sudo-docker; then
                echo -e "• Docker sin sudo:      ${GREEN}✅ Habilitado y activo en esta sesión${NC}"
            else
                echo -e "• Docker sin sudo:      ${YELLOW}⚠️  Habilitado (requiere reiniciar para aplicar)${NC}"
            fi
        else
            echo -e "• Docker sin sudo:      ${CYAN}🔒 Deshabilitado (seguridad Omarchy por defecto vía sudo/polkit)${NC}"
        fi
    elif id -nG "$USER" | grep -qw "docker"; then
        echo -e "• Grupo 'docker':       ${GREEN}✅ $USER pertenece al grupo${NC}"
    else
        echo -e "• Grupo 'docker':       ${CYAN}🔒 $USER NO está en 'docker' (usa sudo/polkit)${NC}"
    fi

    if [ -f /etc/docker/daemon.json ]; then
        echo -e "• daemon.json:          ${GREEN}✅ Presente (/etc/docker/daemon.json)${NC}"
    else
        echo -e "• daemon.json:          ${YELLOW}⚠️  No existe${NC}"
    fi

    if command -v ufw-docker &>/dev/null; then
        if grep -q "BEGIN UFW AND DOCKER" /etc/ufw/after.rules 2>/dev/null; then
            echo -e "• Protección ufw-docker: ${GREEN}✅ Activa (/etc/ufw/after.rules)${NC}"
        else
            echo -e "• Protección ufw-docker: ${YELLOW}⚠️  Sin reglas en /etc/ufw/after.rules${NC}"
        fi
    fi

    if docker info &>/dev/null; then
        if docker network inspect proxy-net &>/dev/null; then
            echo -e "• Red 'proxy-net':      ${GREEN}✅ Creada y lista${NC}"
        else
            echo -e "• Red 'proxy-net':      ${YELLOW}⚠️  No creada aún${NC}"
        fi
        local df_summary
        df_summary=$(docker system df --format '{{.Type}}: {{.Size}} (reclamable: {{.Reclaimable}})' 2>/dev/null | paste -sd ' | ' - || true)
        [ -n "$df_summary" ] && echo -e "• Uso de disco Docker:  ${CYAN}${df_summary}${NC}"
    else
        echo -e "• Red 'proxy-net':      ${CYAN}⚪ Sin acceso al daemon (requiere grupo docker o daemon activo)${NC}"
    fi

    echo -e "${BOLD}=================================================================${NC}"
}

verify_omarchy_tools() {
    log_info "Verificando herramientas de contenedores en Omarchy $(get_omarchy_version)..."

    if ! command -v docker &>/dev/null || ! docker compose version &>/dev/null; then
        log_info "Instalando paquetes base de Docker..."
        if command -v omarchy-pkg-add &>/dev/null; then
            omarchy-pkg-add docker docker-compose docker-buildx
        else
            sudo pacman -S --needed --noconfirm docker docker-compose docker-buildx
        fi
    else
        log_ok "Docker detectado: $(docker --version)"
        log_ok "Docker Compose detectado: $(docker compose version)"
    fi

    if [ -f "$SCRIPT_DIR/lazydocker.sh" ]; then
        bash "$SCRIPT_DIR/lazydocker.sh"
    elif ! command -v lazydocker &>/dev/null; then
        log_info "Instalando lazydocker..."
        if command -v omarchy-pkg-add &>/dev/null; then
            omarchy-pkg-add lazydocker
        else
            sudo pacman -S --needed --noconfirm lazydocker
        fi
    fi
}

configure_docker_service() {
    log_info "Configurando activación systemd de Docker..."

    if [ "$ENABLE_SERVICE" = true ]; then
        if ! systemctl is-enabled docker.service &>/dev/null; then
            sudo systemctl enable docker.service
            log_ok "docker.service habilitado en el arranque."
        else
            log_ok "docker.service ya estaba habilitado."
        fi
    else
        # Omarchy 4.6 usa activación por socket para arranque rápido
        if ! systemctl is-enabled docker.socket &>/dev/null; then
            sudo systemctl enable docker.socket
            log_ok "docker.socket habilitado (activación bajo demanda Omarchy 4.6)."
        else
            log_ok "docker.socket ya habilitado (activación bajo demanda)."
        fi
    fi

    if ! systemctl is-active docker.socket &>/dev/null; then
        sudo systemctl start docker.socket
    fi

    if ! systemctl is-active docker.service &>/dev/null; then
        log_info "Iniciando docker.service para finalizar la configuración..."
        sudo systemctl start docker.service
        log_ok "docker.service iniciado."
    else
        log_ok "docker.service en ejecución."
    fi
}

configure_docker_group() {
    if [ "$ENABLE_SUDOLESS" = true ]; then
        if command -v omarchy-setup-security-sudoless-docker &>/dev/null; then
            log_info "Configurando Docker sin sudo mediante omarchy-setup-security-sudoless-docker..."
            omarchy-setup-security-sudoless-docker
        else
            if ! getent group docker >/dev/null; then
                sudo groupadd docker
            fi
            if ! id -nG "$USER" | grep -qw "docker"; then
                sudo usermod -aG docker "$USER"
                log_ok "Usuario '$USER' añadido al grupo 'docker' (reinicia sesión o usa 'newgrp docker')."
            else
                log_ok "El usuario '$USER' ya pertenece al grupo 'docker'."
            fi
        fi
    else
        if command -v omarchy-sudo-docker &>/dev/null && omarchy-sudo-docker --configured; then
            log_info "Seguridad Omarchy: Docker requiere sudo/polkit por defecto."
            log_info "Para habilitar Docker sin sudo: Menú Omarchy > Configurar > Seguridad > Docker sin sudo (o usa --sudoless)."
        elif id -nG "$USER" | grep -qw "docker"; then
            log_ok "Docker sin sudo ya configurado para '$USER'."
        else
            log_info "Seguridad activa: '$USER' no pertenece al grupo 'docker' (usa sudo/polkit o --sudoless)."
        fi
    fi
}

configure_daemon_json() {
    log_info "Optimizando /etc/docker/daemon.json (preservando DNS/BIP de Omarchy)..."

    local daemon_conf="/etc/docker/daemon.json"
    local tmp_conf
    tmp_conf=$(mktemp)
    trap 'rm -f "$tmp_conf"' RETURN

    if [ ! -f "$daemon_conf" ]; then
        sudo mkdir -p /etc/docker
        cat > "$tmp_conf" <<'EOF'
{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "25m",
    "max-file": "5"
  },
  "dns": ["172.17.0.1"],
  "bip": "172.17.0.1/16",
  "live-restore": true,
  "max-concurrent-downloads": 8,
  "max-concurrent-uploads": 8,
  "builder": {
    "gc": {
      "enabled": true,
      "defaultKeepStorage": "10GB"
    }
  },
  "default-address-pools": [
    {
      "base": "172.28.0.0/16",
      "size": 24
    }
  ]
}
EOF
        sudo install -m 644 "$tmp_conf" "$daemon_conf"
        log_ok "$daemon_conf creado con configuración Omarchy 4.6."
        sudo systemctl restart docker.service
        return 0
    fi

    # Si ya existe, fusionar opciones recomendadas sin sobreescribir dns/bip de Omarchy
    if command -v python3 &>/dev/null; then
        local changed
        changed=$(python3 - "$daemon_conf" "$tmp_conf" <<'PYEOF'
import json, sys

src, dst = sys.argv[1], sys.argv[2]
with open(src, "r", encoding="utf-8") as f:
    data = json.load(f)

updated = False
defaults = {
    "live-restore": True,
    "max-concurrent-downloads": 8,
    "max-concurrent-uploads": 8,
    "builder": {"gc": {"enabled": True, "defaultKeepStorage": "10GB"}},
    "default-address-pools": [{"base": "172.28.0.0/16", "size": 24}],
}
for k, v in defaults.items():
    if k not in data:
        data[k] = v
        updated = True

if updated:
    with open(dst, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=4)
        f.write("\n")
    print("yes")
else:
    print("no")
PYEOF
)
        if [ "$changed" = "yes" ]; then
            sudo install -m 644 "$tmp_conf" "$daemon_conf"
            log_ok "$daemon_conf actualizado (live-restore y default-address-pools añadidos)."
            sudo systemctl restart docker.service
        else
            log_ok "$daemon_conf ya contiene las optimizaciones recomendadas."
        fi
    else
        log_info "$daemon_conf ya existe (python3 no disponible para fusión segura, se mantiene actual)."
    fi
}

configure_global_network() {
    log_info "Verificando red puente global 'proxy-net'..."

    if sudo docker network inspect proxy-net &>/dev/null; then
        log_ok "Red 'proxy-net' lista."
    else
        if sudo docker network create proxy-net >/dev/null; then
            log_ok "Red 'proxy-net' creada con éxito."
        else
            log_warn "No se pudo crear la red 'proxy-net'."
        fi
    fi
}

summary() {
    echo ""
    echo "============================================"
    log_ok "Configuración de Docker & Lazydocker completada (Omarchy $(get_omarchy_version))"
    echo "============================================"
    echo ""
    echo "🚀 Comandos disponibles:"
    echo "  - Interfaz TUI:          lazydocker (o atajo: lzd)"
    echo "  - Crear proyectos:       dutils create <template> <nombre>"
    echo "  - Servicios globales:    dutils shared up"
    echo "  - Verificar estado:      $0 --status"
    if [ "$ENABLE_SUDOLESS" = true ] && ! id -nG "$USER" | grep -qw "docker"; then
        echo "  - Activar grupo ahora:   newgrp docker"
    fi
    echo ""
    notify_omarchy "Docker y Lazydocker configurados en Omarchy"
}

main() {
    while [ $# -gt 0 ]; do
        case "$1" in
            -s|--status|status)
                show_status
                exit 0
                ;;
            --enable-service)
                ENABLE_SERVICE=true
                shift
                ;;
            --sudoless)
                ENABLE_SUDOLESS=true
                shift
                ;;
            -h|--help|help)
                show_help
                exit 0
                ;;
            *)
                log_err "Opción no reconocida: $1"
                show_help
                exit 1
                ;;
        esac
    done

    echo "============================================"
    echo "  Configuración de Docker & Lazydocker (Omarchy $(get_omarchy_version))"
    echo "============================================"
    echo ""

    require_non_root
    verify_omarchy_tools
    configure_docker_service
    configure_docker_group
    configure_daemon_json
    configure_global_network
    summary
}

main "$@"
