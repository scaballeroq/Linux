#!/usr/bin/env bash
# neovim.sh - Instalación de Neovim y LazyVim para Debian Testing (Forky) + Wayland

set -euo pipefail

SUDO=""
if [ "${EUID:-$(id -u)}" -ne 0 ]; then
    if command -v sudo >/dev/null 2>&1; then
        SUDO="sudo"
    fi
fi

show_help() {
    cat <<EOF
Uso: $0 [OPCIÓN]

Instala Neovim, dependencias de compilación/búsqueda para LazyVim y wl-clipboard
en Debian Testing (Forky) con soporte Wayland nativo.

Opciones:
  (sin argumentos)    Instala Neovim, dependencias y configura LazyVim si no existe.
  --status, -s        Muestra el estado de Neovim, LazyVim y herramientas auxiliares.
  --help, -h          Muestra esta ayuda.
EOF
}

show_status() {
    echo "=== Estado de Neovim (Debian Testing) ==="
    if command -v nvim >/dev/null 2>&1; then
        echo "• Neovim:       $(nvim --version | head -n1)"
    else
        echo "• Neovim:       no instalado"
    fi
    if [ -x "$HOME/.local/bin/fd" ] || command -v fd >/dev/null 2>&1; then
        echo "• fd:           disponible ($(command -v fd || echo "$HOME/.local/bin/fd"))"
    else
        echo "• fd:           no configurado"
    fi
    for cmd in rg wl-copy git unzip; do
        if command -v "$cmd" >/dev/null 2>&1; then
            echo "• $cmd:         disponible"
        else
            echo "• $cmd:         faltante"
        fi
    done
    if [ -d "$HOME/.config/nvim" ]; then
        echo "• Config nvim:  presente ($HOME/.config/nvim)"
    else
        echo "• Config nvim:  no configurada"
    fi
}

case "${1:-}" in
    --help|-h)
        show_help
        exit 0
        ;;
    --status|-s)
        show_status
        exit 0
        ;;
    "") ;;
    *)
        echo "Opción desconocida: $1" >&2
        show_help >&2
        exit 1
        ;;
esac

PACKAGES=(
    neovim
    build-essential
    ripgrep
    fd-find
    wl-clipboard
    git
    curl
    unzip
)

missing_packages=()
for pkg in "${PACKAGES[@]}"; do
    if ! dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "install ok installed"; then
        missing_packages+=("$pkg")
    fi
done

if [ "${#missing_packages[@]}" -gt 0 ]; then
    if [ "${EUID:-$(id -u)}" -ne 0 ] && [ -z "$SUDO" ]; then
        echo "❌ Error: 'sudo' no está disponible para instalar: ${missing_packages[*]}" >&2
        exit 1
    fi
    echo "ℹ️ Instalando Neovim y dependencias vía APT (${missing_packages[*]})..."
    $SUDO apt-get update -qq
    $SUDO apt-get install -y "${missing_packages[@]}"
else
    echo "✅ Neovim y dependencias APT ya están instalados."
fi

# Configurar symlink para fd (en Debian el binario se llama fdfind)
mkdir -p "$HOME/.local/bin"
if [ -x /usr/bin/fdfind ] && [ ! -e "$HOME/.local/bin/fd" ]; then
    ln -sf /usr/bin/fdfind "$HOME/.local/bin/fd"
    echo "ℹ️ Enlace simbólico creado: ~/.local/bin/fd -> /usr/bin/fdfind"
fi

# LazyVim setup
if [ ! -d "$HOME/.config/nvim" ]; then
    echo "ℹ️ Configurando LazyVim..."
    git clone --depth 1 https://github.com/LazyVim/starter "$HOME/.config/nvim"
    rm -rf "$HOME/.config/nvim/.git"
else
    echo "ℹ️ $HOME/.config/nvim ya existe. Saltando clonación de LazyVim."
fi

echo "✅ Neovim listo ($(nvim --version | head -n1)). Ejecuta 'nvim' y usa ':LazyHealth' para verificar LSPs."
