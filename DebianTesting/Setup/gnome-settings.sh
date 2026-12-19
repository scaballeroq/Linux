#!/bin/bash
# gnome-settings.sh - Personalización de GNOME vía CLI (gsettings) para Debian 14 (Forky)

set -euo pipefail

show_help() {
    cat <<EOF
🎨 Configurador de GNOME Shell (Wayland) - Debian 14 Testing (Forky)

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Aplica la configuración de interfaz, touchpad, luz nocturna y energía.
  --status, -s      Muestra los valores actuales de GSettings en GNOME.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE CONFIGURACIÓN GNOME SHELL"
    echo "================================================================="
    echo "• GNOME Shell:       $(gnome-shell --version 2>/dev/null || echo 'no detectado')"
    echo "• Esquema de color:  $(gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null || echo 'n/a')"
    echo "• Reloj:             $(gsettings get org.gnome.desktop.interface clock-format 2>/dev/null || echo 'n/a')"
    echo "• Batería %:         $(gsettings get org.gnome.desktop.interface show-battery-percentage 2>/dev/null || echo 'n/a')"
    echo "• Botones ventana:   $(gsettings get org.gnome.desktop.wm.preferences button-layout 2>/dev/null || echo 'n/a')"
    echo "• Luz nocturna:      $(gsettings get org.gnome.settings-daemon.plugins.color night-light-enabled 2>/dev/null || echo 'n/a')"
    echo "• Centrar ventanas:  $(gsettings get org.gnome.mutter center-new-windows 2>/dev/null || echo 'n/a')"
    echo "================================================================="
}

case "${1:-}" in
    --status|-s|status) show_status; exit 0 ;;
    --help|-h|help) show_help; exit 0 ;;
esac

echo "🚀 Iniciando personalización de GNOME (Wayland)..."

if [[ "${XDG_CURRENT_DESKTOP:-}" == *"GNOME"* ]] || command -v gsettings &>/dev/null; then
    # 1. Formato de reloj (24h) y batería
    echo "ℹ️ Configurando formato de reloj y visualización de batería..."
    gsettings set org.gnome.desktop.interface clock-format '24h' 2>/dev/null || true
    gsettings set org.gnome.desktop.interface show-battery-percentage true 2>/dev/null || true

    # 2. Mostrar botones de minimizar, maximizar y cerrar en las ventanas
    echo "ℹ️ Habilitando botones de minimizar/maximizar..."
    gsettings set org.gnome.desktop.wm.preferences button-layout ':minimize,maximize,close' 2>/dev/null || true

    # 3. Touchpad y gestos para portátil
    echo "ℹ️ Configurando gestos y Touchpad..."
    gsettings set org.gnome.desktop.peripherals.touchpad tap-to-click true 2>/dev/null || true
    gsettings set org.gnome.desktop.peripherals.touchpad natural-scroll true 2>/dev/null || true
    gsettings set org.gnome.desktop.peripherals.touchpad two-finger-scrolling-enabled true 2>/dev/null || true

    # 4. Comportamiento de energía y Luz Nocturna
    echo "ℹ️ Configurando políticas de energía y Luz Nocturna (3500K)..."
    gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-ac-type 'nothing' 2>/dev/null || true
    gsettings set org.gnome.settings-daemon.plugins.color night-light-enabled true 2>/dev/null || true
    gsettings set org.gnome.settings-daemon.plugins.color night-light-temperature uint32 3500 2>/dev/null || true

    # 5. Tema oscuro preferido, ergonomía Mutter (Wayland) y multi-monitor
    echo "ℹ️ Estableciendo esquema de color oscuro, privacidad y ergonomía de ventanas..."
    gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' 2>/dev/null || true
    gsettings set org.gnome.mutter center-new-windows true 2>/dev/null || true
    gsettings set org.gnome.mutter dynamic-workspaces true 2>/dev/null || true
    gsettings set org.gnome.mutter workspaces-only-on-primary true 2>/dev/null || true
    gsettings set org.gnome.desktop.privacy remove-old-temp-files true 2>/dev/null || true
    gsettings set org.gnome.desktop.privacy remove-old-trash-files true 2>/dev/null || true

    # En GNOME moderno el escalado fraccional y VRR suelen ser nativos; aplicamos experimental-features solo si la clave existe
    if gsettings list-keys org.gnome.mutter 2>/dev/null | grep -qx 'experimental-features'; then
        gsettings set org.gnome.mutter experimental-features "['scale-monitor-framebuffer', 'variable-refresh-rate']" 2>/dev/null || true
    fi

    echo "✅ Personalización de GNOME completada correctamente."
else
    echo "⚠️ Advertencia: No se detectó un entorno GNOME activo. GSettings no se aplicaron."
fi
