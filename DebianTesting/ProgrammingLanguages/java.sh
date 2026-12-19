#!/bin/bash
# java.sh - Instalación de OpenJDK y dependencias para AutoFirma en Debian 14 Testing (Forky) + GNOME

set -euo pipefail

if [ "$EUID" -ne 0 ]; then
    if command -v sudo &> /dev/null; then
        SUDO="sudo"
    else
        echo "❌ Error: Este script requiere privilegios de superusuario (root o sudo)."
        exit 1
    fi
else
    SUDO=""
fi
export DEBIAN_FRONTEND=noninteractive

show_help() {
    cat <<EOF
☕ Instalador de OpenJDK y Soporte AutoFirma - Debian Testing (Forky) + GNOME

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Instala default-jre, default-jdk y libnss3-tools (para certificados NSS/AutoFirma).
  --status, -s      Muestra la versión de Java, javac y disponibilidad de certutil (libnss3-tools).
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE JAVA (OPENJDK) - DEBIAN TESTING (FORKY)"
    echo "================================================================="
    echo "• java:           $(command -v java &>/dev/null && java -version 2>&1 | head -n1 || echo '❌ No instalado')"
    echo "• javac:          $(command -v javac &>/dev/null && javac -version 2>&1 | head -n1 || echo '❌ No instalado')"
    echo "• libnss3-tools:  $(command -v certutil &>/dev/null && echo '✅ certutil disponible' || echo '❌ No instalado')"
    echo "================================================================="
}

case "${1:-}" in
    --status|-s|status) show_status; exit 0 ;;
    --help|-h|help) show_help; exit 0 ;;
esac

echo "ℹ️ Instalando OpenJDK y dependencias para AutoFirma (libnss3-tools)..."
$SUDO apt-get update -qq
$SUDO apt-get install -y default-jre default-jdk libnss3-tools

echo "✅ OpenJDK y dependencias para AutoFirma instalados correctamente."
