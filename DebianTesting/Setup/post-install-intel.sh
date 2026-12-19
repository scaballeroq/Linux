#!/bin/bash
# post-install-intel.sh - Script de post-instalación para Debian 14 Testing (Forky) con Intel Core (Haswell/i7-4790) + Multimedia (Kodi/Streaming)
# (Configurado con ZRAM, Microcódigo Intel, VA-API i965/Intel HD Graphics, Codecs, Kodi, PipeWire y GNOME 51)

set -euo pipefail

if [ "$EUID" -ne 0 ]; then
    SUDO="sudo"
else
    SUDO=""
fi
export DEBIAN_FRONTEND=noninteractive

install_apt_packages() {
    local pkg
    for pkg in "$@"; do
        $SUDO apt-get install -y -qq "$pkg" 2>/dev/null || echo "⚠️ Paquete opcional no disponible o omitido: $pkg"
    done
}

# Helper para ejecutar systemctl --user incluso si el script se lanzó con sudo
run_user_systemctl() {
    if [ "$EUID" -eq 0 ] && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
        local uid
        uid=$(id -u "$SUDO_USER")
        sudo -u "$SUDO_USER" XDG_RUNTIME_DIR="/run/user/$uid" systemctl --user "$@" 2>/dev/null || true
    elif [ "$EUID" -ne 0 ]; then
        systemctl --user "$@" 2>/dev/null || true
    fi
}

show_help() {
    cat <<EOF
🚀 Post-Instalación Debian 14 Testing (Forky) + GNOME - Intel Core / Media Center

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Ejecuta la post-instalación completa para Intel Core / Kodi Media Center.
  --status, -s      Muestra el estado de ZRAM, kernel, VA-API Intel y Kodi.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DEL SISTEMA - DEBIAN 14 (FORKY) INTEL MEDIA CENTER"
    echo "================================================================="
    echo "• Kernel activo: $(uname -r)"
    echo "• ZRAM:"
    zramctl 2>/dev/null || echo "  ⚠️ zramctl no disponible"
    echo "• PipeWire: $(systemctl --user is-active pipewire 2>/dev/null || echo 'inactivo')"
    echo "• Kodi: $(command -v kodi &>/dev/null && kodi --version 2>/dev/null | head -n1 || echo 'no instalado')"
    echo "================================================================="
}

case "${1:-}" in
    --status|-s|status) show_status; exit 0 ;;
    --help|-h|help) show_help; exit 0 ;;
esac

# Detectar versión/codename de Debian
CODENAME=$(grep '^VERSION_CODENAME=' /etc/os-release | cut -d= -f2 || true)
if [ -z "$CODENAME" ]; then
    CODENAME=$(lsb_release -sc 2>/dev/null || echo "forky")
fi

echo "================================================================="
echo "🚀 INICIANDO POST-INSTALACIÓN: DEBIAN TESTING ($CODENAME) - INTEL CORE / MEDIA CENTER"
echo "🖥️ Optimizado para sobremesa Intel Haswell (i7-4790 / HD Graphics 4600)"
echo "🎬 Configuración multimedia para Kodi, Netflix, Prime Video y streaming"
echo "================================================================="

# 1. Habilitar Repositorios Extra (Contrib, Non-Free, Non-Free-Firmware)
echo "ℹ️ Configurando repositorios contrib, non-free y non-free-firmware para $CODENAME..."

$SUDO apt-get update -qq
$SUDO apt-get install -y curl ca-certificates gnupg lsb-release

# Habilitar contrib, non-free y non-free-firmware en repositorios existentes (soporte para debian.sources DEB822 y sources.list clásico)
if [ -f /etc/apt/sources.list.d/debian.sources ]; then
    $SUDO sed -i -E '/^Components:/ { /main/!b; s/[[:space:]]+(contrib|non-free-firmware|non-free)//g; s/\bmain\b/main contrib non-free non-free-firmware/; }' /etc/apt/sources.list.d/debian.sources
fi
if [ -f /etc/apt/sources.list ]; then
    $SUDO sed -i -E '/^deb(-src)?[[:space:]]+/ { /main/!b; s/[[:space:]]+(contrib|non-free-firmware|non-free)//g; s/\bmain\b/main contrib non-free non-free-firmware/; }' /etc/apt/sources.list
fi

echo "ℹ️ Debian Testing ($CODENAME) detectado: Aplicando full-upgrade para resolver transiciones."
$SUDO apt-get update -qq
$SUDO apt-get full-upgrade -y

# 2. Compresión de Memoria ZRAM (Optimizado para 8 GB RAM)
echo "ℹ️ Instalando y configurando SWAP comprimida en RAM (ZRAM con ZSTD)..."
$SUDO apt-get install -y zram-tools 2>/dev/null || true
if [ -f /etc/default/zramswap ]; then
    $SUDO sed -i 's/^#*ALGORITHM=.*/ALGORITHM=zstd/' /etc/default/zramswap
    $SUDO sed -i 's/^#*PERCENT=.*/PERCENT=50/' /etc/default/zramswap
    $SUDO systemctl enable --now zramswap.service 2>/dev/null || true
    $SUDO systemctl restart zramswap.service 2>/dev/null || true
fi

# 3. Kernel Linux, Firmware y Microcódigo Intel
echo "ℹ️ Instalando Kernel Linux, Firmware oficial y Microcódigo Intel..."
$SUDO apt-get install -y \
    linux-image-amd64 \
    linux-headers-amd64 \
    firmware-linux \
    firmware-linux-nonfree \
    firmware-misc-nonfree \
    intel-microcode 2>/dev/null || $SUDO apt-get install -y linux-image-amd64 linux-headers-amd64 firmware-linux-nonfree intel-microcode 2>/dev/null || true

# 4. Stack Gráfico Intel y Aceleración HW por Video (VA-API Haswell / i965 / Intel HD 4600)
echo "ℹ️ Instalando controladores gráficos Intel y aceleración de vídeo por hardware (i965 / VA-API / Mesa)..."
$SUDO apt-get install -y \
    i965-va-driver \
    i965-va-driver-shaders \
    intel-media-va-driver \
    va-driver-all \
    libgl1-mesa-dri \
    mesa-va-drivers \
    mesa-vdpau-drivers \
    mesa-vulkan-drivers \
    mesa-utils \
    vulkan-tools \
    vainfo \
    intel-gpu-tools 2>/dev/null || $SUDO apt-get install -y i965-va-driver intel-media-va-driver libgl1-mesa-dri mesa-utils vainfo || true

# Configurar driver VA-API por defecto para Intel Haswell (Gen 7.5)
if [ ! -f /etc/environment.d/90-intel-vaapi.conf ]; then
    $SUDO mkdir -p /etc/environment.d
    echo "LIBVA_DRIVER_NAME=i965" | $SUDO tee /etc/environment.d/90-intel-vaapi.conf > /dev/null
fi

# 5. Codecs Multimedia de Alto Rendimiento y Reproducción (Streaming / DRM)
echo "ℹ️ Instalando FFmpeg y codecs multimedia para streaming y vídeo..."
$SUDO apt-get install -y \
    ffmpeg \
    libavcodec-extra \
    gstreamer1.0-plugins-base \
    gstreamer1.0-plugins-good \
    gstreamer1.0-plugins-bad \
    gstreamer1.0-plugins-ugly \
    gstreamer1.0-libav \
    libbluray4 2>/dev/null || true

# 6. Centro Multimedia (Kodi y complementos de streaming)
echo "ℹ️ Instalando centro multimedia Kodi y complementos para streaming adaptativo..."
$SUDO apt-get install -y \
    kodi \
    kodi-inputstream-adaptive \
    kodi-inputstream-rtmp \
    kodi-pvr-iptvsimple 2>/dev/null || true

# 7. Sistema de Audio de Alta Fidelidad (PipeWire + WirePlumber)
echo "ℹ️ Habilitando servidor de audio moderno PipeWire y WirePlumber..."
$SUDO apt-get install -y \
    pipewire \
    pipewire-alsa \
    pipewire-pulse \
    pipewire-jack \
    wireplumber 2>/dev/null || true

run_user_systemctl enable --now pipewire pipewire-pulse wireplumber

# 8. Entorno de Escritorio GNOME y Aplicaciones Base
echo "ℹ️ Instalando componentes y utilidades base de GNOME..."
$SUDO apt-get install -y gnome-core gnome-shell gnome-control-center nautilus 2>/dev/null || true
install_apt_packages \
    gnome-tweaks \
    ptyxis \
    file-roller \
    gnome-text-editor \
    gnome-calculator \
    gnome-disk-utility \
    gnome-system-monitor \
    power-profiles-daemon \
    ffmpegthumbnailer \
    papers \
    loupe \
    showtime \
    seahorse

# 9. Integración de Flatpak & Flathub en GNOME Software
echo "ℹ️ Configurando Flatpak y Flathub para GNOME Software..."
install_apt_packages flatpak gnome-software gnome-software-plugin-flatpak
flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo 2>/dev/null || true

# 10. Software Esencial de Sistema (Sin herramientas de virtualización KVM)
echo "ℹ️ Instalando utilidades esenciales para Debian..."
install_apt_packages \
    build-essential \
    cmake \
    curl \
    btop \
    htop \
    inxi \
    fuse3 \
    exfatprogs \
    vlc \
    gimp \
    gparted \
    7zip \
    unrar \
    zip \
    unzip \
    bzip2 \
    xz-utils \
    fastfetch

# 11. Limpieza de Paquetes Antiguos
echo "ℹ️ Limpiando paquetes obsoletos..."
$SUDO apt-get autoremove -y
$SUDO apt-get clean

echo "================================================================="
echo "✅ Debian Testing ($CODENAME) + GNOME (Intel Haswell / Media Center) configurado con éxito."
echo "🎬 Aceleración gráfica por hardware i965 activada y Kodi instalado."
echo "💡 Para Netflix y Prime Video en Firefox: Ve a Ajustes de Firefox -> General -> 'Reproducir contenido con control DRM'."
echo "💡 Se recomienda reiniciar el equipo para arrancar con el nuevo Kernel Linux, drivers Intel y ZRAM."
echo "================================================================="
