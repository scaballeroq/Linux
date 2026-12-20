#!/usr/bin/env bash
# =============================================================================
# virtualization.sh - Instalación y Optimización Avanzada de Virtualización (KVM/QEMU)
# Sistema: Arch Linux / Omarchy (Hyprland Wayland, Ryzen/Intel, Vega/Radeon, Btrfs)
# =============================================================================

set -euo pipefail

BOLD=$'\033[1m'
RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[1;33m'
CYAN=$'\033[0;36m'
NC=$'\033[0m'

log_info() { echo -e "${CYAN}ℹ️  $1${NC}"; }
log_ok()   { echo -e "${GREEN}✅ $1${NC}"; }
log_warn() { echo -e "${YELLOW}⚠️  $1${NC}"; }
log_err()  { echo -e "${RED}❌ $1${NC}" >&2; }

TARGET_USER="${SUDO_USER:-$USER}"
TARGET_HOME=$(getent passwd "$TARGET_USER" 2>/dev/null | cut -d: -f6 || true)
[ -z "$TARGET_HOME" ] && TARGET_HOME="$HOME"

WITH_WINDOWS=false
STATUS_ONLY=false
SKIP_BRIDGE=false
TEMP_FILES=()

cleanup() {
    if [ "${#TEMP_FILES[@]}" -gt 0 ]; then
        rm -f "${TEMP_FILES[@]}" 2>/dev/null || true
    fi
}
trap cleanup EXIT

# ---------------------------------------------------------------------------
# Utilidades
# ---------------------------------------------------------------------------
show_help() {
    cat <<EOF
${BOLD}Uso:${NC} $0 [OPCIONES]

Script de aprovisionamiento y optimización de virtualización KVM/QEMU en Omarchy,
diseñado para maximizar el rendimiento y la integración de distribuciones Linux
invitadas bajo entornos Hyprland (Wayland) y el ecosistema Omarchy.

${BOLD}OPCIONES:${NC}
  -s, --status, --check Verifica el estado de KVM, sockets libvirt, módulos del kernel,
                        Polkit, Btrfs NoCoW, UFW/Firewalld y red sin realizar cambios.
  --with-windows        Descarga también la ISO de controladores VirtIO para Windows (virtio-win.iso).
  --no-bridge           Omite la creación automática del bridge Ethernet 'br0' (host-bridge).
  -h, --help            Muestra esta ayuda y recomendaciones para VMs Linux.

${BOLD}CARACTERÍSTICAS Y OPTIMIZACIONES PARA OMARCHY + HYPRLAND:${NC}
  - Integración Hyprland Wayland: Regla Polkit sin contraseñas, gnome-boxes, virt-manager,
    spice-gtk y usbredir para portapapeles y USB compartido bidireccional.
  - Soporte 3D VirGL (virglrenderer + virtio-gpu-gl) con grupo 'render' para AMD Vega/Radeon.
  - Almacenamiento Btrfs NoCoW (+C) en /var/lib/libvirt/images para evitar fragmentación e IOPS lentos.
  - Compartición ultrarrápida de carpetas mediante VirtioFS (virtiofsd en Rust).
  - Aceleración por hardware AMD AVIC / Intel EPT y virtualización anidada (Nested KVM).
  - Aceleración de red del kernel (vhost_net, vhost_vsock) y sockets modulares Libvirt.
  - Deduplicación de memoria RAM (KSM vía tmpfiles.d) respetando power-profiles-daemon y ananicy-cpp.
  - Integración nativa con UFW de Omarchy (y soporte para Firewalld si está activo).
  - Protección de interfaces Wi-Fi para evitar desconexiones en portátiles.
EOF
}

require_valid_user() {
    if [ "$TARGET_USER" = "root" ] || [ -z "$TARGET_USER" ]; then
        log_err "Ejecuta este script con tu usuario normal (o vía sudo desde un usuario válido), no como root directo."
        exit 1
    fi
}

# Actualiza o añade una clave "clave = valor" en archivos de configuración de libvirt
set_libvirt_kv() {
    local file="$1"
    local key="$2"
    local value="$3"

    [ -f "$file" ] || return 0

    if grep -qE "^#?[[:space:]]*${key}[[:space:]]*=" "$file"; then
        sudo sed -i -E "0,/^#?[[:space:]]*${key}[[:space:]]*=/s|^#?[[:space:]]*${key}[[:space:]]*=.*|${key} = ${value}|" "$file"
    else
        echo "${key} = ${value}" | sudo tee -a "$file" > /dev/null
    fi
}

is_wireless_iface() {
    local iface="$1"
    [ -z "$iface" ] && return 1
    [[ "$iface" =~ ^wl ]] && return 0
    [ -d "/sys/class/net/$iface/wireless" ] && return 0
    if command -v iw >/dev/null 2>&1; then
        iw dev "$iface" info >/dev/null 2>&1 && return 0
    fi
    return 1
}

get_download_dir() {
    local dl_dir=""
    if command -v xdg-user-dir >/dev/null 2>&1; then
        if [ "$EUID" -eq 0 ]; then
            dl_dir=$(sudo -u "$TARGET_USER" HOME="$TARGET_HOME" xdg-user-dir DOWNLOAD 2>/dev/null || true)
        else
            dl_dir=$(xdg-user-dir DOWNLOAD 2>/dev/null || true)
        fi
    fi

    if [ -n "$dl_dir" ] && [ "$dl_dir" != "$TARGET_HOME" ]; then
        echo "$dl_dir"
    elif [ -d "$TARGET_HOME/Descargas" ]; then
        echo "$TARGET_HOME/Descargas"
    else
        echo "$TARGET_HOME/Downloads"
    fi
}

# ---------------------------------------------------------------------------
# Diagnóstico (--status)
# ---------------------------------------------------------------------------
check_status() {
    echo "================================================================="
    echo "🔍 DIAGNÓSTICO DEL ENTORNO DE VIRTUALIZACIÓN (Omarchy + Hyprland)"
    echo "================================================================="

    echo -n "• Entorno de Escritorio Host: "
    local desktop="${XDG_CURRENT_DESKTOP:-Desconocido}"
    local session_type="${XDG_SESSION_TYPE:-Desconocido}"
    echo "✅ $desktop ($session_type)"

    echo -n "• Soporte de Virtualización Hardware: "
    if grep -E -q '(vmx|svm)' /proc/cpuinfo; then
        echo "✅ Detectado ($(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | xargs))"
    else
        echo "❌ No detectado o deshabilitado en BIOS/UEFI."
    fi

    echo -n "• Parámetros KVM activos: "
    if [ -d /sys/module/kvm_amd/parameters ]; then
        local nested avic npt
        nested=$(cat /sys/module/kvm_amd/parameters/nested 2>/dev/null || echo "?")
        avic=$(cat /sys/module/kvm_amd/parameters/avic 2>/dev/null || echo "?")
        npt=$(cat /sys/module/kvm_amd/parameters/npt 2>/dev/null || echo "?")
        echo "kvm_amd (nested=$nested, avic=$avic, npt=$npt)"
    elif [ -d /sys/module/kvm_intel/parameters ]; then
        local nested ept
        nested=$(cat /sys/module/kvm_intel/parameters/nested 2>/dev/null || echo "?")
        ept=$(cat /sys/module/kvm_intel/parameters/ept 2>/dev/null || echo "?")
        echo "kvm_intel (nested=$nested, ept=$ept)"
    else
        echo "ℹ️ Módulo kvm_amd/kvm_intel no cargado aún"
    fi

    echo -n "• Dispositivo /dev/kvm: "
    if [ -e /dev/kvm ]; then
        if [ -w /dev/kvm ]; then
            echo "✅ Accesible con permisos de escritura"
        else
            echo "⚠️ Presente pero sin permisos de escritura (requiere pertenecer al grupo kvm)"
        fi
    else
        echo "❌ No encontrado."
    fi

    echo -n "• Módulos de aceleración de red/kernel: "
    local modules=("vhost_net" "vhost_vsock" "tun")
    local loaded=()
    for mod in "${modules[@]}"; do
        if grep -q "^${mod} " /proc/modules 2>/dev/null; then
            loaded+=("$mod")
        fi
    done
    echo "${loaded[*]:-Ninguno cargado}"

    echo "• Estado de sockets modulares de Libvirt:"
    local sockets=(
        "virtqemud.socket"
        "virtnetworkd.socket"
        "virtstoraged.socket"
        "virtnodedevd.socket"
        "virtnwfilterd.socket"
        "virtsecretd.socket"
        "virtproxyd.socket"
    )
    for s in "${sockets[@]}"; do
        local state
        state=$(systemctl is-active "$s" 2>/dev/null || true)
        [ -z "$state" ] && state="inactivo"
        echo "  - $s: $state"
    done

    echo -n "• Estado de la red virtual 'default': "
    if ip link show virbr0 >/dev/null 2>&1; then
        echo "✅ Activa (interfaz virbr0 levantada)"
    elif command -v virsh >/dev/null 2>&1 && virsh -c qemu:///system net-info default >/dev/null 2>&1; then
        echo "✅ Activa (iniciada en libvirt)"
    elif [ -f /etc/libvirt/qemu/networks/autostart/default.xml ] || [ -f /etc/libvirt/qemu/networks/default.xml ]; then
        echo "ℹ️ Definida pero inactiva (se activará al iniciar los sockets de libvirt)"
    else
        echo "⚠️ No iniciada o pendiente de configuración inicial"
    fi

    echo -n "• Cortafuegos (Libvirt virbr0): "
    if command -v ufw >/dev/null 2>&1 && systemctl is-active --quiet ufw 2>/dev/null; then
        if [ "$EUID" -eq 0 ] || sudo -n true 2>/dev/null; then
            if sudo -n ufw status 2>/dev/null | grep -q "virbr0"; then
                echo "✅ UFW activo con reglas para virbr0"
            else
                echo "ℹ️ UFW activo (reglas virbr0 pendientes o gestionadas por DEFAULT_FORWARD_POLICY)"
            fi
        else
            echo "ℹ️ UFW activo (ejecuta con sudo para inspeccionar reglas de virbr0)"
        fi
    elif command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld 2>/dev/null; then
        if firewall-cmd --get-zones 2>/dev/null | grep -qw "libvirt"; then
            echo "✅ Firewalld activo con zona 'libvirt'"
        else
            echo "⚠️ Firewalld activo, pero zona 'libvirt' no cargada aún"
        fi
    else
        echo "ℹ️ Ni UFW ni Firewalld activos"
    fi

    echo -n "• Almacenamiento VM (/var/lib/libvirt/images): "
    if [ -d /var/lib/libvirt/images ]; then
        local fs_type
        fs_type=$(stat -f -c %T /var/lib/libvirt/images 2>/dev/null || true)
        if [ "$fs_type" = "btrfs" ]; then
            if lsattr -d /var/lib/libvirt/images 2>/dev/null | awk '{print $1}' | grep -q 'C'; then
                echo "✅ Btrfs NoCoW (+C activo, optimizado para IOPS)"
            else
                echo "⚠️ Btrfs con Copy-on-Write activo (se recomienda chattr +C)"
            fi
        else
            echo "✅ Presente ($fs_type)"
        fi
    else
        echo "ℹ️ Pendiente de creación"
    fi

    echo -n "• Regla Polkit sin contraseñas para Hyprland: "
    if [ -f /etc/polkit-1/rules.d/50-libvirt.rules ]; then
        echo "✅ Presente (/etc/polkit-1/rules.d/50-libvirt.rules)"
    else
        echo "⚠️ No configurada (Hyprland solicitará contraseña de root para virt-manager/boxes)"
    fi

    echo -n "• Variable LIBVIRT_DEFAULT_URI: "
    if [ "${LIBVIRT_DEFAULT_URI:-}" = "qemu:///system" ]; then
        echo "✅ Activa en sesión (qemu:///system)"
    elif [ -f "$TARGET_HOME/.config/environment.d/10-libvirt.conf" ]; then
        echo "ℹ️ Configurada en environment.d (requiere recargar sesión)"
    else
        echo "⚠️ No configurada"
    fi

    echo -n "• Pertenencia a grupos requeridos ($TARGET_USER): "
    local user_groups
    user_groups=$(id -Gn "$TARGET_USER" 2>/dev/null || true)
    if [[ "$user_groups" =~ (^|[[:space:]])libvirt($|[[:space:]]) ]] \
        && [[ "$user_groups" =~ (^|[[:space:]])kvm($|[[:space:]]) ]] \
        && [[ "$user_groups" =~ (^|[[:space:]])render($|[[:space:]]) ]]; then
        echo "✅ libvirt, kvm, render"
    else
        echo "⚠️ Incompleto ($user_groups). Recomendados: libvirt, kvm, render."
    fi

    echo "• Interfaces gráficas de usuario:"
    echo -n "  - virt-manager (Avanzado): "
    pacman -Q virt-manager >/dev/null 2>&1 && echo "✅ Instalado" || echo "❌ No instalado"
    echo -n "  - gnome-boxes (Minimalista): "
    pacman -Q gnome-boxes >/dev/null 2>&1 && echo "✅ Instalado" || echo "ℹ️ No instalado (opcional)"

    echo -n "• Gestor de energía y recursos Omarchy: "
    local res_info=()
    systemctl is-active --quiet ananicy-cpp 2>/dev/null && res_info+=("ananicy-cpp: activo")
    systemctl is-active --quiet power-profiles-daemon 2>/dev/null && res_info+=("power-profiles-daemon: activo")
    echo "${res_info[*]:-Estándar}"

    echo -n "• Deduplicación de memoria KSM: "
    if [ -f /sys/kernel/mm/ksm/run ] && [ "$(cat /sys/kernel/mm/ksm/run 2>/dev/null)" = "1" ]; then
        echo "✅ Activo (KSM en ejecución)"
    else
        echo "ℹ️ Inactivo o desactivado"
    fi

    echo -n "• Herramientas de optimización y aceleración: "
    local tools=("virglrenderer" "virtiofsd" "osinfo-db" "spice-gtk" "usbredir" "swtpm")
    local found_tools=()
    for t in "${tools[@]}"; do
        pacman -Q "$t" >/dev/null 2>&1 && found_tools+=("$t")
    done
    echo "${found_tools[*]:-Ninguna instalada}"

    echo "================================================================="
}

# ---------------------------------------------------------------------------
# Pasos de instalación y configuración
# ---------------------------------------------------------------------------
install_packages() {
    log_info "Instalando QEMU, libvirt, virt-manager, gnome-boxes, virglrenderer, virtiofsd y herramientas auxiliares..."
    sudo pacman -S --needed --noconfirm \
        qemu-desktop \
        libvirt \
        virt-manager \
        virt-viewer \
        gnome-boxes \
        spice-gtk \
        usbredir \
        dnsmasq \
        dmidecode \
        bridge-utils \
        openbsd-netcat \
        iptables-nft \
        nftables \
        edk2-ovmf \
        swtpm \
        acl \
        libosinfo \
        osinfo-db \
        osinfo-db-tools \
        virglrenderer \
        virtiofsd

    # Herramientas opcionales de inspección/edición de discos VM
    sudo pacman -S --needed --noconfirm guestfs-tools 2>/dev/null || true
}

download_virtio_windows() {
    if [ "$WITH_WINDOWS" != true ]; then
        log_info "Omitiendo descarga de drivers Windows (las distribuciones Linux tienen VirtIO nativo en el kernel)."
        echo "💡 Si requieres Windows en el futuro, ejecuta: $0 --with-windows"
        return 0
    fi

    log_info "Opción --with-windows activada: preparando controladores VirtIO para Windows..."
    local dl_base
    dl_base=$(get_download_dir)
    local virtio_dir="$dl_base/virtio-drivers"
    local iso_path="$virtio_dir/virtio-win.iso"
    local tmp_iso="${iso_path}.part"
    TEMP_FILES+=("$tmp_iso")

    mkdir -p "$virtio_dir"
    if [ ! -f "$iso_path" ]; then
        echo "⬇️ Descargando la versión estable más reciente de virtio-win.iso..."
        if curl -fL --progress-bar -o "$tmp_iso" \
            "https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/stable-virtio/virtio-win.iso"; then
            mv -f "$tmp_iso" "$iso_path"
            log_ok "ISO VirtIO descargada en $iso_path"
        else
            rm -f "$tmp_iso"
            log_warn "No se pudo descargar virtio-win.iso (comprueba la conexión a internet)."
        fi
    else
        log_ok "ISO de VirtIO ya presente en $iso_path"
    fi
    chown -R "$TARGET_USER:$TARGET_USER" "$virtio_dir" 2>/dev/null || true
}

configure_kvm_modules() {
    log_info "Configurando optimizaciones del procesador y virtualización anidada (Nested KVM)..."
    sudo mkdir -p /etc/modprobe.d /etc/modules-load.d

    local cpu_vendor
    cpu_vendor=$(grep -m1 'vendor_id' /proc/cpuinfo | awk '{print $3}' || true)

    if [ "$cpu_vendor" = "AuthenticAMD" ]; then
        echo "• Optimizando KVM para AMD Ryzen (nested=1, avic=1, npt=1)..."
        cat <<EOF | sudo tee /etc/modprobe.d/kvm_amd.conf > /dev/null
# Configuración KVM para procesadores AMD Ryzen / Zen
options kvm_amd nested=1 avic=1 npt=1
EOF
        if sudo modprobe -r kvm_amd 2>/dev/null; then
            sudo modprobe kvm_amd 2>/dev/null || true
        else
            log_warn "kvm_amd está en uso; los nuevos parámetros se aplicarán tras reiniciar."
        fi
    elif [ "$cpu_vendor" = "GenuineIntel" ]; then
        echo "• Optimizando KVM para Intel Core (nested=1, ept=1, vpid=1, pml=1)..."
        cat <<EOF | sudo tee /etc/modprobe.d/kvm_intel.conf > /dev/null
# Configuración KVM para procesadores Intel Core / Xeon
options kvm_intel nested=1 ept=1 vpid=1 pml=1
EOF
        if sudo modprobe -r kvm_intel 2>/dev/null; then
            sudo modprobe kvm_intel 2>/dev/null || true
        else
            log_warn "kvm_intel está en uso; los nuevos parámetros se aplicarán tras reiniciar."
        fi
    fi

    log_info "Habilitando aceleración en el kernel (vhost_net, vhost_vsock, tun)..."
    cat <<EOF | sudo tee /etc/modules-load.d/kvm-vhost.conf > /dev/null
vhost_net
vhost_vsock
tun
EOF
    sudo modprobe vhost_net 2>/dev/null || true
    sudo modprobe vhost_vsock 2>/dev/null || true
    sudo modprobe tun 2>/dev/null || true
}

configure_libvirt_configs() {
    log_info "Configurando /etc/libvirt/qemu.conf para audio PipeWire e integración de sesión..."
    if [ -f /etc/libvirt/qemu.conf ]; then
        set_libvirt_kv /etc/libvirt/qemu.conf "user" "\"$TARGET_USER\""
        set_libvirt_kv /etc/libvirt/qemu.conf "group" "\"kvm\""
        set_libvirt_kv /etc/libvirt/qemu.conf "dynamic_ownership" "1"
    fi
}

configure_firewall() {
    log_info "Configurando backend de firewall e integración de red en libvirt..."

    if command -v ufw >/dev/null 2>&1 && (systemctl is-active --quiet ufw || systemctl is-enabled --quiet ufw); then
        if [ -f /etc/libvirt/network.conf ]; then
            echo "• UFW nativo de Omarchy detectado: configurando firewall_backend = \"nftables\"..."
            set_libvirt_kv /etc/libvirt/network.conf "firewall_backend" "\"nftables\""
        fi
        if [ -f /etc/default/ufw ]; then
            sudo sed -i 's/^DEFAULT_FORWARD_POLICY=.*/DEFAULT_FORWARD_POLICY="ACCEPT"/' /etc/default/ufw 2>/dev/null || true
        fi
        if systemctl is-active --quiet ufw; then
            sudo ufw allow in on virbr0 comment "Libvirt virbr0 in" >/dev/null 2>&1 || true
            sudo ufw allow out on virbr0 comment "Libvirt virbr0 out" >/dev/null 2>&1 || true
            sudo ufw route allow in on virbr0 comment "Libvirt virbr0 route in" >/dev/null 2>&1 || true
            sudo ufw route allow out on virbr0 comment "Libvirt virbr0 route out" >/dev/null 2>&1 || true
            sudo ufw reload >/dev/null 2>&1 || true
            log_ok "Reglas para puente virbr0 y reenvío aplicadas en UFW."
        fi
    elif command -v firewall-cmd >/dev/null 2>&1 && (systemctl is-active --quiet firewalld || systemctl is-enabled --quiet firewalld); then
        if [ -f /etc/libvirt/network.conf ]; then
            echo "• Firewalld detectado: configurando firewall_backend = \"iptables\" (iptables-nft)..."
            set_libvirt_kv /etc/libvirt/network.conf "firewall_backend" "\"iptables\""
        fi
        if systemctl is-active --quiet firewalld; then
            sudo firewall-cmd --reload 2>/dev/null || true
            sudo firewall-cmd --permanent --zone=libvirt --add-interface=virbr0 2>/dev/null || true
            sudo firewall-cmd --permanent --zone=libvirt --add-forward 2>/dev/null || true
            sudo firewall-cmd --permanent --zone=home --add-masquerade 2>/dev/null || true
            sudo firewall-cmd --permanent --zone=public --add-masquerade 2>/dev/null || true
            sudo firewall-cmd --reload 2>/dev/null || true
            log_ok "Reglas de reenvío y masquerade aplicadas en Firewalld (zonas libvirt y home)."
        fi
    else
        if [ -f /etc/libvirt/network.conf ]; then
            echo "• Sin cortafuegos activo: manteniendo firewall_backend = \"nftables\"..."
            set_libvirt_kv /etc/libvirt/network.conf "firewall_backend" "\"nftables\""
        fi
    fi
}

configure_polkit() {
    log_info "Configurando regla Polkit para gestión sin contraseña en Hyprland..."
    sudo mkdir -p /etc/polkit-1/rules.d
    cat <<EOF | sudo tee /etc/polkit-1/rules.d/50-libvirt.rules > /dev/null
/* Permitir a usuarios en el grupo libvirt gestionar la virtualización sin pedir contraseña en Hyprland */
polkit.addRule(function(action, subject) {
    if (action.id.indexOf("org.libvirt") === 0 && subject.isInGroup("libvirt")) {
        return polkit.Result.YES;
    }
});
EOF
    sudo chmod 644 /etc/polkit-1/rules.d/50-libvirt.rules
    log_ok "Regla Polkit /etc/polkit-1/rules.d/50-libvirt.rules configurada."
}

configure_libvirt_daemons() {
    log_info "Configurando daemons modulares de Libvirt (Systemd Socket Activation)..."
    sudo systemctl stop libvirtd.service libvirtd.socket libvirtd-ro.socket libvirtd-admin.socket 2>/dev/null || true
    sudo systemctl disable libvirtd.service libvirtd.socket libvirtd-ro.socket libvirtd-admin.socket 2>/dev/null || true

    sudo systemctl enable --now \
        virtqemud.socket \
        virtnetworkd.socket \
        virtstoraged.socket \
        virtnodedevd.socket \
        virtnwfilterd.socket \
        virtsecretd.socket \
        virtproxyd.socket 2>/dev/null || true

    # Recargar servicios modulares si ya estaban activos para aplicar cambios en qemu.conf / network.conf
    sudo systemctl try-restart virtqemud.service virtnetworkd.service virtstoraged.service 2>/dev/null || true
}

configure_network_and_storage() {
    log_info "Asegurando red virtual NAT por defecto (virbr0)..."
    sudo systemctl restart virtnetworkd.service 2>/dev/null || true

    if ! sudo virsh net-info default >/dev/null 2>&1; then
        if [ -f /etc/libvirt/qemu/networks/default.xml ]; then
            sudo virsh net-define /etc/libvirt/qemu/networks/default.xml 2>/dev/null || true
        fi
    fi

    if LANG=C sudo virsh net-info default 2>/dev/null | grep -q "Active:.*yes"; then
        sudo virsh net-destroy default 2>/dev/null || true
    fi
    sudo virsh net-start default 2>/dev/null || true
    sudo virsh net-autostart default 2>/dev/null || true

    log_info "Configurando directorio de imágenes (/var/lib/libvirt/images)..."
    sudo mkdir -p /var/lib/libvirt/images

    local fs_type
    fs_type=$(stat -f -c %T /var/lib/libvirt/images 2>/dev/null || true)
    if [ "$fs_type" = "btrfs" ]; then
        if ! lsattr -d /var/lib/libvirt/images 2>/dev/null | awk '{print $1}' | grep -q 'C'; then
            echo "  ⚡ Btrfs detectado en /var/lib/libvirt/images: desactivando Copy-on-Write (+C)..."
            sudo chattr +C /var/lib/libvirt/images 2>/dev/null || true
        fi
    fi

    log_info "Asegurando storage pool por defecto..."
    if ! sudo virsh pool-info default >/dev/null 2>&1; then
        sudo virsh pool-define-as --name default --type dir --target /var/lib/libvirt/images 2>/dev/null || true
        sudo virsh pool-build default 2>/dev/null || true
    fi
    sudo virsh pool-start default 2>/dev/null || true
    sudo virsh pool-autostart default 2>/dev/null || true
}

configure_ethernet_bridge() {
    [ "$SKIP_BRIDGE" = true ] && return 0

    log_info "Comprobando interfaz de red principal para conectividad de VMs..."
    local phys_iface
    phys_iface=$(ip -o route show default 2>/dev/null | awk '{print $5; exit}' || true)
    [ -z "$phys_iface" ] && return 0

    if is_wireless_iface "$phys_iface"; then
        echo "• Interfaz activa inalámbrica detectada: '$phys_iface'."
        echo "🛡️ Por restricciones del estándar 802.11 (Wi-Fi), no se crea un bridge directo para evitar desconexiones."
        log_ok "La red NAT por defecto ('default' con virbr0 y vhost_net) ofrece máximo rendimiento y acceso transparente."
        return 0
    fi

    if [ "$phys_iface" = "br0" ]; then
        log_ok "La interfaz principal ya es el bridge br0."
        return 0
    fi

    echo "• Interfaz activa cableada detectada: '$phys_iface'."
    if ! command -v nmcli >/dev/null 2>&1; then
        return 0
    fi

    if ! nmcli con show br0 >/dev/null 2>&1; then
        echo "Creando bridge br0 (STP desactivado) sobre interfaz Ethernet $phys_iface..."
        sudo nmcli con add type bridge ifname br0 con-name br0 bridge.stp no 2>/dev/null || true
        sudo nmcli con add type bridge-slave ifname "$phys_iface" con-name br0-port master br0 2>/dev/null || true
        sudo nmcli con modify br0 ipv4.method auto 2>/dev/null || true
        sudo nmcli con up br0 2>/dev/null || true
    else
        log_ok "El bridge br0 ya existe en NetworkManager."
    fi

    if ! sudo virsh net-info host-bridge >/dev/null 2>&1 && ip link show br0 >/dev/null 2>&1; then
        local bridge_xml
        bridge_xml=$(mktemp /tmp/host-bridge.XXXXXX.xml)
        TEMP_FILES+=("$bridge_xml")
        cat <<EOF > "$bridge_xml"
<network>
  <name>host-bridge</name>
  <forward mode='bridge'/>
  <bridge name='br0'/>
</network>
EOF
        sudo virsh net-define "$bridge_xml" 2>/dev/null || true
        sudo virsh net-start host-bridge 2>/dev/null || true
        sudo virsh net-autostart host-bridge 2>/dev/null || true
        log_ok "Bridge br0 registrado en libvirt como 'host-bridge'."
    fi
}

configure_ksm() {
    log_info "Configurando deduplicación de memoria RAM (KSM) sin alterar power-profiles-daemon..."
    sudo mkdir -p /etc/tmpfiles.d
    cat <<EOF | sudo tee /etc/tmpfiles.d/ksm.conf > /dev/null
# Deduplicación de páginas de memoria RAM compartidas entre VMs KVM
w /sys/kernel/mm/ksm/run - - - - 1
w /sys/kernel/mm/ksm/sleep_millisecs - - - - 100
EOF

    if [ -d /sys/kernel/mm/ksm ]; then
        echo 1 | sudo tee /sys/kernel/mm/ksm/run > /dev/null 2>&1 || true
        echo 100 | sudo tee /sys/kernel/mm/ksm/sleep_millisecs > /dev/null 2>&1 || true
    fi
    log_ok "KSM habilitado. Preservado power-profiles-daemon y ananicy-cpp para gestión óptima de batería."
}

configure_user_permissions() {
    log_info "Configurando grupos de usuario (libvirt, kvm, render) para $TARGET_USER..."
    sudo usermod -aG libvirt,kvm,render "$TARGET_USER" 2>/dev/null || sudo usermod -aG libvirt,kvm "$TARGET_USER"

    log_info "Verificando permisos ACL en /var/lib/libvirt/images..."
    if ! getfacl -p /var/lib/libvirt/images 2>/dev/null | grep -q "^user:${TARGET_USER}:rwX\|^user:${TARGET_USER}:rwx"; then
        sudo setfacl -R -m "u:${TARGET_USER}:rwX" /var/lib/libvirt/images 2>/dev/null || true
        sudo setfacl -d -m "u:${TARGET_USER}:rwX" /var/lib/libvirt/images 2>/dev/null || true
    fi
}

configure_user_env() {
    log_info "Configurando LIBVIRT_DEFAULT_URI para el usuario $TARGET_USER ($TARGET_HOME)..."

    # 1. Sesión de escritorio Hyprland / systemd --user (environment.d)
    mkdir -p "$TARGET_HOME/.config/environment.d"
    cat <<EOF > "$TARGET_HOME/.config/environment.d/10-libvirt.conf"
LIBVIRT_DEFAULT_URI=qemu:///system
EOF
    chown -R "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/.config/environment.d" 2>/dev/null || true

    # 2. Zsh modular (~/.zshrc.d) solo si existe o se usa zsh
    if [ -d "$TARGET_HOME/.zshrc.d" ] || [ -f "$TARGET_HOME/.zshrc" ] || command -v zsh >/dev/null 2>&1; then
        mkdir -p "$TARGET_HOME/.zshrc.d"
        cat <<EOF > "$TARGET_HOME/.zshrc.d/virtualization.zsh"
# Configuración KVM/QEMU conectando al modo de sistema por defecto
export LIBVIRT_DEFAULT_URI="qemu:///system"
EOF
        chown -R "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/.zshrc.d" 2>/dev/null || true
    fi

    # 3. Bash modular (~/.bashrc.d) y fallback en ~/.bashrc si no existe carga modular
    mkdir -p "$TARGET_HOME/.bashrc.d"
    cat <<EOF > "$TARGET_HOME/.bashrc.d/virtualization.sh"
# Configuración KVM/QEMU conectando al modo de sistema por defecto
export LIBVIRT_DEFAULT_URI="qemu:///system"
EOF
    chown -R "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/.bashrc.d" 2>/dev/null || true

    if [ -f "$TARGET_HOME/.bashrc" ] \
        && ! grep -q "bashrc\.d" "$TARGET_HOME/.bashrc" 2>/dev/null \
        && ! grep -q "LIBVIRT_DEFAULT_URI" "$TARGET_HOME/.bashrc" 2>/dev/null; then
        {
            echo ''
            echo '# Configuración KVM/QEMU conectando al modo de sistema por defecto'
            echo "export LIBVIRT_DEFAULT_URI='qemu:///system'"
        } >> "$TARGET_HOME/.bashrc"
        chown "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/.bashrc" 2>/dev/null || true
    fi

    sudo -u "$TARGET_USER" dbus-update-activation-environment --systemd LIBVIRT_DEFAULT_URI=qemu:///system 2>/dev/null || true
    log_ok "Configuración de Virtualización creada con éxito en el perfil de $TARGET_USER."
}

print_summary() {
    echo "================================================================="
    log_ok "Entorno KVM/QEMU en Omarchy con Hyprland configurado y optimizado."
    echo "================================================================="
    echo "💡 OPCIONES GRÁFICAS DISPONIBLES EN Hyprland:"
    echo "  • GNOME Boxes (gnome-boxes): Aplicación nativa y minimalista."
    echo "    - Ideal para pruebas rápidas y descargas directas de ISOs."
    echo "  • Virt-Manager: Interfaz avanzada de control total de máquinas virtuales."
    echo ""
    echo "💡 GUÍA RÁPIDA DE CONFIGURACIÓN PARA LINUX GUESTS EN VIRT-MANAGER:"
    echo "  1. Procesador (CPU):"
    echo "     - Modelo: 'host-passthrough' (rendimiento nativo de CPU e instrucciones AVX2/Zen)."
    echo "  2. Gráficos y Pantalla (Hyprland Wayland 60+ FPS):"
    echo "     - Pantalla: 'SPICE', Tipo de escucha: 'Ninguno' (socket local Unix)."
    echo "     - Activar: 'Aceleración OpenGL'."
    echo "     - Video: 'VirtIO' con casilla 'Aceleración 3D' marcada (VirGL en AMD Vega)."
    echo "  3. Almacenamiento (Disco):"
    echo "     - Bus: 'VirtIO' o 'SCSI' con controlador VirtIO SCSI."
    echo "     - Rendimiento: Modo de caché 'writeback', Motor de E/S 'io_uring', Descarte 'unmap' (TRIM)."
    echo "  4. Compartir Carpetas (Host <-> Guest):"
    echo "     - Añadir Hardware -> Sistema de archivos -> Modo de acceso: 'virtiofs' (requiere memoria compartida memfd)."
    echo "  5. Integración de Portapapeles y Resolución Dinámica:"
    echo "     - En la VM invitada instala: spice-vdagent y qemu-guest-agent"
    echo "       * Arch/Omarchy : sudo pacman -S spice-vdagent qemu-guest-agent"
    echo "       * Fedora       : sudo dnf install spice-vdagent qemu-guest-agent"
    echo "       * Ubuntu/Debian: sudo apt install spice-vdagent qemu-guest-agent"
    echo "================================================================="
    echo "💡 Recuerda reiniciar o cerrar sesión para aplicar los cambios de grupo (libvirt, kvm, render)."
    echo "================================================================="
}

# ---------------------------------------------------------------------------
# Punto de entrada
# ---------------------------------------------------------------------------
main() {
    for arg in "$@"; do
        case "$arg" in
            -s|--status|--check)
                STATUS_ONLY=true
                ;;
            --with-windows)
                WITH_WINDOWS=true
                ;;
            --no-bridge)
                SKIP_BRIDGE=true
                ;;
            -h|--help)
                show_help
                exit 0
                ;;
            *)
                log_err "Opción desconocida: $arg"
                show_help
                exit 1
                ;;
        esac
    done

    if [ "$STATUS_ONLY" = true ]; then
        check_status
        exit 0
    fi

    require_valid_user
    sudo -v

    echo "🚀 Configurando entorno de virtualización de alto rendimiento (KVM/QEMU) en Omarchy..."
    echo "🎯 Optimizado para Omarchy con Hyprland Wayland y distribuciones Linux invitadas..."

    install_packages
    download_virtio_windows
    configure_kvm_modules
    configure_libvirt_configs
    configure_firewall
    configure_polkit

    log_info "Verificando capacidades de virtualización del hardware con virt-host-validate..."
    virt-host-validate qemu || log_warn "Revisa que la virtualización VT-x / AMD-V esté habilitada en tu BIOS/UEFI."

    configure_libvirt_daemons
    configure_network_and_storage
    configure_ethernet_bridge
    configure_ksm
    configure_user_permissions
    configure_user_env
    print_summary
}

main "$@"
