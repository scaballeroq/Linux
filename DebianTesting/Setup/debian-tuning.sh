#!/bin/bash
# debian-tuning.sh - Optimizaciones de Kernel Sysctl y Distrobox en Debian Testing + GNOME

set -euo pipefail

if [ "$EUID" -ne 0 ]; then
    SUDO="sudo"
else
    SUDO=""
fi

show_help() {
    cat <<EOF
⚙️ Optimizador del Sistema - Debian Testing (GNOME Wayland)

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)    Aplica parámetros sysctl de desarrollo (/etc/sysctl.d/99-debian-dev.conf)
                      e instala Distrobox si no está presente.
  --status, -s        Muestra los valores actuales de sysctl y estado de Distrobox.
  --help, -h          Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE TUNING Y DESARROLLO - DEBIAN TESTING"
    echo "================================================================="
    echo "• Archivo sysctl:               $([ -f /etc/sysctl.d/99-debian-dev.conf ] && echo '✅ /etc/sysctl.d/99-debian-dev.conf' || echo '❌ No configurado')"
    echo "• fs.inotify.max_user_watches:  $(cat /proc/sys/fs/inotify/max_user_watches 2>/dev/null || echo 'n/a')"
    echo "• fs.inotify.max_user_instances:$(cat /proc/sys/fs/inotify/max_user_instances 2>/dev/null || echo 'n/a')"
    echo "• fs.file-max:                  $(cat /proc/sys/fs/file-max 2>/dev/null || echo 'n/a')"
    echo "• vm.max_map_count:             $(cat /proc/sys/vm/max_map_count 2>/dev/null || echo 'n/a')"
    echo "• vm.swappiness:                $(cat /proc/sys/vm/swappiness 2>/dev/null || echo 'n/a')"
    echo "• vm.page-cluster:              $(cat /proc/sys/vm/page-cluster 2>/dev/null || echo 'n/a')"
    echo "• Distrobox:                    $(command -v distrobox &>/dev/null && distrobox --version 2>/dev/null || echo '❌ No instalado')"
    echo "================================================================="
}

case "${1:-}" in
    --status|-s|status)
        show_status
        exit 0
        ;;
    --help|-h|help)
        show_help
        exit 0
        ;;
esac

echo "🚀 Iniciando optimización avanzada del sistema Debian Testing + GNOME..."

# 1. Ajustes de Sysctl para Desarrollo (Inotify, Map Count, Swappiness)
echo "ℹ️ Aplicando optimizaciones de kernel sysctl..."
$SUDO mkdir -p /etc/sysctl.d
cat <<'EOF' | $SUDO tee /etc/sysctl.d/99-debian-dev.conf > /dev/null
# Optimizaciones de desarrollo y ZRAM para Debian Testing + GNOME
fs.inotify.max_user_watches = 524288
fs.inotify.max_user_instances = 1024
fs.file-max = 2097152
vm.max_map_count = 16777216
vm.swappiness = 100
vm.page-cluster = 0
EOF

$SUDO sysctl --system > /dev/null 2>&1 || true

# 2. Herramientas de Desarrollo (Distrobox)
if ! command -v distrobox &>/dev/null; then
    echo "ℹ️ Instalando Distrobox para contenedores de desarrollo..."
    export DEBIAN_FRONTEND=noninteractive
    $SUDO apt-get update -qq
    $SUDO apt-get install -y distrobox 2>/dev/null || true
else
    echo "✅ Distrobox ya está instalado."
fi

echo "✅ Optimizaciones avanzadas de Debian Testing + GNOME completadas."
