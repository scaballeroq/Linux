#!/bin/bash
# apariencia.sh - Instalación de temas, iconos y homogeneización visual para Debian Testing + GNOME

set -euo pipefail

show_help() {
    cat <<EOF
🎨 Configurador de Apariencia e Iconos - Debian Testing (GNOME)

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Instala Papirus-Dark, Adwaita y configura tema oscuro GTK/Qt para GNOME.
  --status, -s      Muestra el tema GTK, iconos y esquema de color actuales.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE APARIENCIA - DEBIAN TESTING + GNOME"
    echo "================================================================="
    echo "• Esquema de color:  $(gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null || echo 'n/a')"
    echo "• Tema GTK:          $(gsettings get org.gnome.desktop.interface gtk-theme 2>/dev/null || echo 'n/a')"
    echo "• Tema de iconos:    $(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null || echo 'n/a')"
    echo "• GTK 3.0 ini:       $([ -f "$HOME/.config/gtk-3.0/settings.ini" ] && echo '✅ Configurado' || echo '❌ No')"
    echo "• GTK 4.0 ini:       $([ -f "$HOME/.config/gtk-4.0/settings.ini" ] && echo '✅ Configurado' || echo '❌ No')"
    echo "================================================================="
}

case "${1:-}" in
    --status|-s|status) show_status; exit 0 ;;
    --help|-h|help) show_help; exit 0 ;;
esac

echo "ℹ️ Instalando temas e iconos (Papirus y Adwaita completos con tema Dark)..."

# Verificar si se necesita sudo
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
$SUDO apt-get update -qq
THEME_PKGS=(
    papirus-icon-theme
    adwaita-icon-theme
    adwaita-icon-theme-legacy
    gnome-themes-extra
    adwaita-qt
    adwaita-qt6
    qt6-gtk-platformtheme
)
for pkg in "${THEME_PKGS[@]}"; do
    $SUDO apt-get install -y -qq "$pkg" 2>/dev/null || echo "⚠️ Paquete opcional no disponible: $pkg"
done

# Configuración de tema Adwaita Dark y Papirus-Dark en gsettings
if command -v gsettings &> /dev/null; then
    echo "ℹ️ Configurando tema oscuro Adwaita e iconos Papirus-Dark en GNOME..."
    gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' 2>/dev/null || true
    gsettings set org.gnome.desktop.interface gtk-theme 'Adwaita-dark' 2>/dev/null || true
    gsettings set org.gnome.desktop.interface icon-theme 'Papirus-Dark' 2>/dev/null || true
fi

# Configuración de temas GTK (~/.config/gtk-3.0/settings.ini y gtk-4.0)
mkdir -p "$HOME/.config/gtk-3.0" "$HOME/.config/gtk-4.0"
cat <<'EOF' > "$HOME/.config/gtk-3.0/settings.ini"
[Settings]
gtk-theme-name=Adwaita-dark
gtk-icon-theme-name=Papirus-Dark
gtk-application-prefer-dark-theme=1
EOF

cat <<'EOF' > "$HOME/.config/gtk-4.0/settings.ini"
[Settings]
gtk-theme-name=Adwaita-dark
gtk-icon-theme-name=Papirus-Dark
gtk-application-prefer-dark-theme=1
EOF

echo "✅ Temas, iconos e integración GTK/Qt para GNOME configurados correctamente."
