#!/bin/bash
# dotnet.sh - Instalación de .NET SDK vía Mise para Debian 14 Testing (Forky)

set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"

DOTNET_VERSION="10"

show_help() {
    cat <<EOF
🔷 Instalador de .NET SDK (vía Mise) - Debian Testing (Forky)

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Instala .NET SDK ${DOTNET_VERSION} de forma global mediante Mise.
  --status, -s      Muestra la versión de .NET SDK configurada.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE .NET SDK - DEBIAN TESTING (FORKY)"
    echo "================================================================="
    if command -v mise &>/dev/null; then
        echo "• dotnet (mise): $(mise exec "dotnet@${DOTNET_VERSION}" -- dotnet --version 2>/dev/null || echo '❌ No instalado')"
    else
        echo "• Mise:          ❌ No instalado"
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

echo "ℹ️ Instalando .NET SDK ${DOTNET_VERSION}..."
mise use --global "dotnet@${DOTNET_VERSION}"

echo "✅ .NET SDK ${DOTNET_VERSION} instalado correctamente."
