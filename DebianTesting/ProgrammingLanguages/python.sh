#!/bin/bash
# python.sh - Instalación de Python + uv vía Mise para Debian 14 Testing (Forky)

set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"

if [ "$EUID" -ne 0 ]; then
    SUDO="sudo"
else
    SUDO=""
fi
export DEBIAN_FRONTEND=noninteractive

PYTHON_VERSION="3.13"

show_help() {
    cat <<EOF
🐍 Instalador de Python $PYTHON_VERSION y uv (vía Mise) - Debian Testing (Forky)

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Instala librerías de desarrollo, Python $PYTHON_VERSION y uv (PEP 668).
  --status, -s      Muestra las versiones instaladas de Python, pip y uv.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE PYTHON Y UV - DEBIAN TESTING (FORKY)"
    echo "================================================================="
    if command -v mise &>/dev/null; then
        echo "• Python (mise): $(mise exec "python@${PYTHON_VERSION}" -- python --version 2>/dev/null || echo '❌ No instalado')"
        echo "• uv (mise):     $(mise exec uv -- uv --version 2>/dev/null || command -v uv &>/dev/null && uv --version 2>/dev/null || echo '❌ No instalado')"
    else
        echo "• Mise:          ❌ No instalado"
    fi
    echo "• Python sistema: $(python3 --version 2>/dev/null || echo 'n/a')"
    echo "================================================================="
}

case "${1:-}" in
    --status|-s|status) show_status; exit 0 ;;
    --help|-h|help) show_help; exit 0 ;;
esac

if ! command -v mise &> /dev/null; then
    echo "❌ Error: 'mise' no está instalado. Por favor ejecuta ./mise.sh primero."
    exit 1
fi

echo "ℹ️ Instalando dependencias de compilación para Python en Debian Forky..."
$SUDO apt-get update -qq
$SUDO apt-get install -y \
    build-essential libssl-dev zlib1g-dev \
    libbz2-dev libreadline-dev libsqlite3-dev curl git \
    libncurses-dev xz-utils tk-dev libxml2-dev libxmlsec1-dev \
    libffi-dev liblzma-dev

echo "ℹ️ Instalando Python ${PYTHON_VERSION} y uv vía Mise (respetando PEP 668)..."
mise use --global "python@${PYTHON_VERSION}"
mise use --global uv@latest

echo "ℹ️ Actualizando pip en Python ${PYTHON_VERSION}..."
mise exec "python@${PYTHON_VERSION}" -- python -m pip install --upgrade pip

echo "✅ Python ${PYTHON_VERSION} y uv configurados correctamente."
