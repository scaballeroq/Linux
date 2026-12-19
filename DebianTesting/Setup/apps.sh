#!/bin/bash
# apps.sh - Instalación de aplicaciones esenciales, desarrollo, multimedia y Flatpak para Debian 14 Testing (Forky) + GNOME 51
# Paquetes depurados y optimizados para entornos modernos con Wayland, PipeWire y Libadwaita

set -euo pipefail

show_help() {
    cat <<EOF
📦 Instalador de Aplicaciones y Utilidades - Debian 14 Testing (Forky) + GNOME

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Instala herramientas de desarrollo, sistema, multimedia y Flatpak.
  --status, -s      Muestra qué herramientas principales y Flatpak están instalados.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE APLICACIONES BASE - DEBIAN TESTING + GNOME"
    echo "================================================================="
    for cmd in git gcc btop htop inxi ffmpeg vlc mpv gimp flatpak; do
        printf "  • %-12s %s\n" "$cmd:" "$(command -v "$cmd" &>/dev/null && echo '✅ Instalado' || echo '❌ No')"
    done
    if command -v flatpak &>/dev/null; then
        echo "  • Flathub:     $(flatpak remotes --columns=name 2>/dev/null | grep -qx flathub && echo '✅ Configurado' || echo '❌ No configurado')"
    fi
    echo "================================================================="
}

case "${1:-}" in
    --status|-s|status) show_status; exit 0 ;;
    --help|-h|help) show_help; exit 0 ;;
esac

echo "================================================================="
echo "📦 INSTALACIÓN DE APLICACIONES Y UTILIDADES ESENCIALES (DEBIAN TESTING)"
echo "================================================================="

# Manejo de permisos de sudo
if [ "$EUID" -ne 0 ]; then
    if ! command -v sudo &> /dev/null; then
        echo "❌ Error: 'sudo' no está disponible. Ejecuta este script como root o instala sudo."
        exit 1
    fi
    SUDO="sudo"
else
    SUDO=""
fi

export DEBIAN_FRONTEND=noninteractive

# 1. Actualización de repositorios
echo "ℹ️ [1/5] Actualizando lista de paquetes de Debian Testing..."
$SUDO apt-get update -qq

# 2. Herramientas de Desarrollo y Compilación
# Nota: 'build-essential' ya incluye gcc, g++, make y libc-dev
echo "ℹ️ [2/5] Instalando herramientas de compilación y monitoreo del sistema..."
DEV_TOOLS=(
    build-essential
    cmake
    automake
    autoconf
    git
    curl
    btop
    htop
    inxi
)

$SUDO apt-get install -y "${DEV_TOOLS[@]}"

# 3. Utilidades de Disco, Compresión y Sistema
# Nota: Usamos 'exfatprogs' (nativo en kernel) y '7zip' (soporte moderno oficial)
echo "ℹ️ [3/5] Instalando utilidades de compresión y gestión de almacenamiento..."
SYSTEM_TOOLS=(
    gparted
    exfatprogs
    7zip
    zip
    unzip
    bzip2
    xz-utils
)

$SUDO apt-get install -y "${SYSTEM_TOOLS[@]}"

# 4. Multimedia, Gráficos, Codecs y Aceleración por Hardware (VA-API / GStreamer / Nautilus)
# Nota: 'gstreamer1.0-plugins-bad' ya integra el soporte VA-API (gst-va) en GStreamer moderno
echo "ℹ️ [4/5] Instalando aplicaciones multimedia, suite completa de codecs y miniaturas..."
MEDIA_APPS=(
    vlc
    mpv
    gimp
    ffmpeg
    libavcodec-extra
    gstreamer1.0-plugins-base
    gstreamer1.0-plugins-good
    gstreamer1.0-plugins-bad
    gstreamer1.0-plugins-ugly
    gstreamer1.0-libav
    flac
    lame
    opus-tools
    mediainfo
    vainfo
    ffmpegthumbnailer
    heif-gdk-pixbuf
    heif-thumbnailer
    webp-pixbuf-loader
)

$SUDO apt-get install -y "${MEDIA_APPS[@]}"

# 5. Tiendas de Aplicaciones y Ecosistema Flatpak
# Nota: 'flatpak' + 'gnome-software-plugin-flatpak' reemplazan a herramientas X11 obsoletas como synaptic
echo "ℹ️ [5/5] Configurando Flatpak y repositorio oficial Flathub..."
$SUDO apt-get install -y flatpak gnome-software gnome-software-plugin-flatpak
$SUDO flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo 2>/dev/null || true

# 6. Temas e Iconos (Papirus)
echo "ℹ️ Instalando tema de iconos Papirus..."
$SUDO apt-get install -y papirus-icon-theme

echo "================================================================="
echo "✅ Instalación de aplicaciones y herramientas completada con éxito."
echo "💡 Recuerda reiniciar la sesión para que todos los plugins de GNOME Software y Flatpak se integren."
echo "================================================================="
