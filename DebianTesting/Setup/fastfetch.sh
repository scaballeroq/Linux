#!/bin/bash
# fastfetch.sh - Instalación y configuración de Fastfetch (Optimizado) para Debian Testing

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
⚡ Instalador y Configurador de Fastfetch - Debian Testing

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Instala Fastfetch (si falta) y aplica config.jsonc.
  --status, -s      Muestra si Fastfetch y su archivo de configuración están instalados.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE FASTFETCH - DEBIAN TESTING"
    echo "================================================================="
    echo "• Fastfetch:    $(command -v fastfetch &>/dev/null && fastfetch --version 2>/dev/null || echo '❌ No instalado')"
    echo "• config.jsonc: $([ -f "$HOME/.config/fastfetch/config.jsonc" ] && echo '✅ Configurado' || echo '❌ No')"
    echo "================================================================="
}

case "${1:-}" in
    --status|-s|status) show_status; exit 0 ;;
    --help|-h|help) show_help; exit 0 ;;
esac

if ! command -v fastfetch &>/dev/null; then
    echo "ℹ️ Instalando Fastfetch..."
    $SUDO apt-get update -qq
    $SUDO apt-get install -y fastfetch
else
    echo "✅ Fastfetch ya está instalado."
fi

# Asegurar directorio de configuración
mkdir -p "$HOME/.config/fastfetch"

# Copiar configuración local
if [ -f "$SCRIPT_DIR/config.jsonc" ]; then
    echo "ℹ️ Aplicando configuración personalizada desde $SCRIPT_DIR/config.jsonc..."
    cp "$SCRIPT_DIR/config.jsonc" "$HOME/.config/fastfetch/config.jsonc"
fi

echo "✅ Fastfetch instalado y configurado."
fastfetch
