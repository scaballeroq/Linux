#!/usr/bin/env bash
# ==============================================================================
# fstrim.sh - Mantenimiento de SSD NVMe (TRIM semanal y bajo demanda)
# Sistema: Arch Linux / Omarchy 4.6 (Hyprland Wayland)
# Hardware: HP ProBook 455 G10 | SSD NVMe Kioxia KBG50ZNV512G (512 GB)
# ==============================================================================
# Características:
#   - Habilita de forma idempotente fstrim.timer (ejecución semanal systemd).
#   - Diagnóstico rootless (--status) con estado de timer, última ejecución y TRIM.
#   - Ejecución manual bajo demanda (--run) sobre sistemas de archivos montados.
#   - Respeta la configuración nativa de Omarchy 4.6 (ZRAM, WiFi, PipeWire, AMD).
# ==============================================================================

set -euo pipefail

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

if [ "$EUID" -ne 0 ]; then
    SUDO="sudo"
else
    SUDO=""
fi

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
${BOLD}💾 Gestor de Mantenimiento SSD NVMe (fstrim) - Omarchy $(get_omarchy_version)${NC}

${BOLD}Uso:${NC}
  $0 [OPCIÓN]

${BOLD}Opciones:${NC}
  (sin argumentos)   Asegura que fstrim.timer esté habilitado y activo.
  -s, --status       Muestra el estado de fstrim.timer y soporte TRIM en discos.
  -r, --run          Ejecuta TRIM manual inmediato (fstrim -av).
  -h, --help         Muestra esta ayuda.
EOF
}

show_status() {
    local omarchy_ver timer_enabled timer_active
    omarchy_ver=$(get_omarchy_version)
    timer_enabled=$(systemctl is-enabled fstrim.timer 2>/dev/null || echo "deshabilitado")
    timer_active=$(systemctl is-active fstrim.timer 2>/dev/null || echo "inactivo")

    echo -e "${BOLD}=================================================================${NC}"
    echo -e "💾 ${BOLD}ESTADO DE MANTENIMIENTO SSD NVMe (fstrim) - OMARCHY ${omarchy_ver}${NC}"
    echo -e "${BOLD}=================================================================${NC}"
    echo -e "• Servicio timer:      $([ "$timer_enabled" = "enabled" ] && echo "${GREEN}Habilitado ($timer_enabled)${NC}" || echo "${YELLOW}$timer_enabled${NC}")"
    echo -e "• Estado en ejecución: $([ "$timer_active" = "active" ] && echo "${GREEN}Activo ($timer_active)${NC}" || echo "${YELLOW}$timer_active${NC}")"

    if command -v lsblk >/dev/null 2>&1; then
        echo ""
        echo -e "${BOLD}• Soporte DISCARD/TRIM por bloque:${NC}"
        lsblk -d -o NAME,MODEL,SIZE,DISC-GRAN,DISC-MAX 2>/dev/null | sed 's/^/   /' || true
    fi
    echo -e "${BOLD}=================================================================${NC}"
}

enable_timer() {
    if ! command -v fstrim >/dev/null 2>&1; then
        log_err "El binario 'fstrim' (paquete util-linux) no está disponible."
        exit 1
    fi

    if systemctl is-enabled fstrim.timer >/dev/null 2>&1 && systemctl is-active fstrim.timer >/dev/null 2>&1; then
        log_ok "fstrim.timer ya está habilitado y activo (TRIM semanal NVMe)."
        return 0
    fi

    log_info "Habilitando temporizador semanal de mantenimiento SSD NVMe (fstrim.timer)..."
    $SUDO systemctl enable --now fstrim.timer
    log_ok "fstrim.timer habilitado y activo."
}

run_trim() {
    if ! command -v fstrim >/dev/null 2>&1; then
        log_err "El binario 'fstrim' (paquete util-linux) no está disponible."
        exit 1
    fi

    log_info "Ejecutando TRIM manual sobre sistemas de archivos montados (fstrim -av)..."
    $SUDO fstrim -av
    log_ok "TRIM manual completado."
}

ACTION="${1:-enable}"
case "$ACTION" in
    -s|--status)
        show_status
        ;;
    -r|--run)
        run_trim
        ;;
    -h|--help)
        show_help
        ;;
    enable|"")
        enable_timer
        ;;
    *)
        log_err "Opción no reconocida: $ACTION"
        show_help
        exit 1
        ;;
esac
