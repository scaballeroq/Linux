#!/bin/bash
# yt-dlp-setup.sh - Instalación de dependencias para yt-dlp y multimedia para Debian Testing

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
🎬 Instalador de yt-dlp y Motor JS - Debian Testing

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Instala yt-dlp, ffmpeg y Deno (vía Mise) o Node.js como respaldo.
  --status, -s      Muestra las versiones instaladas de yt-dlp, ffmpeg y Deno/Node.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE YT-DLP Y MULTIMEDIA - DEBIAN TESTING"
    echo "================================================================="
    echo "• yt-dlp:  $(command -v yt-dlp &>/dev/null && yt-dlp --version 2>/dev/null || echo '❌ No instalado')"
    echo "• ffmpeg:  $(command -v ffmpeg &>/dev/null && ffmpeg -version 2>/dev/null | head -n1 || echo '❌ No instalado')"
    echo "• deno:    $(command -v deno &>/dev/null && deno --version 2>/dev/null | head -n1 || echo '❌ No instalado')"
    echo "================================================================="
}

case "${1:-}" in
    --status|-s|status) show_status; exit 0 ;;
    --help|-h|help) show_help; exit 0 ;;
esac

CODENAME=$(grep '^VERSION_CODENAME=' /etc/os-release | cut -d= -f2 || echo "forky")

echo "ℹ️ Instalando yt-dlp y FFMPEG vía APT en Debian Testing ($CODENAME)..."
$SUDO apt-get update -qq
$SUDO apt-get install -y yt-dlp ffmpeg

echo "ℹ️ Configurando motor JavaScript (Deno) vía Mise..."
# yt-dlp utiliza motores JS para descifrar algoritmos de YouTube (n-challenge).
if command -v mise &> /dev/null; then
    echo "✅ Instalando Deno vía mise..."
    mise use --global deno@latest
else
    echo "⚠️ 'mise' no detectado. Instalando NodeJS a nivel de sistema como respaldo..."
    $SUDO apt-get install -y nodejs
fi

echo "✅ Entorno multimedia preparado."
echo "💡 Usa los comandos: ytvideo, ytaudio, ytlista para descargar."
