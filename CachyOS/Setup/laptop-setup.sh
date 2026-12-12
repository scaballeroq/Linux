#!/bin/bash
# ==============================================================================
# laptop-setup.sh - Optimización para portátiles de desarrollo en CachyOS + KDE Plasma 6
# Hardware: HP ProBook 455 G10 (AMD Ryzen 7 7730U / Radeon Vega 8) + Triple Pantalla 1080p
# ==============================================================================

set -euo pipefail

echo "================================================================="
echo "🚀 INICIANDO OPTIMIZACIÓN PARA PORTÁTIL - CACHYOS (KDE PLASMA 6)"
echo "================================================================="

if [ "$EUID" -ne 0 ]; then
    if ! command -v sudo &> /dev/null; then
        echo "❌ Error: 'sudo' no está disponible."
        exit 1
    fi
    SUDO="sudo"
else
    SUDO=""
fi

# Detectar usuario real en caso de ejecución con sudo
if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
    REAL_USER="$SUDO_USER"
    USER_HOME=$(getent passwd "$SUDO_USER" | cut -d: -f6)
else
    REAL_USER="${USER:-$(id -un)}"
    USER_HOME="${HOME:-/home/$REAL_USER}"
fi

REAL_UID=$(id -u "$REAL_USER" 2>/dev/null || echo "1000")

run_as_user() {
    if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
        sudo -u "$REAL_USER" env \
            HOME="$USER_HOME" \
            USER="$REAL_USER" \
            XDG_RUNTIME_DIR="/run/user/$REAL_UID" \
            DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$REAL_UID/bus}" \
            "$@"
    else
        "$@"
    fi
}

# 1. Herramientas de Hardware, Conectividad y Energía
echo "ℹ️ [1/4] Instalando servicios de energía, bluetooth y utilidades de hardware..."
$SUDO pacman -S --needed --noconfirm \
    power-profiles-daemon \
    bluez \
    bluez-utils \
    brightnessctl \
    cachyos-rate-mirrors 2>/dev/null || true

# Habilitar servicios systemd esenciales
echo "ℹ️ [2/4] Habilitando servicios de sistema..."
$SUDO systemctl enable --now bluetooth.service || true
$SUDO systemctl enable --now power-profiles-daemon.service || true

# 2. Optimización Bluetooth (Nivel de batería de periféricos y reconexión rápida)
echo "ℹ️ [3/4] Configurando Bluetooth (batería de dispositivos y FastConnectable)..."
$SUDO mkdir -p /etc/bluetooth
if [ -f /etc/bluetooth/main.conf ]; then
    $SUDO sed -i 's/^#*Experimental *=.*/Experimental = true/' /etc/bluetooth/main.conf
    $SUDO sed -i 's/^#*FastConnectable *=.*/FastConnectable = true/' /etc/bluetooth/main.conf
else
    cat <<EOF | $SUDO tee /etc/bluetooth/main.conf > /dev/null
[General]
Experimental = true
FastConnectable = true
EOF
fi
$SUDO systemctl restart bluetooth.service 2>/dev/null || true

# 3. Comportamiento de tapa en escritorio (evita suspender con monitores externos o cargador)
$SUDO mkdir -p /etc/systemd/logind.conf.d/
cat <<EOF | $SUDO tee /etc/systemd/logind.conf.d/lid-behavior.conf > /dev/null
[Login]
HandleLidSwitchDocked=ignore
HandleLidSwitchExternalPower=ignore
EOF

# 4. Configuraciones de KDE Plasma 6 (Touchpad, Energía PowerDevil y Luz Nocturna)
echo "ℹ️ [4/4] Aplicando configuraciones de Touchpad Wayland, energía y Luz Nocturna en KDE Plasma 6..."

# Touchpad en Wayland (libinput / kcminputrc): Tap-to-click, desplazamiento natural y desactivar al teclear
run_as_user kwriteconfig6 --file kcminputrc --group "Libinput" --group "Touchpad" --key "TapToClick" true 2>/dev/null || true
run_as_user kwriteconfig6 --file kcminputrc --group "Libinput" --group "Touchpad" --key "NaturalScroll" true 2>/dev/null || true
run_as_user kwriteconfig6 --file kcminputrc --group "Libinput" --group "Touchpad" --key "DisableWhileTyping" true 2>/dev/null || true

# Energía PowerDevil (AC): evitar suspensión automática en estación de trabajo conectada a corriente
run_as_user kwriteconfig6 --file powerdevilrc --group "AC" --group "SuspendAndShutdown" --key "AutoSuspendAction" 0 2>/dev/null || true
run_as_user kwriteconfig6 --file powerdevilrc --group "AC" --group "SuspendAndShutdown" --key "LidAction" 0 2>/dev/null || true

# Luz nocturna suave (4000K) en KWin NightColor
run_as_user kwriteconfig6 --file kwinrc --group "NightColor" --key "Active" true 2>/dev/null || true
run_as_user kwriteconfig6 --file kwinrc --group "NightColor" --key "NightTemperature" 4000 2>/dev/null || true
run_as_user qdbus6 org.kde.KWin /ColorCorrect org.kde.kwin.ColorCorrect.setNightColorActive true 2>/dev/null || true
run_as_user qdbus6 org.kde.KWin /KWin reconfigure 2>/dev/null || true

# Permisos de brillo y dispositivos de entrada para el usuario
$SUDO usermod -aG video,input "$REAL_USER" 2>/dev/null || true

echo "================================================================="
echo "✅ Optimización para portátil (CachyOS + KDE Plasma 6) completada con éxito."
echo "================================================================="
