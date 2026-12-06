#!/usr/bin/env bash
# ==============================================================================
# bash-setup.sh - Configurador e Integrador Modular de Bash.Setup en Omarchy 4.6
# Sistema: Arch Linux / Omarchy 4.6 (Bash predeterminado + Hyprland Wayland)
# ==============================================================================
# Características:
#   - Integra los módulos de Bash.Setup/*.sh en ~/.bashrc de forma idempotente.
#   - Preserva la configuración nativa de Omarchy 4.6 (/usr/share/omarchy/default/bash/rc).
#   - Valida sintaxis (bash -n) de todos los módulos antes de activar.
#   - Opciones CLI: --status (-s), --uninstall, --help (-h).
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BASH_SETUP_DIR="$REPO_ROOT/Bash.Setup"
BASHRC_FILE="${HOME}/.bashrc"

MARKER_BEGIN="# >>> Bash.Setup Omarchy >>>"
MARKER_END="# <<< Bash.Setup Omarchy <<<"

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
${BOLD}🐚 Configurador Modular de Bash.Setup - Omarchy $(get_omarchy_version)${NC}

${BOLD}Uso:${NC}
  $0 [OPCIÓN]

${BOLD}Opciones:${NC}
  (sin argumentos)   Valida e integra los módulos de Bash.Setup en ~/.bashrc.
  -s, --status       Muestra el estado de Bash, Omarchy rc y módulos de Bash.Setup.
  --uninstall        Retira el bloque de Bash.Setup de ~/.bashrc.
  -h, --help         Muestra esta ayuda.
EOF
}

validate_modules() {
    local failed=0
    for f in "$BASH_SETUP_DIR"/*.sh; do
        [ -f "$f" ] || continue
        if ! bash -n "$f"; then
            log_err "Error de sintaxis en: $f"
            failed=1
        fi
    done
    return "$failed"
}

remove_block_from_bashrc() {
    [ -f "$BASHRC_FILE" ] || return 0
    if grep -qF "$MARKER_BEGIN" "$BASHRC_FILE"; then
        local tmp_rc
        tmp_rc=$(mktemp)
        awk -v start="$MARKER_BEGIN" -v end="$MARKER_END" '
            $0 == start { skip=1; next }
            $0 == end   { skip=0; next }
            !skip { print }
        ' "$BASHRC_FILE" > "$tmp_rc"
        mv "$tmp_rc" "$BASHRC_FILE"
    fi
}

show_status() {
    local omarchy_ver login_shell
    omarchy_ver=$(get_omarchy_version)
    login_shell=$(getent passwd "$(id -un)" | cut -d: -f7 || echo "${SHELL:-desconocida}")

    echo -e "${BOLD}=================================================================${NC}"
    echo -e "🐚 ${BOLD}ESTADO DE BASH Y BASH.SETUP - OMARCHY ${omarchy_ver}${NC}"
    echo -e "${BOLD}=================================================================${NC}"
    echo -e "• Shell del sistema:     ${CYAN}${login_shell}${NC}"
    echo -e "• Directorio módulos:    ${CYAN}${BASH_SETUP_DIR}${NC}"

    if [ -f "$BASHRC_FILE" ] && grep -q "omarchy/default/bash/rc" "$BASHRC_FILE" 2>/dev/null; then
        echo -e "• Omarchy default rc:    ${GREEN}✅ Cargado en ~/.bashrc${NC}"
    else
        echo -e "• Omarchy default rc:    ${YELLOW}⚠️  No referenciado explícitamente en ~/.bashrc${NC}"
    fi

    if [ -f "$BASHRC_FILE" ] && grep -qE "Bash\.Setup" "$BASHRC_FILE" 2>/dev/null; then
        echo -e "• Integración ~/.bashrc: ${GREEN}✅ Activa${NC}"
    else
        echo -e "• Integración ~/.bashrc: ${YELLOW}❌ No configurada (ejecuta: $0)${NC}"
    fi

    echo ""
    echo -e "${BOLD}• Módulos disponibles en Bash.Setup:${NC}"
    for f in "$BASH_SETUP_DIR"/*.sh; do
        [ -f "$f" ] || continue
        local base
        base=$(basename "$f")
        [ "$base" = "setup.sh" ] && continue
        if bash -n "$f" 2>/dev/null; then
            echo -e "   ${GREEN}✓${NC} $base"
        else
            echo -e "   ${RED}✘${NC} $base (error de sintaxis)"
        fi
    done
    echo -e "${BOLD}=================================================================${NC}"
}

apply_bash_setup() {
    if [ ! -d "$BASH_SETUP_DIR" ]; then
        log_err "No se encontró el directorio $BASH_SETUP_DIR"
        exit 1
    fi

    log_info "Validando sintaxis de los módulos en $BASH_SETUP_DIR..."
    validate_modules
    log_ok "Todos los módulos tienen sintaxis válida."

    if [ ! -f "$BASHRC_FILE" ]; then
        touch "$BASHRC_FILE"
    fi

    if grep -qF "$MARKER_BEGIN" "$BASHRC_FILE"; then
        remove_block_from_bashrc
        log_info "Actualizando bloque existente de Bash.Setup en $BASHRC_FILE..."
    elif grep -q 'Bash\.Setup' "$BASHRC_FILE" 2>/dev/null; then
        log_warn "Se detectó una integración manual/previa de Bash.Setup en $BASHRC_FILE; no se duplica."
        echo "💡 Ejecuta 'source ~/.bashrc' para recargar los módulos actualizados."
        return 0
    else
        cp "$BASHRC_FILE" "${BASHRC_FILE}.bak.$(date +%Y%m%d%H%M%S)"
        log_info "Backup de ~/.bashrc creado antes de modificar."
    fi

    cat <<EOF >> "$BASHRC_FILE"
$MARKER_BEGIN
BASH_SETUP_DIR="$BASH_SETUP_DIR"
if [ -d "\$BASH_SETUP_DIR" ]; then
    for f in "\$BASH_SETUP_DIR"/*.sh; do
        [ "\$(basename "\$f")" != "setup.sh" ] && [ -r "\$f" ] && source "\$f"
    done
    unset f
fi
$MARKER_END
EOF

    log_ok "Integración de Bash.Setup configurada en $BASHRC_FILE."
    if command -v omarchy-notification-send >/dev/null 2>&1; then
        omarchy-notification-send "Bash.Setup configurado en ~/.bashrc" >/dev/null 2>&1 || true
    fi
    echo "💡 Ejecuta 'source ~/.bashrc' (o 'reload') para aplicar los cambios en esta terminal."
}

uninstall_bash_setup() {
    if [ -f "$BASHRC_FILE" ] && grep -qF "$MARKER_BEGIN" "$BASHRC_FILE"; then
        remove_block_from_bashrc
        log_ok "Bloque de Bash.Setup retirado de $BASHRC_FILE."
    else
        log_info "No se encontró bloque gestionado de Bash.Setup en $BASHRC_FILE."
    fi
}

case "${1:-apply}" in
    -s|--status|status)
        show_status
        ;;
    --uninstall|uninstall)
        uninstall_bash_setup
        ;;
    -h|--help|help)
        show_help
        ;;
    apply|"")
        apply_bash_setup
        ;;
    *)
        log_err "Opción no reconocida: $1"
        show_help
        exit 1
        ;;
esac
