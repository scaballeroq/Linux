#!/bin/bash
# shell.sh - Instalación de herramientas modernas de terminal y prompt Starship para Debian 14 Testing (Forky)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ "$EUID" -ne 0 ]; then
    SUDO="sudo"
else
    SUDO=""
fi
export DEBIAN_FRONTEND=noninteractive

show_help() {
    cat <<EOF
🐚 Instalador de Herramientas Shell Modernas y Starship - Debian Testing

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Instala eza, bat, fzf, zoxide, ripgrep, fd-find, duf, tealdeer, Starship y enlaza Bash.Setup.
  --bash-setup      Solo enlaza Bash.Setup/*.sh en ~/.bashrc.d y configura su carga en ~/.bashrc.
  --status, -s      Muestra el estado de las herramientas y configuración de Starship y ~/.bashrc.d.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE HERRAMIENTAS SHELL - DEBIAN TESTING"
    echo "================================================================="
    for cmd in eza batcat fdfind fzf zoxide rg duf tldr starship; do
        printf "  • %-12s %s\n" "$cmd:" "$(command -v "$cmd" &>/dev/null && echo '✅ Instalado' || echo '❌ No')"
    done
    echo "  • starship.toml: $([ -f "$HOME/.config/starship.toml" ] && echo '✅ Configurado' || echo '❌ No')"
    echo "  • ~/.bashrc.d:   $(grep -q 'bashrc.d' "$HOME/.bashrc" 2>/dev/null && echo '✅ Cargado en ~/.bashrc' || echo '❌ No cargado en ~/.bashrc')"
    echo "================================================================="
}

configure_bash_setup() {
    local bash_setup_dir
    bash_setup_dir="$(cd "$SCRIPT_DIR/../Bash.Setup" 2>/dev/null && pwd || true)"

    mkdir -p "$HOME/.bashrc.d"

    if [ -n "$bash_setup_dir" ] && [ -d "$bash_setup_dir" ]; then
        echo "ℹ️ Enlazando scripts modulares de Bash.Setup en ~/.bashrc.d/..."
        for f in "$bash_setup_dir"/*.sh; do
            [ -e "$f" ] || continue
            ln -sf "$f" "$HOME/.bashrc.d/$(basename "$f")"
        done
    fi

    touch "$HOME/.bashrc"
    if ! grep -q '\.bashrc\.d' "$HOME/.bashrc" 2>/dev/null; then
        cat <<'EOF' >> "$HOME/.bashrc"

# Cargar scripts modulares de ~/.bashrc.d/
if [ -d "$HOME/.bashrc.d" ]; then
    for _bashrc_script in "$HOME/.bashrc.d"/*.sh; do
        [ -r "$_bashrc_script" ] && . "$_bashrc_script"
    done
    unset _bashrc_script
fi
EOF
        echo "✅ Carga automática de ~/.bashrc.d/*.sh añadida a ~/.bashrc"
    else
        echo "✅ ~/.bashrc ya carga ~/.bashrc.d/"
    fi
}

case "${1:-}" in
    --bash-setup) configure_bash_setup; exit 0 ;;
    --status|-s|status) show_status; exit 0 ;;
    --help|-h|help) show_help; exit 0 ;;
esac

CODENAME=$(grep '^VERSION_CODENAME=' /etc/os-release | cut -d= -f2 || echo "forky")

echo "ℹ️ Instalando utilidades de terminal modernas en Debian Testing ($CODENAME)..."
$SUDO apt-get update -qq
$SUDO apt-get install -y eza bat fzf zoxide ripgrep fd-find duf
$SUDO apt-get install -y -qq tealdeer 2>/dev/null || true

# En Debian, bat y fd se instalan como batcat y fdfind
echo "ℹ️ Configurando symlinks locales para bat y fd..."
mkdir -p "$HOME/.local/bin"
[ -f /usr/bin/batcat ] && ln -sf /usr/bin/batcat "$HOME/.local/bin/bat"
[ -f /usr/bin/fdfind ] && ln -sf /usr/bin/fdfind "$HOME/.local/bin/fd"

echo "✅ Utilidades de terminal instaladas correctamente."

if ! command -v starship &>/dev/null; then
    echo "ℹ️ Instalando prompt ultra-rápido Starship..."
    curl -sS https://starship.rs/install.sh | sh -s -- -y
else
    echo "✅ Starship ya está instalado."
fi

# Configuración Modular
if [ -d "/etc/bashrc.d" ] || [ -d "$HOME/.bashrc.d" ]; then
    mkdir -p "$HOME/.bashrc.d"
    cat <<'EOF' > "$HOME/.bashrc.d/starship.sh"
# Starship Prompt Configuration
eval "$(starship init bash)"
EOF
    echo "✅ Configuración modular de Starship creada en ~/.bashrc.d/starship.sh"
else
    if ! grep -q "starship init bash" "$HOME/.bashrc" 2>/dev/null; then
        printf '\n# Starship Prompt\neval "$(starship init bash)"\n' >> "$HOME/.bashrc"
    fi
fi

# Copiar tema personalizado de Starship
mkdir -p "$HOME/.config"
if [ -f "$SCRIPT_DIR/starship.toml" ]; then
    cp "$SCRIPT_DIR/starship.toml" "$HOME/.config/starship.toml"
fi

# Enlazar Bash.Setup/*.sh y asegurar carga automática en ~/.bashrc
configure_bash_setup

echo "✅ Instalación de shell moderna completada en Debian Testing."
