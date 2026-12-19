#!/bin/bash
# mise.sh - Instalador de Mise (Gestor de Versiones) para Debian 14 Testing (Forky)

set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"

if [ "$EUID" -ne 0 ]; then
    SUDO="sudo"
else
    SUDO=""
fi
export DEBIAN_FRONTEND=noninteractive

show_help() {
    cat <<EOF
🔧 Instalador de Mise (Language Version Manager) - Debian Testing (Forky)

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Instala Mise desde su repositorio APT oficial y configura ~/.bashrc.d/mise.sh.
  --status, -s      Muestra la versión de Mise y los runtimes activos.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE MISE - DEBIAN TESTING (FORKY)"
    echo "================================================================="
    if command -v mise &>/dev/null; then
        echo "• Mise:         ✅ $(mise --version 2>/dev/null)"
        echo "• Config bash:  $([ -f "$HOME/.bashrc.d/mise.sh" ] && echo '✅ ~/.bashrc.d/mise.sh' || echo '⚠️ No en .bashrc.d')"
        echo "• Runtimes:"
        mise list 2>/dev/null || echo "  (ninguno configurado aún)"
    else
        echo "• Mise:         ❌ No instalado"
    fi
    echo "================================================================="
}

case "${1:-}" in
    --status|-s|status) show_status; exit 0 ;;
    --help|-h|help) show_help; exit 0 ;;
esac

if command -v mise &> /dev/null; then
    echo "✅ Mise ya está instalado ($(mise --version 2>/dev/null))."
else
    echo "ℹ️ Instalando dependencias..."
    $SUDO apt-get update -qq
    $SUDO apt-get install -y curl gpg ca-certificates

    echo "ℹ️ Añadiendo repositorio de Mise..."
    $SUDO mkdir -p -m 755 /etc/apt/keyrings
    if [ ! -f /etc/apt/keyrings/mise-archive-keyring.gpg ]; then
        curl -fsSL https://mise.jdx.dev/gpg-key.pub | $SUDO gpg --dearmor -o /etc/apt/keyrings/mise-archive-keyring.gpg
    fi
    echo "deb [signed-by=/etc/apt/keyrings/mise-archive-keyring.gpg arch=$(dpkg --print-architecture)] https://mise.jdx.dev/deb stable main" | $SUDO tee /etc/apt/sources.list.d/mise.list > /dev/null

    echo "ℹ️ Instalando Mise..."
    $SUDO apt-get update -qq
    $SUDO apt-get install -y mise
fi

# Configuración Modular
if [ -d "/etc/bashrc.d" ] || [ -d "$HOME/.bashrc.d" ]; then
    mkdir -p "$HOME/.bashrc.d"
    cat <<'EOF' > "$HOME/.bashrc.d/mise.sh"
# Mise (Language Version Manager)
eval "$(mise activate bash)"
EOF
    echo "✅ Configuración modular de Mise creada en ~/.bashrc.d/mise.sh"
else
    if ! grep -q "mise activate bash" "$HOME/.bashrc" 2>/dev/null; then
        printf '\n# Mise (Language Version Manager)\neval "$(mise activate bash)"\n' >> "$HOME/.bashrc"
    fi
fi

echo "✅ Mise listo. Reinicia tu terminal o ejecuta: source ~/.bashrc"
