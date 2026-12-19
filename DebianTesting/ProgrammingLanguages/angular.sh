#!/bin/bash
# angular.sh - Instalación de Angular CLI vía Mise para Debian 14 Testing (Forky)

set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"

show_help() {
    cat <<EOF
🅰️ Instalador de Angular CLI (vía Mise) - Debian Testing (Forky)

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Instala Angular CLI (@angular/cli@latest) de forma global mediante Mise.
  --status, -s      Muestra si Angular CLI está instalado en Mise.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE ANGULAR CLI - DEBIAN TESTING (FORKY)"
    echo "================================================================="
    if command -v mise &>/dev/null; then
        echo "• Angular CLI: $(mise exec npm:@angular/cli -- ng version --json 2>/dev/null | grep -oE '"Angular CLI":[^,]+' || mise which ng 2>/dev/null || echo '❌ No instalado')"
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

echo "ℹ️ Instalando Angular CLI latest..."
mise use --global npm:@angular/cli@latest

echo "✅ Angular CLI instalado correctamente."
