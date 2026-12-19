#!/bin/bash
# firefox.sh - Instalación de Mozilla Firefox oficial (repositorio APT de Mozilla) en Debian 14 Testing (Forky)

set -euo pipefail

if [ "$EUID" -ne 0 ]; then
    SUDO="sudo"
else
    SUDO=""
fi
export DEBIAN_FRONTEND=noninteractive

show_help() {
    cat <<EOF
🦊 Instalador de Mozilla Firefox Oficial - Debian Testing

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Configura el repositorio oficial de Mozilla, elimina firefox-esr e instala Firefox.
  --status, -s      Muestra el estado del repositorio Mozilla y la versión de Firefox instalada.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE MOZILLA FIREFOX - DEBIAN TESTING"
    echo "================================================================="
    echo "• Clave GPG Mozilla:  $([ -f /etc/apt/keyrings/packages.mozilla.org.asc ] && echo '✅ Presente' || echo '❌ No')"
    echo "• Repo Mozilla:       $([ -f /etc/apt/sources.list.d/mozilla.list ] && echo '✅ Configurado' || echo '❌ No')"
    echo "• Pinning Mozilla:    $([ -f /etc/apt/preferences.d/mozilla ] && echo '✅ Configurado' || echo '❌ No')"
    echo "• Firefox instalado:  $(command -v firefox &>/dev/null && firefox --version 2>/dev/null || echo '❌ No instalado')"
    echo "================================================================="
}

case "${1:-}" in
    --status|-s|status) show_status; exit 0 ;;
    --help|-h|help) show_help; exit 0 ;;
esac

echo "🦊 Configurando repositorio oficial de Mozilla Firefox..."

# Crear el directorio para los keyrings si no existe
$SUDO mkdir -p /etc/apt/keyrings
$SUDO chmod 755 /etc/apt/keyrings

# Descargar e instalar la clave GPG de Mozilla (solo si no existe)
if [ ! -f /etc/apt/keyrings/packages.mozilla.org.asc ]; then
    echo "ℹ️ Descargando clave GPG de Mozilla..."
    wget -q https://packages.mozilla.org/apt/repo-signing-key.gpg -O- | $SUDO tee /etc/apt/keyrings/packages.mozilla.org.asc > /dev/null
fi

# Añadir el repositorio
echo "deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.asc] https://packages.mozilla.org/apt mozilla main" | $SUDO tee /etc/apt/sources.list.d/mozilla.list > /dev/null

# Configurar la prioridad (Pinning)
cat <<'EOF' | $SUDO tee /etc/apt/preferences.d/mozilla > /dev/null
Package: *
Pin: origin packages.mozilla.org
Pin-Priority: 1000
EOF

# Actualizar la lista de paquetes
$SUDO apt-get update -qq

# Eliminar firefox-esr si está instalado
$SUDO apt-get purge -y firefox-esr firefox-esr-l10n-es-ar firefox-esr-l10n-es-cl firefox-esr-l10n-es-es firefox-esr-l10n-es-mx 2>/dev/null || true

# Instalar firefox en español
$SUDO apt-get install -y firefox firefox-l10n-es-es

echo "✅ Mozilla Firefox oficial instalado correctamente."
