#!/bin/bash
# nodejs.sh - Instalación de Node.js LTS vía Mise para Debian 14 Testing (Forky)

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
🟢 Instalador de Node.js LTS (vía Mise) - Debian Testing (Forky)

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Instala dependencias de compilación (node-gyp), Node.js LTS y Corepack.
  --status, -s      Muestra la versión de Node.js, npm y pnpm/yarn gestionados por Mise.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE NODE.JS - DEBIAN TESTING (FORKY)"
    echo "================================================================="
    if command -v mise &>/dev/null; then
        echo "• Node (mise): $(mise exec node@lts -- node -v 2>/dev/null || echo '❌ No instalado')"
        echo "• npm (mise):  $(mise exec node@lts -- npm -v 2>/dev/null || echo '❌ No instalado')"
    else
        echo "• Mise:        ❌ No instalado"
    fi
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

echo "ℹ️ Instalando dependencias de compilación para Node.js (necesarias para node-gyp)..."
$SUDO apt-get update -qq
$SUDO apt-get install -y build-essential curl python3 g++ make

echo "ℹ️ Instalando Node.js LTS vía Mise..."
mise use --global node@lts

echo "ℹ️ Configurando Corepack (pnpm/yarn)..."
mise exec node@lts -- corepack enable 2>/dev/null || true
mise reshim

echo "✅ Node.js LTS, npm y Corepack configurados correctamente."
