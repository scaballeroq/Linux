#!/usr/bin/env bash
# ==============================================================================
# virtualization.sh - Instalación y Optimización KVM/QEMU en Debian Testing (Forky)
# Hardware: HP ProBook 455 G10 (AMD Ryzen 7 7730U / Radeon Vega) | Wayland
# ==============================================================================
# Características:
# - Detección inteligente e instalación idempotente de paquetes vía APT.
# - Soporte para carpetas compartidas VirtIO-FS (virtiofsd) y TPM 2.0 (swtpm).
# - Virtualización anidada (Nested KVM) y aceleración vhost_net / vhost_vsock.
# - Backend nftables en libvirt + integración con Firewalld (zona trusted/virbr0).
# - Soporte --status / -s y --help / -h para auditoría rápida sin cambios.
# ==============================================================================

set -euo pipefail

if [ "$EUID" -ne 0 ]; then
    SUDO="sudo"
else
    SUDO=""
fi

TARGET_USER="${SUDO_USER:-$USER}"
TARGET_HOME="$(getent passwd "$TARGET_USER" 2>/dev/null | cut -d: -f6 || echo "$HOME")"
[ -z "$TARGET_HOME" ] && TARGET_HOME="$HOME"

PACKAGES=(
    "qemu-system-x86"
    "qemu-utils"
    "qemu-block-extra"
    "libvirt-daemon-system"
    "libvirt-clients"
    "virt-manager"
    "virt-viewer"
    "virtinst"
    "virtiofsd"
    "dnsmasq-base"
    "dmidecode"
    "netcat-openbsd"
    "nftables"
    "ovmf"
    "swtpm"
    "swtpm-tools"
    "libosinfo-bin"
    "guestfs-tools"
    "tuned"
    "acl"
    "polkitd"
)

require_root() {
    if [ "$EUID" -ne 0 ] && ! command -v sudo &>/dev/null; then
        echo "❌ Error: Esta operación requiere privilegios de administrador ('sudo')."
        exit 1
    fi
}

is_pkg_installed() {
    dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q "install ok installed"
}

get_virtio_dir() {
    if command -v xdg-user-dir &>/dev/null && [ "$EUID" -ne 0 ]; then
        echo "$(xdg-user-dir DOWNLOAD)/virtio-drivers"
    elif [ -d "$TARGET_HOME/Descargas" ]; then
        echo "$TARGET_HOME/Descargas/virtio-drivers"
    elif [ -d "$TARGET_HOME/Downloads" ]; then
        echo "$TARGET_HOME/Downloads/virtio-drivers"
    else
        echo "$TARGET_HOME/Descargas/virtio-drivers"
    fi
}

show_help() {
    cat <<EOF
🖥️  Instalador y Optimizador KVM/QEMU/Libvirt - Debian Testing (Forky)

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Instala y configura KVM/QEMU, libvirt, virt-manager, virtiofsd,
                    OVMF, swtpm, VirtIO ISO, nftables, Polkit, ACLs y tuned.
  --status, -s      Muestra el estado actual del entorno de virtualización.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    local virtio_dir
    virtio_dir="$(get_virtio_dir)"

    echo "================================================================="
    echo "🔍 ESTADO DE VIRTUALIZACIÓN (KVM/QEMU) - DEBIAN TESTING (FORKY)"
    echo "================================================================="

    echo "📦 Paquetes clave:"
    for pkg in qemu-system-x86 libvirt-daemon-system virt-manager virtiofsd ovmf swtpm tuned; do
        printf "  • %-22s %s\n" "$pkg:" "$(is_pkg_installed "$pkg" && echo '✅ Instalado' || echo '❌ No instalado')"
    done

    echo "-----------------------------------------------------------------"
    echo "⚙️  Kernel y Aceleración:"
    if [ -e /dev/kvm ]; then
        echo "  • /dev/kvm:              ✅ Disponible"
    else
        echo "  • /dev/kvm:              ❌ No disponible"
    fi

    local nested_val="n/a"
    if [ -f /sys/module/kvm_amd/parameters/nested ]; then
        nested_val=$(cat /sys/module/kvm_amd/parameters/nested 2>/dev/null || echo "n/a")
        echo "  • KVM AMD Nested:        $nested_val"
    elif [ -f /sys/module/kvm_intel/parameters/nested ]; then
        nested_val=$(cat /sys/module/kvm_intel/parameters/nested 2>/dev/null || echo "n/a")
        echo "  • KVM Intel Nested:      $nested_val"
    else
        echo "  • KVM Nested:            ⚠️ Módulo kvm_amd/kvm_intel no cargado"
    fi

    for mod in vhost_net vhost_vsock; do
        printf "  • %-22s %s\n" "Módulo $mod:" "$(lsmod | grep -q "^${mod}\b" && echo '✅ Cargado' || echo '❌ No cargado')"
    done

    echo "-----------------------------------------------------------------"
    echo "🌐 Servicios, Red y Firewall:"
    printf "  • %-22s %s\n" "libvirtd.service:" "$(systemctl is-active libvirtd.service 2>/dev/null || echo 'inactivo')"
    printf "  • %-22s %s\n" "libvirtd.socket:" "$(systemctl is-active libvirtd.socket 2>/dev/null || echo 'inactivo')"
    printf "  • %-22s %s\n" "tuned.service:" "$(systemctl is-active tuned.service 2>/dev/null || echo 'inactivo')"
    if command -v tuned-adm &>/dev/null; then
        echo "  • Perfil tuned activo:   $(tuned-adm active 2>/dev/null | sed 's/Current active profile: //' || echo 'desconocido')"
    fi
    printf "  • %-22s %s\n" "firewalld.service:" "$(systemctl is-active firewalld.service 2>/dev/null || echo 'inactivo')"
    if [ -f /etc/libvirt/network.conf ]; then
        local fw_backend
        fw_backend=$(grep -E '^firewall_backend\s*=' /etc/libvirt/network.conf 2>/dev/null | tail -n1 || echo 'predeterminado')
        echo "  • Libvirt firewall:      $fw_backend"
    fi

    echo "-----------------------------------------------------------------"
    echo "👤 Usuario, Permisos y Recursos:"
    echo "  • Usuario objetivo:      $TARGET_USER"
    echo "  • Grupos del usuario:    $(id -nG "$TARGET_USER" 2>/dev/null | tr ' ' ', ')"
    echo "  • Regla Polkit:          $([ -f /etc/polkit-1/rules.d/80-libvirt.rules ] && echo '✅ Configurada' || echo '❌ No')"
    echo "  • virtio-win.iso:        $([ -f "$virtio_dir/virtio-win.iso" ] && echo "✅ $virtio_dir/virtio-win.iso" || echo '❌ No descargada')"
    echo "  • LIBVIRT_DEFAULT_URI:   ${LIBVIRT_DEFAULT_URI:-'(no definida en sesión actual)'}"
    echo "================================================================="
}

case "${1:-}" in
    --status|-s|status) show_status; exit 0 ;;
    --help|-h|help) show_help; exit 0 ;;
esac

echo "🚀 Configurando entorno de virtualización de alto rendimiento (KVM/QEMU) en Debian Testing (Forky)..."

# 1. Instalación idempotente de paquetes necesarios
missing_pkgs=()
for pkg in "${PACKAGES[@]}"; do
    if ! is_pkg_installed "$pkg"; then
        missing_pkgs+=("$pkg")
    fi
done

if [ ${#missing_pkgs[@]} -gt 0 ]; then
    echo "📦 Instalando paquetes faltantes de virtualización vía APT (${missing_pkgs[*]})..."
    require_root
    export DEBIAN_FRONTEND=noninteractive
    $SUDO apt-get update -qq
    $SUDO apt-get install -y "${missing_pkgs[@]}"
else
    echo "✅ Todos los paquetes de KVM/QEMU, libvirt, virtiofsd y swtpm ya están instalados."
fi

# Deshabilitar demonio standalone 'dnsmasq' si estuviera activo para no capturar el puerto 53
if systemctl is-active --quiet dnsmasq.service 2>/dev/null || systemctl is-enabled --quiet dnsmasq.service 2>/dev/null; then
    echo "ℹ️ Deshabilitando servicio standalone dnsmasq para permitir que libvirt gestione virbr0..."
    require_root
    $SUDO systemctl stop dnsmasq.service 2>/dev/null || true
    $SUDO systemctl disable dnsmasq.service 2>/dev/null || true
fi

# 2. Controladores VirtIO para Windows (ISO estable oficial de Fedora, descarga atómica)
VIRTIO_DIR="$(get_virtio_dir)"
mkdir -p "$VIRTIO_DIR"
if [ ! -s "$VIRTIO_DIR/virtio-win.iso" ]; then
    echo "⬇️ Descargando la versión estable más reciente de virtio-win.iso en $VIRTIO_DIR..."
    VIRTIO_TMP="$VIRTIO_DIR/virtio-win.iso.tmp"
    if curl -fsSL --retry 3 -o "$VIRTIO_TMP" "https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/stable-virtio/virtio-win.iso"; then
        mv -f "$VIRTIO_TMP" "$VIRTIO_DIR/virtio-win.iso"
        echo "✅ ISO de VirtIO descargada correctamente."
    else
        rm -f "$VIRTIO_TMP"
        echo "⚠️ No se pudo descargar virtio-win.iso (puedes reintentar más tarde)."
    fi
else
    echo "✅ ISO de VirtIO ya presente en $VIRTIO_DIR/virtio-win.iso"
fi

# 3. Módulos del Kernel, Virtualización Anidada (Nested KVM) y vhost_net/vhost_vsock
echo "ℹ️ Configurando virtualización anidada (Nested KVM) y aceleración vhost..."
require_root
$SUDO mkdir -p /etc/modprobe.d /etc/modules-load.d

CPU_VENDOR=$(awk -F: '/vendor_id/{gsub(/^[ \t]+/, "", $2); print $2; exit}' /proc/cpuinfo || true)
if [ "$CPU_VENDOR" = "GenuineIntel" ]; then
    echo "options kvm_intel nested=1" | $SUDO tee /etc/modprobe.d/kvm_intel.conf >/dev/null
    if [ "$(cat /sys/module/kvm_intel/parameters/nested 2>/dev/null || echo 0)" != "1" ] && \
       [ "$(cat /sys/module/kvm_intel/parameters/nested 2>/dev/null || echo N)" != "Y" ]; then
        $SUDO modprobe -r kvm_intel 2>/dev/null || true
        $SUDO modprobe kvm_intel 2>/dev/null || true
    fi
elif [ "$CPU_VENDOR" = "AuthenticAMD" ]; then
    echo "options kvm_amd nested=1" | $SUDO tee /etc/modprobe.d/kvm_amd.conf >/dev/null
    if [ "$(cat /sys/module/kvm_amd/parameters/nested 2>/dev/null || echo 0)" != "1" ] && \
       [ "$(cat /sys/module/kvm_amd/parameters/nested 2>/dev/null || echo N)" != "Y" ]; then
        $SUDO modprobe -r kvm_amd 2>/dev/null || true
        $SUDO modprobe kvm_amd 2>/dev/null || true
    fi
fi

cat <<'EOF' | $SUDO tee /etc/modules-load.d/kvm-vhost.conf >/dev/null
vhost_net
vhost_vsock
EOF
$SUDO modprobe vhost_net 2>/dev/null || true
$SUDO modprobe vhost_vsock 2>/dev/null || true

# 4. Ajustes de /etc/libvirt/qemu.conf (usuario y grupo estándar libvirt-qemu:kvm en Debian)
if [ -f /etc/libvirt/qemu.conf ]; then
    echo "ℹ️ Asegurando configuración estándar en /etc/libvirt/qemu.conf..."
    $SUDO sed -i 's/^user = .*/#user = "libvirt-qemu"/' /etc/libvirt/qemu.conf 2>/dev/null || true
    $SUDO sed -i 's/^group = .*/#group = "kvm"/' /etc/libvirt/qemu.conf 2>/dev/null || true
fi

# 5. Ajustes de Firewall Nftables en Libvirt (/etc/libvirt/network.conf)
if [ -f /etc/libvirt/network.conf ]; then
    echo "ℹ️ Configurando backend de firewall nftables en libvirt..."
    if grep -qE '^#*firewall_backend\s*=' /etc/libvirt/network.conf; then
        $SUDO sed -i 's/^#*firewall_backend\s*=.*/firewall_backend = "nftables"/' /etc/libvirt/network.conf
    else
        echo 'firewall_backend = "nftables"' | $SUDO tee -a /etc/libvirt/network.conf >/dev/null
    fi
fi

# Integración con Firewalld si está activo (estándar del sistema)
if systemctl is-active --quiet firewalld.service 2>/dev/null; then
    echo "ℹ️ Integrando interfaz virbr0 en Firewalld..."
    if ! $SUDO firewall-cmd --zone=trusted --query-interface=virbr0 &>/dev/null; then
        $SUDO firewall-cmd --permanent --zone=trusted --add-interface=virbr0 >/dev/null 2>&1 || true
        $SUDO firewall-cmd --reload >/dev/null 2>&1 || true
    fi
fi

# 6. Verificación de capacidades KVM del Host
echo "ℹ️ Verificando soporte de hardware KVM..."
virt-host-validate qemu || echo "⚠️ Advertencia: Revisa que la virtualización VT-x / AMD-V esté habilitada en tu BIOS/UEFI."

# 7. Inicialización de Clave de Secretos (Debian 13+ / Forky)
echo "ℹ️ Verificando soporte de cifrado de secretos libvirt..."
$SUDO mkdir -p /var/lib/libvirt/secrets
$SUDO chmod 700 /var/lib/libvirt/secrets
if [ -f /usr/lib/systemd/system/virt-secret-init-encryption.service ]; then
    if [ ! -s /var/lib/libvirt/secrets/secrets-encryption-key ]; then
        $SUDO rm -f /var/lib/libvirt/secrets/secrets-encryption-key
        $SUDO systemctl start virt-secret-init-encryption.service 2>/dev/null || true
    fi
fi

# 8. Reglas de Polkit para virt-manager sin contraseña
echo "ℹ️ Configurando reglas de Polkit para el grupo libvirt..."
$SUDO mkdir -p /etc/polkit-1/rules.d
cat <<'EOF' | $SUDO tee /etc/polkit-1/rules.d/80-libvirt.rules >/dev/null
/* Permitir gestión completa de libvirt/KVM a los miembros del grupo libvirt */
polkit.addRule(function(action, subject) {
    if (action.id == "org.libvirt.unix.manage" && subject.isInGroup("libvirt")) {
        return polkit.Result.YES;
    }
});
EOF
$SUDO chmod 644 /etc/polkit-1/rules.d/80-libvirt.rules

# 9. Configuración de Servicios y Sockets de Libvirt
echo "ℹ️ Habilitando sockets y demonio de libvirt..."
$SUDO systemctl daemon-reload
$SUDO systemctl enable --now virtlogd.socket virtlockd.socket 2>/dev/null || true
$SUDO systemctl enable --now libvirtd.socket libvirtd-ro.socket libvirtd-admin.socket 2>/dev/null || true
$SUDO systemctl enable --now libvirtd.service 2>/dev/null || true
$SUDO systemctl restart libvirtd.service 2>/dev/null || true

# 10. Configuración de Red Virtual y Storage Pool por Defecto
echo "ℹ️ Configurando red virtual NAT por defecto (virbr0)..."
$SUDO virsh net-start default 2>/dev/null || true
$SUDO virsh net-autostart default 2>/dev/null || true

echo "ℹ️ Configurando pool de almacenamiento por defecto..."
$SUDO virsh pool-start default 2>/dev/null || true
$SUDO virsh pool-autostart default 2>/dev/null || true

# 11. Configuración de Bridge Linux (br0) solo para interfaces Ethernet cableadas gestionadas por NetworkManager
echo "ℹ️ Comprobando compatibilidad de Bridge de red (br0)..."
PHYS_IFACE=$(ip -o route show default 2>/dev/null | awk '{print $5; exit}' || true)

if [ -n "$PHYS_IFACE" ] && [[ "$PHYS_IFACE" =~ ^(en|eth) ]] && command -v nmcli &>/dev/null; then
    if ! nmcli -t -f NAME con show 2>/dev/null | grep -qx "br0"; then
        echo "ℹ️ Creando bridge br0 sobre la interfaz Ethernet $PHYS_IFACE..."
        $SUDO nmcli con add type bridge ifname br0 con-name br0
        $SUDO nmcli con add type bridge-slave ifname "$PHYS_IFACE" con-name br0-port master br0
        $SUDO nmcli con modify br0 ipv4.method auto

        BRIDGE_XML=$(mktemp /tmp/host-bridge.XXXXXX.xml)
        cat <<'EOF' > "$BRIDGE_XML"
<network>
  <name>host-bridge</name>
  <forward mode='bridge'/>
  <bridge name='br0'/>
</network>
EOF
        $SUDO virsh net-define "$BRIDGE_XML" 2>/dev/null || true
        rm -f "$BRIDGE_XML"
        $SUDO virsh net-start host-bridge 2>/dev/null || true
        $SUDO virsh net-autostart host-bridge 2>/dev/null || true
        echo "✅ Bridge br0 creado y registrado en libvirt como 'host-bridge'."
    else
        echo "✅ El bridge br0 ya existe, omitiendo creación."
    fi
else
    echo "ℹ️ Interfaz principal (${PHYS_IFACE:-ninguna}) no compatible con bridging directo o sin NetworkManager."
    echo "ℹ️ Las máquinas virtuales utilizarán la red virtual NAT por defecto (virbr0)."
fi

# 12. Perfil de Rendimiento Tuned (virtual-host)
echo "ℹ️ Aplicando optimizaciones de rendimiento con tuned (virtual-host)..."
$SUDO systemctl enable --now tuned.service 2>/dev/null || true
$SUDO tuned-adm profile virtual-host 2>/dev/null || true

# 13. Permisos de Usuario y Listas de Control de Acceso (ACL)
echo "ℹ️ Configurando grupos de usuario (libvirt, kvm) para $TARGET_USER..."
$SUDO usermod -aG libvirt,kvm "$TARGET_USER" 2>/dev/null || $SUDO usermod -aG libvirt "$TARGET_USER"

echo "ℹ️ Configurando permisos ACL en /var/lib/libvirt/images..."
$SUDO mkdir -p /var/lib/libvirt/images
$SUDO setfacl -R -m u:"$TARGET_USER":rwX /var/lib/libvirt/images 2>/dev/null || true
$SUDO setfacl -d -m u:"$TARGET_USER":rwX /var/lib/libvirt/images 2>/dev/null || true

# 14. Variable de Entorno LIBVIRT_DEFAULT_URI
echo "ℹ️ Configurando LIBVIRT_DEFAULT_URI en el entorno del usuario..."
if [ -d "/etc/bashrc.d" ] || [ -d "$TARGET_HOME/.bashrc.d" ]; then
    mkdir -p "$TARGET_HOME/.bashrc.d"
    cat <<'EOF' > "$TARGET_HOME/.bashrc.d/virtualization.sh"
# Configuración KVM/QEMU conectando al modo de sistema por defecto
export LIBVIRT_DEFAULT_URI="qemu:///system"
EOF
    echo "✅ Configuración modular creada en $TARGET_HOME/.bashrc.d/virtualization.sh"
else
    if ! grep -q "LIBVIRT_DEFAULT_URI" "$TARGET_HOME/.bashrc" 2>/dev/null; then
        printf '\n# Configuración KVM/QEMU conectando al modo de sistema por defecto\nexport LIBVIRT_DEFAULT_URI="qemu:///system"\n' >> "$TARGET_HOME/.bashrc"
        echo "✅ Variable LIBVIRT_DEFAULT_URI añadida a $TARGET_HOME/.bashrc"
    else
        echo "✅ LIBVIRT_DEFAULT_URI ya estaba configurada en $TARGET_HOME/.bashrc"
    fi
fi

echo "================================================================="
echo "✅ Entorno de Virtualización KVM/QEMU para Debian Testing (Forky) listo."
echo "💡 Recuerda reiniciar o cerrar sesión para aplicar los grupos (libvirt, kvm)."
echo "================================================================="
