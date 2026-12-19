# =============================================================================
# OPCIONES DE LA SHELL (options.sh)
# =============================================================================
# Configura el comportamiento interno de Bash mediante 'shopt' y 'bind'.

# -----------------------------------------------------------------------------
# NAVEGACIÓN Y ERRORES
# -----------------------------------------------------------------------------
# cdspell: Corrige pequeños errores tipográficos en los comandos cd.
shopt -s cdspell

# dirspell: Corrige errores tipográficos en nombres de directorio al autocompletar.
shopt -s dirspell 2>/dev/null || true

# autocd: Permite entrar en un directorio escribiendo solo su nombre.
shopt -s autocd

# -----------------------------------------------------------------------------
# EXPANSIÓN DE ARCHIVOS (GLOBBING)
# -----------------------------------------------------------------------------
# globstar: Habilita el uso de '**' para buscar de forma recursiva.
shopt -s globstar

# -----------------------------------------------------------------------------
# INTERFAZ Y VENTANA
# -----------------------------------------------------------------------------
# checkwinsize: Verifica el tamaño de la ventana después de cada comando.
shopt -s checkwinsize

# -----------------------------------------------------------------------------
# AUTOCOMPLETADO Y MENSAJE DE CARGA (Solo en shells interactivas)
# -----------------------------------------------------------------------------
if [[ $- == *i* ]]; then
    # Ignorar mayúsculas/minúsculas al tabular
    bind 'set completion-ignore-case on'
    # Tratar guiones y guiones bajos como equivalentes al tabular
    bind 'set completion-map-case on'
    # Mostrar lista de opciones inmediatamente si hay ambigüedad
    bind 'set show-all-if-ambiguous on'
    # Colorear tipos de archivo en las sugerencias de autocompletado
    bind 'set colored-stats on'
    # Añadir '/' al final de enlaces simbólicos a directorios al tabular
    bind 'set mark-symlinked-directories on'

    if [ -z "${BASH_SETUP_QUIET:-}" ]; then
        echo "✅ Opciones de Shell activadas (autocd, globstar, corrección errores...)"
    fi
fi
