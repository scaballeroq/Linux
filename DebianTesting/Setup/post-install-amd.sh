#!/bin/bash
# post-install-amd.sh - Script de post-instalación para Debian 14 Testing (Forky) con AMD Ryzen y AMD Graphics
# (Configurado con ZRAM, Kernel rolling, Microcódigo AMD, Mesa Vulkan/VA-API, PipeWire y Suite GNOME 51)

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
🚀 Post-Instalación Debian 14 Testing (Forky) + GNOME - AMD Ryzen

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Ejecuta la post-instalación completa para AMD Ryzen y Radeon Graphics.
  --status, -s      Muestra el estado de ZRAM, kernel, GPU AMD y PipeWire.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DEL SISTEMA - DEBIAN 14 (FORKY) AMD RYZEN"
    echo "================================================================="
    echo "• Kernel activo: $(uname -r)"
    echo "• CPU Scaling:   $(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_driver 2>/dev/null || echo 'n/a')"
    echo "• Perfil energía:$(command -v powerprofilesctl &>/dev/null && powerprofilesctl get 2>/dev/null || echo ' n/a')"
    echo "• ZRAM:"
    zramctl 2>/dev/null || echo "  ⚠️ zramctl no disponible"
    echo "• PipeWire: $(systemctl --user is-active pipewire 2>/dev/null || echo 'inactivo')"
    echo "• GNOME Shell: $(gnome-shell --version 2>/dev/null || echo 'no detectado')"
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
echo "🚀 INICIANDO POST-INSTALACIÓN: DEBIAN TESTING ($CODENAME) - AMD RYZEN"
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

# 2. Compresión de Memoria ZRAM (Evita bloqueos del sistema al compilar/multitarea)
echo "ℹ️ Instalando y configurando SWAP comprimida en RAM (ZRAM con ZSTD)..."
$SUDO apt-get install -y zram-tools 2>/dev/null || true
if [ -f /etc/default/zramswap ]; then
    $SUDO sed -i 's/^#*ALGORITHM=.*/ALGORITHM=zstd/' /etc/default/zramswap
    $SUDO sed -i 's/^#*PERCENT=.*/PERCENT=50/' /etc/default/zramswap
    $SUDO systemctl enable --now zramswap.service 2>/dev/null || true
    $SUDO systemctl restart zramswap.service 2>/dev/null || true
fi

# 3. Kernel Linux, Firmware y Microcódigo específico para AMD
echo "ℹ️ Instalando Kernel Linux, Firmware oficial y Microcódigo para AMD Ryzen..."
$SUDO apt-get install -y \
    linux-image-amd64 \
    linux-headers-amd64 \
    firmware-linux \
    firmware-linux-nonfree \
    firmware-misc-nonfree \
    firmware-amd-graphics \
    amd64-microcode 2>/dev/null || $SUDO apt-get install -y linux-image-amd64 linux-headers-amd64 firmware-linux-nonfree amd64-microcode 2>/dev/null || true

# 4. Stack Gráfico y Aceleración HW para AMD (Mesa / RADV / VA-API / VDPAU / Vulkan)
echo "ℹ️ Instalando controladores gráficos AMD Mesa (RADV/RadeonSI) y aceleración de hardware..."
$SUDO apt-get install -y \
    mesa-va-drivers \
    mesa-vdpau-drivers \
    mesa-vulkan-drivers \
    mesa-utils \
    libgl1-mesa-dri \
    va-driver-all \
    vulkan-tools \
    vainfo \
    radeontop 2>/dev/null || $SUDO apt-get install -y mesa-va-drivers mesa-vdpau-drivers mesa-vulkan-drivers mesa-utils vainfo || true

# 5. Codecs Multimedia y FFmpeg
echo "ℹ️ Instalando FFmpeg y codecs multimedia de alto rendimiento..."
$SUDO apt-get install -y \
    ffmpeg \
    libavcodec-extra \
    gstreamer1.0-plugins-base \
    gstreamer1.0-plugins-good \
    gstreamer1.0-plugins-bad \
    gstreamer1.0-plugins-ugly \
    gstreamer1.0-libav 2>/dev/null || true

# 6. Sistema de Audio de Alta Fidelidad (PipeWire + WirePlumber)
echo "ℹ️ Habilitando servidor de audio moderno PipeWire y WirePlumber..."
$SUDO apt-get install -y \
    pipewire \
    pipewire-alsa \
    pipewire-pulse \
    pipewire-jack \
    wireplumber 2>/dev/null || true

run_user_systemctl enable --now pipewire pipewire-pulse wireplumber

# 7. Entorno de Escritorio GNOME y Aplicaciones Base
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
    switcheroo-control \
    ffmpegthumbnailer \
    papers \
    loupe \
    showtime \
    seahorse

# 8. Hardware Firmware (UEFI/NVMe) y Utilidades Base
echo "ℹ️ Instalando soporte de actualizaciones de firmware (fwupd) y utilidades NVMe/sistema..."
install_apt_packages \
    fwupd \
    nvme-cli \
    fuse3 \
    fastfetch

# 9. Aplicaciones esenciales, codecs multimedia y Flatpak (delegado a apps.sh para evitar duplicación)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -x "$SCRIPT_DIR/apps.sh" ]; then
    "$SCRIPT_DIR/apps.sh"
fi

# 10. Limpieza de Paquetes Antiguos
echo "ℹ️ Limpiando paquetes obsoletos..."
$SUDO apt-get autoremove -y
$SUDO apt-get clean

echo "================================================================="
echo "✅ Debian Testing ($CODENAME) + GNOME (AMD Ryzen) configurado con éxito."
echo "💡 Se recomienda reiniciar el equipo para arrancar con el nuevo Kernel Linux, drivers AMD y ZRAM."
echo "================================================================="
