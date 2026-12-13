#!/usr/bin/env bash
# ==============================================================================
# laptop-setup.sh - Optimización para portátiles de desarrollo en CachyOS + KDE Plasma 6
# Hardware: HP ProBook 455 G10 (AMD Ryzen 7 7730U / Radeon Vega 8 / amd-pstate-epp)
# ==============================================================================

set -euo pipefail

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
            WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}" \
            "$@"
    else
        "$@"
    fi
}

detect_touchpad() {
    local dev name vendor product
    for dev in /sys/class/input/event*/device; do
        [ -f "$dev/name" ] || continue
        name=$(cat "$dev/name" 2>/dev/null || true)
        if echo "$name" | grep -qiE "touchpad|synaptics|elan|alps"; then
            vendor=$(cat "$dev/id/vendor" 2>/dev/null || echo "0")
            product=$(cat "$dev/id/product" 2>/dev/null || echo "0")
            printf "%s|%s|%s\n" "$((16#$vendor))" "$((16#$product))" "$name"
            return 0
        fi
    done
    return 1
}

show_help() {
    cat <<EOF
💻 Optimización de Portátil - CachyOS (HP ProBook 455 G10 / KDE Plasma 6)

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)       Instala herramientas de energía/Bluetooth y aplica la configuración
                         de tapa, Touchpad Wayland, PowerDevil y Luz Nocturna.
  --status, -s           Muestra el estado de batería, brillo, perfiles AMD EPP, Bluetooth y Touchpad.
  --help, -h             Muestra este mensaje de ayuda.
EOF
}

show_status() {
    local tp_info tp_vendor tp_product tp_name
    echo "================================================================="
    echo "🔍 ESTADO DEL PORTÁTIL - HP PROBOOK 455 G10 (CACHYOS / PLASMA 6)"
    echo "================================================================="
    echo "• Driver CPU P-State:    $(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_driver 2>/dev/null || echo 'n/a')"
    echo "• Governor / EPP:        $(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null || echo 'n/a') / $(cat /sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference 2>/dev/null || echo 'n/a')"
    echo "• Power Profiles Daemon: $(systemctl is-active --quiet power-profiles-daemon.service 2>/dev/null && echo "Activo ($(powerprofilesctl get 2>/dev/null || echo 'ok'))" || echo 'Inactivo')"
    if [ -d /sys/class/power_supply/BAT0 ]; then
        echo "• Batería (BAT0):        $(cat /sys/class/power_supply/BAT0/capacity 2>/dev/null || echo '?')% ($(cat /sys/class/power_supply/BAT0/status 2>/dev/null || echo 'Desconocido'))"
    fi
    if command -v brightnessctl &>/dev/null; then
        echo "• Brillo pantalla:       $(brightnessctl -m 2>/dev/null | cut -d, -f1,4 | tr ',' ' ' || echo 'n/a')"
    fi
    echo "• Bluetooth:             $(systemctl is-active --quiet bluetooth.service 2>/dev/null && echo 'Activo' || echo 'Inactivo')"
    echo "• Tapa en dock/AC:       $(grep -h "HandleLidSwitchDocked" /etc/systemd/logind.conf.d/*.conf 2>/dev/null | head -n1 || echo 'Por defecto')"
    if tp_info=$(detect_touchpad); then
        IFS='|' read -r tp_vendor tp_product tp_name <<< "$tp_info"
        echo "• Touchpad detectado:    $tp_name ($tp_vendor:$tp_product)"
        echo "• TapToClick (Wayland):  $(run_as_user kreadconfig6 --file kcminputrc --group "Libinput" --group "$tp_vendor" --group "$tp_product" --group "$tp_name" --key "TapToClick" 2>/dev/null || echo 'No configurado')"
    else
        echo "• Touchpad detectado:    No encontrado en sysfs"
    fi
    echo "================================================================="
}

case "${1:-}" in
    --help|-h|help)
        show_help
        exit 0
        ;;
    --status|-s|status)
        show_status
        exit 0
        ;;
    "")
        ;;
    *)
        echo "❌ Opción no reconocida: $1"
        show_help
        exit 1
        ;;
esac

echo "================================================================="
echo "🚀 INICIANDO OPTIMIZACIÓN PARA PORTÁTIL - CACHYOS (KDE PLASMA 6)"
echo "================================================================="

# 1. Herramientas de Hardware, Conectividad y Energía
echo "ℹ️ [1/4] Instalando servicios de energía, bluetooth y utilidades de hardware..."
$SUDO pacman -S --needed --noconfirm \
    power-profiles-daemon \
    bluez \
    bluez-utils \
    brightnessctl \
    upower 2>/dev/null || true

# Habilitar servicios systemd esenciales
echo "ℹ️ [2/4] Habilitando servicios de sistema..."
$SUDO systemctl enable --now bluetooth.service || true
$SUDO systemctl enable --now power-profiles-daemon.service || true

# 2. Optimización Bluetooth (Nivel de batería de periféricos y reconexión rápida)
echo "ℹ️ [3/4] Configurando Bluetooth (batería de dispositivos y FastConnectable)..."
$SUDO mkdir -p /etc/bluetooth
if [ -f /etc/bluetooth/main.conf ]; then
    if grep -qE '^#?Experimental *=' /etc/bluetooth/main.conf; then
        $SUDO sed -i 's/^#*Experimental *=.*/Experimental = true/' /etc/bluetooth/main.conf
    else
        $SUDO sed -i '/^\[General\]/a Experimental = true' /etc/bluetooth/main.conf
    fi
    if grep -qE '^#?FastConnectable *=' /etc/bluetooth/main.conf; then
        $SUDO sed -i 's/^#*FastConnectable *=.*/FastConnectable = true/' /etc/bluetooth/main.conf
    else
        $SUDO sed -i '/^\[General\]/a FastConnectable = true' /etc/bluetooth/main.conf
    fi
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
$SUDO systemctl reload systemd-logind.service 2>/dev/null || true

# 4. Configuraciones de KDE Plasma 6 (Touchpad Wayland, Energía PowerDevil y Luz Nocturna)
echo "ℹ️ [4/4] Aplicando configuraciones de Touchpad Wayland, energía y Luz Nocturna en KDE Plasma 6..."

# Touchpad en Wayland (libinput / kcminputrc): KWin usa [Libinput][<vendor_dec>][<product_dec>][<nombre>]
if tp_info=$(detect_touchpad); then
    IFS='|' read -r TP_VENDOR TP_PRODUCT TP_NAME <<< "$tp_info"
    run_as_user kwriteconfig6 --file kcminputrc --group "Libinput" --group "$TP_VENDOR" --group "$TP_PRODUCT" --group "$TP_NAME" --key "TapToClick" true 2>/dev/null || true
    run_as_user kwriteconfig6 --file kcminputrc --group "Libinput" --group "$TP_VENDOR" --group "$TP_PRODUCT" --group "$TP_NAME" --key "NaturalScroll" true 2>/dev/null || true
    run_as_user kwriteconfig6 --file kcminputrc --group "Libinput" --group "$TP_VENDOR" --group "$TP_PRODUCT" --group "$TP_NAME" --key "DisableWhileTyping" true 2>/dev/null || true
    echo "   • Touchpad configurado: $TP_NAME ($TP_VENDOR:$TP_PRODUCT)"
else
    run_as_user kwriteconfig6 --file kcminputrc --group "Libinput" --group "Touchpad" --key "TapToClick" true 2>/dev/null || true
    run_as_user kwriteconfig6 --file kcminputrc --group "Libinput" --group "Touchpad" --key "NaturalScroll" true 2>/dev/null || true
    run_as_user kwriteconfig6 --file kcminputrc --group "Libinput" --group "Touchpad" --key "DisableWhileTyping" true 2>/dev/null || true
fi

# Energía PowerDevil: evitar suspensión automática en AC y optimizar perfil en batería (amd-pstate-epp)
run_as_user kwriteconfig6 --file powerdevilrc --group "AC" --group "SuspendAndShutdown" --key "AutoSuspendAction" 0 2>/dev/null || true
run_as_user kwriteconfig6 --file powerdevilrc --group "AC" --group "SuspendAndShutdown" --key "LidAction" 0 2>/dev/null || true
run_as_user kwriteconfig6 --file powerdevilrc --group "AC" --group "Performance" --key "PowerProfile" "balanced" 2>/dev/null || true
run_as_user kwriteconfig6 --file powerdevilrc --group "Battery" --group "Performance" --key "PowerProfile" "power-saver" 2>/dev/null || true

# Luz nocturna suave (4000K) en KWin NightColor
run_as_user kwriteconfig6 --file kwinrc --group "NightColor" --key "Active" true 2>/dev/null || true
run_as_user kwriteconfig6 --file kwinrc --group "NightColor" --key "NightTemperature" 4000 2>/dev/null || true
run_as_user qdbus6 org.kde.KWin /KWin reconfigure 2>/dev/null || true

# Permisos de brillo (amdgpu_bl1) y dispositivos de entrada para el usuario
$SUDO usermod -aG video,input "$REAL_USER" 2>/dev/null || true

echo "================================================================="
echo "✅ Optimización para portátil (CachyOS + KDE Plasma 6) completada con éxito."
echo "================================================================="
