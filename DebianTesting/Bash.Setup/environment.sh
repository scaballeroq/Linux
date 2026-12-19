# =============================================================================
# VARIABLES DE ENTORNO (environment.sh)
# =============================================================================
# Este archivo define variables globales que afectan al comportamiento de
# la shell y de los programas que se ejecutan desde ella.

# -----------------------------------------------------------------------------
# 1. EDITORES DE TEXTO
# -----------------------------------------------------------------------------
export EDITOR="${EDITOR:-nano}"
export VISUAL="${VISUAL:-nano}"

# -----------------------------------------------------------------------------
# 2. PAGINADOR (LESS) Y MANUALES (MAN)
# -----------------------------------------------------------------------------
export LESS='-R'

# Códigos de color ANSI para 'man'
export LESS_TERMCAP_mb=$'\e[1;32m'    # Parpadeo (verde)
export LESS_TERMCAP_md=$'\e[1;32m'    # Negrita (verde)
export LESS_TERMCAP_me=$'\e[0m'       # Fin de modo
export LESS_TERMCAP_se=$'\e[0m'       # Fin de standout
export LESS_TERMCAP_so=$'\e[01;33m'   # Standout (amarillo, barra de estado)
export LESS_TERMCAP_ue=$'\e[0m'       # Fin de subrayado
export LESS_TERMCAP_us=$'\e[1;4;31m'  # Subrayado (rojo)

# Compatibilidad con groff moderno en Debian Testing (Forky) y colores en 'man'
export GROFF_NO_SGR=1
export MANPAGER="less -R --use-color -Dd+r -Du+b"

# -----------------------------------------------------------------------------
# 3. PATH (Rutas de ejecutables sin duplicados)
# -----------------------------------------------------------------------------
_bash_setup_prepend_path() {
    local dir="$1"
    if [ -d "$dir" ]; then
        case ":$PATH:" in
            *":$dir:"*) ;;
            *) export PATH="$dir:$PATH" ;;
        esac
    fi
}

_bash_setup_prepend_path "$HOME/.local/bin"
_bash_setup_prepend_path "$HOME/bin"
_bash_setup_prepend_path "$HOME/go/bin"
_bash_setup_prepend_path "$HOME/.cargo/bin"

# Utilidades Podman Quadlets (resuelve symlinks desde ~/.bashrc.d/)
_bash_setup_self="$(readlink -f "${BASH_SOURCE[0]}" 2>/dev/null || printf '%s' "${BASH_SOURCE[0]}")"
_podman_lib_dir="$(cd "$(dirname "$_bash_setup_self")/../Podman/lib" 2>/dev/null && pwd)"
if [ -n "$_podman_lib_dir" ]; then
    _bash_setup_prepend_path "$_podman_lib_dir"
fi
unset _bash_setup_self _podman_lib_dir
unset -f _bash_setup_prepend_path

# -----------------------------------------------------------------------------
# 4. CONTENEDORES, RUNTIMES Y SEGURIDAD
# -----------------------------------------------------------------------------
# Socket de Podman Rootless (Compatibilidad con herramientas Docker)
if [ -z "${DOCKER_HOST:-}" ] && [ -n "${XDG_RUNTIME_DIR:-}" ]; then
    export DOCKER_HOST="unix://$XDG_RUNTIME_DIR/podman/podman.sock"
fi

# Activación de MISE (solo en shells interactivas)
if [[ $- == *i* ]] && command -v mise &> /dev/null; then
    eval "$(mise activate bash)"
fi

# Soporte para GPG en la terminal (solo si hay TTY interactiva)
if [ -t 0 ]; then
    GPG_TTY=$(tty)
    export GPG_TTY
fi

# -----------------------------------------------------------------------------
# 5. VARIOS
# -----------------------------------------------------------------------------
# export TZ='Europe/Madrid'

# Rutas para actualización de Antigravity
export UPDATE_ANTIGRAVITY_PATH="/usr/local/bin/update-antigravity"
export UPDATE_ANTIGRAVITY_IDE_PATH="/usr/local/bin/update-antigravity-ide"

# =============================================================================
# MENSAJE DE CARGA (Solo en shells interactivas)
# =============================================================================
if [[ $- == *i* ]] && [ -z "${BASH_SETUP_QUIET:-}" ]; then
    echo "✅ Variables de entorno aplicadas (PATH, EDITOR, LESS...)"
fi
