# =============================================================================
# CONFIGURACIÓN DEL HISTORIAL (history.sh)
# =============================================================================
# Controla cómo bash recuerda los comandos que escribes.

# Cantidad de comandos a recordar en la sesión actual (memoria)
export HISTSIZE=10000

# Cantidad de comandos a guardar en el archivo ~/.bash_history
export HISTFILESIZE=20000

# ignoreboth (ignorespace + ignoredups) + erasedups (elimina duplicados previos)
export HISTCONTROL=ignoreboth:erasedups

# Formato de fecha para el comando 'history'
export HISTTIMEFORMAT="%F %T "

# Añadir al archivo de historial en lugar de sobrescribirlo al salir
shopt -s histappend

# Guardar comandos multilínea como una sola entrada en el historial
shopt -s cmdhist

# Comandos triviales a ignorar en el historial
export HISTIGNORE="ls:ll:la:cd:pwd:exit:clear:history:bg:fg:..:..."

# =============================================================================
# MENSAJE DE CARGA (Solo en shells interactivas)
# =============================================================================
if [[ $- == *i* ]] && [ -z "${BASH_SETUP_QUIET:-}" ]; then
    echo "✅ Historial configurado (10k/20k líneas, ignorar duplicados)"
fi
