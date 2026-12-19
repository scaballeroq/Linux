# =============================================================================
# ARCHIVO DE ALIASES (aliases.sh) - Adaptado para Debian Testing (Forky)
# =============================================================================
# Este archivo contiene atajos (aliases) para comandos utilizados frecuentemente.

# 1. NAVEGACIÓN RÁPIDA
alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'
alias ~='cd ~'
alias repo='cd ~/Proyectos'
alias repos='cd ~/Proyectos'
alias dt='cd ~/Proyectos/Linux/DebianTesting'

# 2. MEJORAS DE 'LS' (USANDO EZA)
if command -v eza &> /dev/null; then
    alias ll='eza -l --icons --git --group-directories-first'
    alias la='eza -la --icons --git --group-directories-first'
    alias lt='eza -l --sort=modified --icons --git --group-directories-first'
    alias tree='eza --tree --icons'
else
    alias ll='ls -lh --color=auto --group-directories-first'
    alias la='ls -lAh --color=auto --group-directories-first'
fi

# 3. SEGURIDAD Y PREVENCIÓN DE ERRORES
alias rm='rm -i'
alias cp='cp -i'
alias mv='mv -i'
alias ln='ln -i'
alias chown='chown --preserve-root'
alias chmod='chmod --preserve-root'
alias chgrp='chgrp --preserve-root'

# 4. GESTIÓN DE PAQUETES (APT - Debian Testing)
alias update='sudo apt update'
# Sin -y en full-upgrade para supervisar paquetes eliminados en transiciones de Testing
alias upgrade='sudo apt full-upgrade'
alias install='sudo apt install'
alias remove='sudo apt remove'
alias search='apt search'
alias clean='sudo apt autoremove -y && sudo apt clean'
alias list='apt list --upgradable'

# 5. UTILIDADES MODERNAS (RUST-BASED)
if command -v batcat &> /dev/null; then
    alias bat='batcat'
    alias cat='batcat --paging=never'
    alias less='batcat'
elif command -v bat &> /dev/null; then
    alias cat='bat --paging=never'
    alias less='bat'
fi

command -v duf &> /dev/null && alias df='duf'
command -v du-dust &> /dev/null && alias du='du-dust'
command -v dust &> /dev/null && alias du='dust'
command -v procs &> /dev/null && alias ps='procs'
command -v btm &> /dev/null && alias top='btm'

# 6. VARIOS Y CONTROL DE KERNEL
alias ports='sudo ss -tulanp'
alias myip='curl -fsSL --max-time 5 ifconfig.me'
alias reload='source ~/.bashrc'
alias edit-bashrc='${EDITOR:-nano} ~/.bashrc'
alias edit-aliases='${EDITOR:-nano} ~/.bashrc.d/aliases.sh'
alias c='clear'
alias ff='fastfetch'
alias sysinfo='ff'

# Comprobar versión de kernel activo vs última versión en kernel.org
check-kernel-update() {
    local active_kernel latest_kernel
    active_kernel=$(uname -r)
    latest_kernel=$(curl -fsSL --max-time 5 https://www.kernel.org/releases.json 2>/dev/null \
        | python3 -c "import sys, json; data=json.load(sys.stdin); print(data.get('latest_link', {}).get('version', 'Desconocido'))" 2>/dev/null \
        || echo "Desconocido")

    echo "================================================================="
    echo "🐧 Kernel activo en el sistema:  $active_kernel"
    echo "📌 Última versión en Kernel.org: v$latest_kernel"
    echo "================================================================="

    if [[ "$latest_kernel" == "Desconocido" ]] || [[ -z "$latest_kernel" ]]; then
        echo "⚠️  No se pudo consultar kernel.org (sin conexión o tiempo agotado)."
        return 1
    elif [[ "$active_kernel" != *"$latest_kernel"* ]]; then
        echo "💡 Hay una versión más reciente disponible. Para actualizar ejecuta:"
        echo "   just build-kernel"
    else
        echo "✅ Tu kernel está actualizado a la última versión estable."
    fi
}
alias check-kernel='check-kernel-update'

# 7. VIRTUALIZACIÓN (Libvirt/KVM)
alias vms='virsh list --all'
alias vmstart='virsh start'
alias vmstop='virsh shutdown'
alias vminfo='virsh dominfo'

# 8. IDEs
alias update-antigravity='sudo "${UPDATE_ANTIGRAVITY_PATH:-/usr/local/bin/update-antigravity}"'
alias update-antigravity-ide='sudo "${UPDATE_ANTIGRAVITY_IDE_PATH:-/usr/local/bin/update-antigravity-ide}"'

if [[ $- == *i* ]] && [ -z "${BASH_SETUP_QUIET:-}" ]; then
    echo "✅ Aliases modernizados cargados (APT, Kernel-Check, Rust tools, Seguridad)"
fi
