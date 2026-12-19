#!/bin/bash
# fingerprint-setup.sh - Configuración de autenticación por huella dactilar (fprintd) en Debian Testing (GNOME, GDM, Sudo & PolKit)

set -euo pipefail

if [ "$EUID" -ne 0 ]; then
    SUDO="sudo"
else
    SUDO=""
fi
export DEBIAN_FRONTEND=noninteractive

show_help() {
    cat <<EOF
👆 Configurador de Huella Dactilar (fprintd) - Debian Testing + GNOME

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Instala fprintd, habilita PAM (sudo/polkit/pam-auth-update) y permite enrolar huella.
  --status, -s      Muestra el estado de fprintd, PAM y lector de huellas detectado.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE HUELLA DACTILAR (fprintd) - DEBIAN TESTING"
    echo "================================================================="
    echo "• Servicio fprintd:  $(systemctl is-active fprintd.service 2>/dev/null || echo 'inactivo')"
    echo "• PAM sudo:          $(grep -q 'pam_fprintd.so' /etc/pam.d/sudo 2>/dev/null && echo '✅ Habilitado' || echo '❌ No')"
    echo "• PAM polkit-1:      $(grep -q 'pam_fprintd.so' /etc/pam.d/polkit-1 2>/dev/null && echo '✅ Habilitado' || echo '❌ No')"
    local user_target="${SUDO_USER:-$USER}"
    if command -v fprintd-list &>/dev/null; then
        echo "• Huellas ($user_target):"
        fprintd-list "$user_target" 2>/dev/null | sed 's/^/  /' || echo "  ⚠️ No se pudo consultar fprintd-list"
    else
        echo "• fprintd-list:      ❌ No instalado"
    fi
    echo "================================================================="
}

case "${1:-}" in
    --status|-s|status) show_status; exit 0 ;;
    --help|-h|help) show_help; exit 0 ;;
esac

if [ "$EUID" -ne 0 ] && ! command -v sudo &>/dev/null; then
    echo "❌ Error: 'sudo' no está disponible."
    exit 1
fi

echo "🚀 Configurando desbloqueo y autenticación admin por huella dactilar en Debian Testing + GNOME..."

# 1. Instalación de paquetes necesarios
echo "ℹ️ Instalando fprintd y libpam-fprintd vía APT..."
$SUDO apt-get update -qq
$SUDO apt-get install -y fprintd libpam-fprintd

# 2. Habilitar servicio fprintd
echo "ℹ️ Habilitando e iniciando servicio fprintd..."
$SUDO systemctl enable --now fprintd.service || true

# 3. Configuración de PAM para sudo (autenticación admin en consola)
echo "ℹ️ Configurando PAM para autenticación por huella en sudo (/etc/pam.d/sudo)..."
if ! grep -q "pam_fprintd.so" /etc/pam.d/sudo; then
    $SUDO sed -i '1s/^/auth       sufficient   pam_fprintd.so\n/' /etc/pam.d/sudo
    echo "✅ Huella dactilar añadida a /etc/pam.d/sudo"
else
    echo "✅ pam_fprintd.so ya está presente en /etc/pam.d/sudo"
fi

# 4. Configuración de PAM para PolKit (autenticación admin gráfica en GNOME)
if [ -f /etc/pam.d/polkit-1 ]; then
    echo "ℹ️ Configurando PAM para autenticación gráfica de administración (/etc/pam.d/polkit-1)..."
    if ! grep -q "pam_fprintd.so" /etc/pam.d/polkit-1; then
        $SUDO sed -i '1s/^/auth       sufficient   pam_fprintd.so\n/' /etc/pam.d/polkit-1
        echo "✅ Huella dactilar añadida a /etc/pam.d/polkit-1"
    else
        echo "✅ pam_fprintd.so ya está presente en /etc/pam.d/polkit-1"
    fi
fi

# 5. Configurar pam-auth-update (PAM estándar de Debian)
if command -v pam-auth-update &> /dev/null; then
    $SUDO pam-auth-update --enable fprintd 2>/dev/null || true
fi

# 6. Comprobar lector de huellas dactilares detectado en USB
echo "ℹ️ Buscando lector de huellas dactilares..."
if lsusb | grep -i -E "fingerprint|fprint|sensor|touch|validity|synaptics|elan" > /dev/null 2>&1; then
    echo "✅ Lector de huellas detectado:"
    lsusb | grep -i -E "fingerprint|fprint|sensor|touch|validity|synaptics|elan" || true
else
    echo "ℹ️ No se identificó explícitamente la palabra clave en lsusb, consultando dispositivo en fprintd..."
fi

# 7. Instrucciones y registro opcional
echo ""
echo "================================================================="
echo "💡 Para registrar/enrolar tu huella dactilar:"
echo "   1) Por consola: fprintd-enroll"
echo "   2) Desde GNOME: Configuración -> Usuarios -> Huella Dactilar"
echo "================================================================="
echo ""

read -rp "¿Deseas registrar tu huella dactilar por consola ahora mismo? (s/N): " REGISTER_NOW || true
if [[ "${REGISTER_NOW:-n}" =~ ^[Ss]$ ]]; then
    echo "👆 Coloca o desliza el dedo sobre el sensor varias veces..."
    fprintd-enroll "${SUDO_USER:-$USER}" || echo "⚠️ El registro por consola no finalizó. Puedes probar desde Configuración -> Usuarios en GNOME."
fi

echo "✅ Configuración de huella dactilar completada en Debian Testing + GNOME."
