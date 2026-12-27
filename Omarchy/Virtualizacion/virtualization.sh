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

if [ "$EUID" -ne 0 ]; then
    if ! command -v sudo >/dev/null 2>&1; then
        log_err "'sudo' no está disponible. Ejecuta este script con privilegios de superusuario."
        exit 1
    fi
    SUDO="sudo"
else
    SUDO=""
fi

TARGET_USER="${SUDO_USER:-$USER}"
TARGET_GROUP=""
TARGET_HOME=""
if [ -n "$TARGET_USER" ] && [ "$TARGET_USER" != "root" ]; then
    TARGET_GROUP=$(id -gn "$TARGET_USER" 2>/dev/null || echo "$TARGET_USER")
    TARGET_HOME=$(getent passwd "$TARGET_USER" 2>/dev/null | cut -d: -f6 || true)
fi
[ -z "$TARGET_HOME" ] && TARGET_HOME="$HOME"

WITH_WINDOWS=false
STATUS_ONLY=false
SKIP_BRIDGE=false
SKIP_KSM=false
TEMP_FILES=()

# Seguimiento de cambios para recargar solo los servicios afectados
QEMU_CONF_CHANGED=false
NETWORK_CONF_CHANGED=false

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

Script idempotente de aprovisionamiento y optimización de virtualización KVM/QEMU
en Omarchy, diseñado para maximizar el rendimiento y la integración de distribuciones
Linux invitadas bajo entornos Hyprland (Wayland).

${BOLD}OPCIONES:${NC}
  -s, --status, --check Verifica el estado de KVM, sockets libvirt, módulos del kernel,
                        Polkit, Btrfs NoCoW, UFW/Firewalld y red sin realizar cambios.
  --with-windows        Descarga también la ISO de controladores VirtIO para Windows (virtio-win.iso).
  --no-bridge           Omite la creación automática del bridge Ethernet 'br0' (host-bridge).
  --no-ksm              Omite la activación de deduplicación de memoria RAM (KSM).
  -h, --help            Muestra esta ayuda y recomendaciones para VMs Linux.

${BOLD}CARACTERÍSTICAS Y OPTIMIZACIONES PARA OMARCHY + HYPRLAND:${NC}
  - Integración Hyprland Wayland: Regla Polkit sin contraseñas, gnome-boxes, virt-manager,
    spice-gtk y usbredir para portapapeles y USB compartido bidireccional.
  - Soporte 3D VirGL (virglrenderer + virtio-gpu-gl) con grupo 'render' para AMD Vega/Radeon.
  - Almacenamiento Btrfs NoCoW (+C) en /var/lib/libvirt/images para evitar fragmentación e IOPS lentos.
  - Compartición ultrarrápida de carpetas mediante VirtioFS (virtiofsd en Rust).
  - Aceleración por hardware AMD (nested/npt/avic) o Intel (nested/ept/vpid/pml).
  - Aceleración de red del kernel (vhost_net, vhost_vsock) y sockets modulares Libvirt.
  - Deduplicación de memoria RAM (KSM vía tmpfiles.d) optimizada para portátiles.
  - Integración nativa con UFW de Omarchy (y soporte para Firewalld si está activo).
  - Protección de interfaces Wi-Fi y virtuales para evitar desconexiones.
EOF
}

require_valid_user() {
    if [ "$TARGET_USER" = "root" ] || [ -z "$TARGET_USER" ]; then
        log_err "Ejecuta este script con tu usuario normal (o vía sudo desde un usuario válido), no como root directo."
        exit 1
    fi
}

run_root() {
    if [ -n "$SUDO" ]; then
        "$SUDO" "$@"
    else
        "$@"
    fi
}

run_as_user() {
    if [ "$EUID" -eq 0 ]; then
        sudo -u "$TARGET_USER" HOME="$TARGET_HOME" "$@"
    else
        "$@"
    fi
}

# Escribe un archivo del sistema solo si el contenido difiere.
# Retorna 0 si se actualizó, 1 si ya era idéntico. (Usar con `if ...; then`).
write_root_file_if_changed() {
    local dest="$1"
    local mode="${2:-644}"
    local tmp
    tmp=$(mktemp /tmp/omarchy-virt.XXXXXX)
    TEMP_FILES+=("$tmp")
    cat > "$tmp"

    if [ -f "$dest" ] && cmp -s "$tmp" "$dest"; then
        rm -f "$tmp"
        return 1
    fi

    run_root mkdir -p "$(dirname "$dest")"
    run_root install -m "$mode" -o root -g root "$tmp" "$dest"
    rm -f "$tmp"
    return 0
}

# Escribe un archivo en el HOME del usuario preservando propietario/grupo.
# Retorna 0 si se actualizó, 1 si ya era idéntico.
write_user_file_if_changed() {
    local dest="$1"
    local mode="${2:-644}"
    local tmp
    tmp=$(mktemp /tmp/omarchy-virt-user.XXXXXX)
    TEMP_FILES+=("$tmp")
    cat > "$tmp"

    if [ -f "$dest" ] && cmp -s "$tmp" "$dest"; then
        rm -f "$tmp"
        return 1
    fi

    run_as_user mkdir -p "$(dirname "$dest")"
    if [ "$EUID" -eq 0 ]; then
        install -m "$mode" -o "$TARGET_USER" -g "$TARGET_GROUP" "$tmp" "$dest"
    else
        install -m "$mode" "$tmp" "$dest"
    fi
    rm -f "$tmp"
    return 0
}

# Actualiza o añade una clave "clave = valor" en archivos de configuración de libvirt.
# Usa awk para evitar problemas de escape con sed y detecta cambios reales.
# Retorna 0 si se modificó el archivo, 1 si ya tenía ese valor (o no existe).
set_libvirt_kv() {
    local file="$1"
    local key="$2"
    local value="$3"

    [ -f "$file" ] || return 1

    # Comprobar si ya existe la línea activa exacta
    if grep -qE "^[[:space:]]*${key}[[:space:]]*=[[:space:]]*${value}[[:space:]]*$" "$file"; then
        return 1
    fi

    local tmp
    tmp=$(mktemp /tmp/omarchy-libvirt-kv.XXXXXX)
    TEMP_FILES+=("$tmp")

    awk -v k="$key" -v v="$value" '
        BEGIN { updated = 0; pat = "^#?[[:space:]]*" k "[[:space:]]*=" }
        !updated && $0 ~ pat {
            print k " = " v
            updated = 1
            next
        }
        { print }
        END {
            if (!updated) {
                print k " = " v
            }
        }
    ' "$file" > "$tmp"

    if cmp -s "$tmp" "$file"; then
        rm -f "$tmp"
        return 1
    fi

    run_root install -m 644 -o root -g root "$tmp" "$file"
    rm -f "$tmp"
    return 0
}

is_wireless_iface() {
    local iface="$1"
    [ -z "$iface" ] && return 1
    [[ "$iface" =~ ^wl ]] && return 0
    [ -d "/sys/class/net/$iface/wireless" ] && return 0
    [ -d "/sys/class/net/$iface/phy80211" ] && return 0
    if command -v iw >/dev/null 2>&1; then
        iw dev "$iface" info >/dev/null 2>&1 && return 0
    fi
    return 1
}

is_physical_iface() {
    local iface="$1"
    [ -n "$iface" ] && [ -e "/sys/class/net/$iface/device" ]
}

get_download_dir() {
    local dl_dir=""
    if command -v xdg-user-dir >/dev/null 2>&1; then
        dl_dir=$(run_as_user xdg-user-dir DOWNLOAD 2>/dev/null || true)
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
    # Snapshot único de paquetes instalados para evitar múltiples llamadas a pacman -Q
    local installed_pkgs=""
    if command -v pacman >/dev/null 2>&1; then
        installed_pkgs=$(pacman -Qq 2>/dev/null || true)
    fi
    has_pkg() {
        grep -qxF "$1" <<< "$installed_pkgs"
    }

    echo "================================================================="
    echo "🔍 DIAGNÓSTICO DEL ENTORNO DE VIRTUALIZACIÓN (Omarchy + Hyprland)"
    echo "================================================================="

    echo -n "• Entorno de Escritorio Host: "
    local desktop="${XDG_CURRENT_DESKTOP:-Desconocido}"
    local session_type="${XDG_SESSION_TYPE:-Desconocido}"
    echo "✅ $desktop ($session_type)"

    echo -n "• Soporte de Virtualización Hardware: "
    if grep -qE '\b(vmx|svm)\b' /proc/cpuinfo; then
        local cpu_model
        cpu_model=$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2- | xargs || echo "CPU compatible")
        echo "✅ Detectado ($cpu_model)"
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
        local nested ept vpid
        nested=$(cat /sys/module/kvm_intel/parameters/nested 2>/dev/null || echo "?")
        ept=$(cat /sys/module/kvm_intel/parameters/ept 2>/dev/null || echo "?")
        vpid=$(cat /sys/module/kvm_intel/parameters/vpid 2>/dev/null || echo "?")
        echo "kvm_intel (nested=$nested, ept=$ept, vpid=$vpid)"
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
    elif command -v virsh >/dev/null 2>&1 && LANG=C virsh -c qemu:///system net-info default 2>/dev/null | grep -qE "^Active:[[:space:]]*yes"; then
        echo "✅ Activa (iniciada en libvirt)"
    elif [ -f /etc/libvirt/qemu/networks/autostart/default.xml ] || [ -f /etc/libvirt/qemu/networks/default.xml ]; then
        echo "ℹ️ Definida pero inactiva (se activará al iniciar los sockets de libvirt)"
    else
        echo "⚠️ No iniciada o pendiente de configuración inicial"
    fi

    echo -n "• Cortafuegos (Libvirt virbr0): "
    if command -v ufw >/dev/null 2>&1 && systemctl is-active --quiet ufw 2>/dev/null; then
        if [ "$EUID" -eq 0 ]; then
            if ufw status 2>/dev/null | grep -q "virbr0"; then
                echo "✅ UFW activo con reglas para virbr0"
            else
                echo "ℹ️ UFW activo (reglas virbr0 pendientes o gestionadas por DEFAULT_FORWARD_POLICY)"
            fi
        elif sudo -n true 2>/dev/null; then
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
    if [[ " $user_groups " == *" libvirt "* ]] \
        && [[ " $user_groups " == *" kvm "* ]] \
        && [[ " $user_groups " == *" render "* ]]; then
        echo "✅ libvirt, kvm, render"
    else
        echo "⚠️ Incompleto ($user_groups). Recomendados: libvirt, kvm, render."
    fi

    echo "• Interfaces gráficas de usuario:"
    echo -n "  - virt-manager (Avanzado): "
    has_pkg virt-manager && echo "✅ Instalado" || echo "❌ No instalado"
    echo -n "  - gnome-boxes (Minimalista): "
    has_pkg gnome-boxes && echo "✅ Instalado" || echo "ℹ️ No instalado (opcional)"

    echo -n "• Gestor de energía y recursos Omarchy: "
    local res_info=()
    systemctl is-active --quiet ananicy-cpp 2>/dev/null && res_info+=("ananicy-cpp: activo")
    systemctl is-active --quiet power-profiles-daemon 2>/dev/null && res_info+=("power-profiles-daemon: activo")
    echo "${res_info[*]:-Estándar}"

    echo -n "• Deduplicación de memoria KSM: "
    if [ -f /sys/kernel/mm/ksm/run ] && [ "$(cat /sys/kernel/mm/ksm/run 2>/dev/null)" = "1" ]; then
        local ksm_sleep
        ksm_sleep=$(cat /sys/kernel/mm/ksm/sleep_millisecs 2>/dev/null || echo "?")
        echo "✅ Activo (sleep_millisecs=$ksm_sleep)"
    else
        echo "ℹ️ Inactivo o desactivado"
    fi

    echo -n "• Herramientas de optimización y aceleración: "
    local tools=("virglrenderer" "virtiofsd" "osinfo-db" "spice-gtk" "usbredir" "swtpm" "guestfs-tools")
    local found_tools=()
    for t in "${tools[@]}"; do
        has_pkg "$t" && found_tools+=("$t")
    done
    echo "${found_tools[*]:-Ninguna instalada}"

    echo "================================================================="
}

# ---------------------------------------------------------------------------
# Pasos de instalación y configuración
# ---------------------------------------------------------------------------
install_packages() {
    log_info "Instalando QEMU, libvirt, virt-manager, gnome-boxes, virglrenderer, virtiofsd y herramientas auxiliares..."
    local pkgs=(
        qemu-desktop
        libvirt
        virt-manager
        virt-viewer
        gnome-boxes
        spice-gtk
        usbredir
        dnsmasq
        dmidecode
        openbsd-netcat
        iptables-nft
        nftables
        edk2-ovmf
        swtpm
        acl
        libosinfo
        osinfo-db
        osinfo-db-tools
        virglrenderer
        virtiofsd
    )

    run_root pacman -S --needed --noconfirm "${pkgs[@]}"

    # Herramientas opcionales de inspección/edición de discos VM
    if ! run_root pacman -S --needed --noconfirm guestfs-tools; then
        log_warn "No se pudo instalar 'guestfs-tools' (opcional)."
    fi
}

download_virtio_windows() {
    if [ "$WITH_WINDOWS" != true ]; then
        log_info "Omitiendo descarga de drivers Windows (las distribuciones Linux tienen VirtIO nativo en el kernel)."
        echo "💡 Si requieres Windows en el futuro, ejecuta: $0 --with-windows"
        return 0
    fi

    log_info "Opción --with-windows activada: preparando controladores VirtIO para Windows..."
    local dl_base virtio_dir iso_path tmp_iso
    dl_base=$(get_download_dir)
    virtio_dir="$dl_base/virtio-drivers"
    iso_path="$virtio_dir/virtio-win.iso"
    tmp_iso="${iso_path}.part"
    TEMP_FILES+=("$tmp_iso")

    run_as_user mkdir -p "$virtio_dir"
    if [ ! -s "$iso_path" ]; then
        echo "⬇️ Descargando la versión estable más reciente de virtio-win.iso..."
        if run_as_user curl -fL --retry 3 --retry-delay 2 --connect-timeout 15 --progress-bar -o "$tmp_iso" \
            "https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/stable-virtio/virtio-win.iso"; then
            run_as_user mv -f "$tmp_iso" "$iso_path"
            log_ok "ISO VirtIO descargada en $iso_path"
        else
            rm -f "$tmp_iso"
            log_warn "No se pudo descargar virtio-win.iso (comprueba la conexión a internet)."
        fi
    else
        log_ok "ISO de VirtIO ya presente en $iso_path"
    fi
}

configure_kvm_modules() {
    log_info "Configurando optimizaciones del procesador y virtualización anidada (Nested KVM)..."

    local cpu_vendor
    cpu_vendor=$(grep -m1 'vendor_id' /proc/cpuinfo | awk '{print $3}' || true)

    if [ "$cpu_vendor" = "AuthenticAMD" ]; then
        local amd_opts="nested=1 npt=1"
        if [ -e /sys/module/kvm_amd/parameters/avic ] || [ ! -d /sys/module/kvm_amd ]; then
            amd_opts="nested=1 avic=1 npt=1"
        fi
        echo "• Optimizando KVM para AMD Ryzen ($amd_opts)..."
        if write_root_file_if_changed /etc/modprobe.d/kvm_amd.conf 644 <<EOF
# Configuración KVM para procesadores AMD Ryzen / Zen
options kvm_amd ${amd_opts}
EOF
        then
            if run_root modprobe -r kvm_amd 2>/dev/null; then
                run_root modprobe kvm_amd 2>/dev/null || true
            else
                log_warn "kvm_amd está en uso; los nuevos parámetros se aplicarán tras reiniciar."
            fi
        fi
    elif [ "$cpu_vendor" = "GenuineIntel" ]; then
        echo "• Optimizando KVM para Intel Core (nested=1, ept=1, vpid=1, pml=1)..."
        if write_root_file_if_changed /etc/modprobe.d/kvm_intel.conf 644 <<EOF
# Configuración KVM para procesadores Intel Core / Xeon
options kvm_intel nested=1 ept=1 vpid=1 pml=1
EOF
        then
            if run_root modprobe -r kvm_intel 2>/dev/null; then
                run_root modprobe kvm_intel 2>/dev/null || true
            else
                log_warn "kvm_intel está en uso; los nuevos parámetros se aplicarán tras reiniciar."
            fi
        fi
    fi

    log_info "Habilitando aceleración en el kernel (vhost_net, vhost_vsock, tun)..."
    write_root_file_if_changed /etc/modules-load.d/kvm-vhost.conf 644 <<EOF || true
vhost_net
vhost_vsock
tun
EOF
    run_root modprobe vhost_net 2>/dev/null || true
    run_root modprobe vhost_vsock 2>/dev/null || true
    run_root modprobe tun 2>/dev/null || true
}

configure_libvirt_configs() {
    log_info "Configurando /etc/libvirt/qemu.conf para integración de sesión..."
    if [ -f /etc/libvirt/qemu.conf ]; then
        if set_libvirt_kv /etc/libvirt/qemu.conf "user" "\"$TARGET_USER\""; then
            QEMU_CONF_CHANGED=true
        fi
        if set_libvirt_kv /etc/libvirt/qemu.conf "group" "\"kvm\""; then
            QEMU_CONF_CHANGED=true
        fi
        if set_libvirt_kv /etc/libvirt/qemu.conf "dynamic_ownership" "1"; then
            QEMU_CONF_CHANGED=true
        fi
    fi
}

configure_firewall() {
    log_info "Configurando backend de firewall e integración de red en libvirt..."

    if command -v ufw >/dev/null 2>&1 && (systemctl is-active --quiet ufw 2>/dev/null || systemctl is-enabled --quiet ufw 2>/dev/null); then
        if [ -f /etc/libvirt/network.conf ]; then
            echo "• UFW nativo de Omarchy detectado: configurando firewall_backend = \"nftables\"..."
            if set_libvirt_kv /etc/libvirt/network.conf "firewall_backend" "\"nftables\""; then
                NETWORK_CONF_CHANGED=true
            fi
        fi
        local ufw_reload_needed=false
        if [ -f /etc/default/ufw ] && ! grep -q '^DEFAULT_FORWARD_POLICY="ACCEPT"' /etc/default/ufw; then
            run_root sed -i 's/^DEFAULT_FORWARD_POLICY=.*/DEFAULT_FORWARD_POLICY="ACCEPT"/' /etc/default/ufw 2>/dev/null || true
            ufw_reload_needed=true
        fi
        if systemctl is-active --quiet ufw 2>/dev/null; then
            local ufw_status
            ufw_status=$(run_root ufw status 2>/dev/null || true)
            if ! grep -q "virbr0" <<< "$ufw_status"; then
                run_root ufw allow in on virbr0 comment "Libvirt virbr0 in" >/dev/null 2>&1 || true
                run_root ufw allow out on virbr0 comment "Libvirt virbr0 out" >/dev/null 2>&1 || true
                run_root ufw route allow in on virbr0 comment "Libvirt virbr0 route in" >/dev/null 2>&1 || true
                run_root ufw route allow out on virbr0 comment "Libvirt virbr0 route out" >/dev/null 2>&1 || true
                ufw_reload_needed=true
            fi
            if [ "$ufw_reload_needed" = true ]; then
                run_root ufw reload >/dev/null 2>&1 || true
                log_ok "Reglas para puente virbr0 y reenvío aplicadas en UFW."
            else
                log_ok "UFW ya está correctamente configurado para Libvirt (virbr0)."
            fi
        fi
    elif command -v firewall-cmd >/dev/null 2>&1 && (systemctl is-active --quiet firewalld 2>/dev/null || systemctl is-enabled --quiet firewalld 2>/dev/null); then
        if [ -f /etc/libvirt/network.conf ]; then
            echo "• Firewalld detectado: configurando firewall_backend = \"iptables\" (iptables-nft)..."
            if set_libvirt_kv /etc/libvirt/network.conf "firewall_backend" "\"iptables\""; then
                NETWORK_CONF_CHANGED=true
            fi
        fi
        if systemctl is-active --quiet firewalld 2>/dev/null; then
            # Libvirt gestiona la zona 'libvirt' automáticamente; añadimos forward si falta.
            if firewall-cmd --get-zones 2>/dev/null | grep -qw "libvirt"; then
                run_root firewall-cmd --permanent --zone=libvirt --add-interface=virbr0 2>/dev/null || true
                run_root firewall-cmd --permanent --zone=libvirt --add-forward 2>/dev/null || true
                run_root firewall-cmd --reload 2>/dev/null || true
                log_ok "Zona 'libvirt' verificada en Firewalld (sin exponer masquerade en zonas públicas)."
            else
                log_warn "La zona 'libvirt' aún no está disponible en Firewalld (se cargará al iniciar virtnetworkd)."
            fi
        fi
    else
        if [ -f /etc/libvirt/network.conf ]; then
            echo "• Sin cortafuegos activo: manteniendo firewall_backend = \"nftables\"..."
            if set_libvirt_kv /etc/libvirt/network.conf "firewall_backend" "\"nftables\""; then
                NETWORK_CONF_CHANGED=true
            fi
        fi
    fi
}

configure_polkit() {
    log_info "Configurando regla Polkit para gestión sin contraseña en Hyprland..."
    if write_root_file_if_changed /etc/polkit-1/rules.d/50-libvirt.rules 644 <<EOF
/* Permitir a usuarios en el grupo libvirt gestionar la virtualización sin pedir contraseña en Hyprland */
polkit.addRule(function(action, subject) {
    if (action.id.indexOf("org.libvirt") === 0 && subject.isInGroup("libvirt")) {
        return polkit.Result.YES;
    }
});
EOF
    then
        log_ok "Regla Polkit /etc/polkit-1/rules.d/50-libvirt.rules configurada."
    else
        log_ok "Regla Polkit ya configurada."
    fi
}

configure_libvirt_daemons() {
    log_info "Configurando daemons modulares de Libvirt (Systemd Socket Activation)..."
    run_root systemctl stop libvirtd.service libvirtd.socket libvirtd-ro.socket libvirtd-admin.socket 2>/dev/null || true
    run_root systemctl disable libvirtd.service libvirtd.socket libvirtd-ro.socket libvirtd-admin.socket 2>/dev/null || true

    run_root systemctl enable --now \
        virtqemud.socket \
        virtnetworkd.socket \
        virtstoraged.socket \
        virtnodedevd.socket \
        virtnwfilterd.socket \
        virtsecretd.socket \
        virtproxyd.socket 2>/dev/null || true

    if [ "$QEMU_CONF_CHANGED" = true ]; then
        run_root systemctl try-restart virtqemud.service 2>/dev/null || true
    fi
    if [ "$NETWORK_CONF_CHANGED" = true ]; then
        run_root systemctl try-restart virtnetworkd.service 2>/dev/null || true
    fi
}

configure_network_and_storage() {
    log_info "Asegurando red virtual NAT por defecto (virbr0)..."
    if ! run_root virsh net-info default >/dev/null 2>&1; then
        if [ -f /etc/libvirt/qemu/networks/default.xml ]; then
            run_root virsh net-define /etc/libvirt/qemu/networks/default.xml 2>/dev/null || true
        fi
    fi

    local default_active=false
    if LANG=C run_root virsh net-info default 2>/dev/null | grep -qE "^Active:[[:space:]]*yes"; then
        default_active=true
    fi

    if [ "$default_active" = false ]; then
        run_root virsh net-start default 2>/dev/null || true
    elif [ "$NETWORK_CONF_CHANGED" = true ]; then
        log_warn "firewall_backend cambió en network.conf; reiniciando la red 'default' para aplicarlo..."
        run_root virsh net-destroy default 2>/dev/null || true
        run_root virsh net-start default 2>/dev/null || true
    else
        log_ok "Red virtual 'default' ya está activa (no se interrumpen VMs en ejecución)."
    fi
    run_root virsh net-autostart default 2>/dev/null || true

    log_info "Configurando directorio de imágenes (/var/lib/libvirt/images)..."
    run_root mkdir -p /var/lib/libvirt/images

    local fs_type
    fs_type=$(stat -f -c %T /var/lib/libvirt/images 2>/dev/null || true)
    if [ "$fs_type" = "btrfs" ]; then
        if ! lsattr -d /var/lib/libvirt/images 2>/dev/null | awk '{print $1}' | grep -q 'C'; then
            echo "  ⚡ Btrfs detectado en /var/lib/libvirt/images: desactivando Copy-on-Write (+C)..."
            run_root chattr +C /var/lib/libvirt/images 2>/dev/null || true
        fi
    fi

    log_info "Asegurando storage pool por defecto..."
    if ! run_root virsh pool-info default >/dev/null 2>&1; then
        run_root virsh pool-define-as --name default --type dir --target /var/lib/libvirt/images 2>/dev/null || true
        run_root virsh pool-build default 2>/dev/null || true
    fi
    if ! LANG=C run_root virsh pool-info default 2>/dev/null | grep -qE "^State:[[:space:]]*running"; then
        run_root virsh pool-start default 2>/dev/null || true
    fi
    run_root virsh pool-autostart default 2>/dev/null || true
}

configure_ethernet_bridge() {
    [ "$SKIP_BRIDGE" = true ] && return 0

    log_info "Comprobando interfaz de red principal para conectividad de VMs..."
    local phys_iface
    phys_iface=$(ip -o route show default 2>/dev/null | awk '{print $5; exit}' || true)
    [ -z "$phys_iface" ] && return 0

    if [ "$phys_iface" = "br0" ]; then
        log_ok "La interfaz principal ya es el bridge br0."
    elif is_wireless_iface "$phys_iface"; then
        echo "• Interfaz activa inalámbrica detectada: '$phys_iface'."
        echo "🛡️ Por restricciones del estándar 802.11 (Wi-Fi), no se crea un bridge directo para evitar desconexiones."
        log_ok "La red NAT por defecto ('default' con virbr0 y vhost_net) ofrece máximo rendimiento y acceso transparente."
        return 0
    elif ! is_physical_iface "$phys_iface"; then
        echo "• Interfaz por defecto no física detectada: '$phys_iface' (ej. VPN/túnel)."
        log_ok "Se omite creación automática de bridge; se mantiene la red NAT 'default'."
        return 0
    else
        echo "• Interfaz activa cableada detectada: '$phys_iface'."
        if ! command -v nmcli >/dev/null 2>&1; then
            log_warn "NetworkManager (nmcli) no disponible; se omite creación automática de bridge."
            return 0
        fi

        if ! nmcli con show br0 >/dev/null 2>&1; then
            local existing_con
            existing_con=$(nmcli -t -f NAME,DEVICE con show --active 2>/dev/null | awk -F: -v dev="$phys_iface" '$2==dev {print $1; exit}' || true)

            echo "Creando bridge br0 (STP desactivado) sobre interfaz Ethernet $phys_iface..."
            run_root nmcli con add type bridge ifname br0 con-name br0 bridge.stp no 2>/dev/null || true
            run_root nmcli con add type bridge-slave ifname "$phys_iface" con-name br0-port master br0 2>/dev/null || true
            run_root nmcli con modify br0 ipv4.method auto 2>/dev/null || true

            if [ -n "$existing_con" ] && [ "$existing_con" != "br0-port" ]; then
                run_root nmcli con modify "$existing_con" connection.autoconnect no 2>/dev/null || true
            fi
            run_root nmcli con up br0 2>/dev/null || true
        else
            log_ok "El bridge br0 ya existe en NetworkManager."
        fi
    fi

    if ! run_root virsh net-info host-bridge >/dev/null 2>&1 && ip link show br0 >/dev/null 2>&1; then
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
        run_root virsh net-define "$bridge_xml" 2>/dev/null || true
        run_root virsh net-start host-bridge 2>/dev/null || true
        run_root virsh net-autostart host-bridge 2>/dev/null || true
        log_ok "Bridge br0 registrado en libvirt como 'host-bridge'."
    fi
}

configure_ksm() {
    if [ "$SKIP_KSM" = true ]; then
        log_info "Opción --no-ksm activada: omitiendo configuración de deduplicación de memoria KSM."
        return 0
    fi

    log_info "Configurando deduplicación de memoria RAM (KSM) optimizada para portátiles..."
    local ksm_conf
    ksm_conf=$(cat <<'EOF'
# Deduplicación de páginas de memoria RAM compartidas entre VMs KVM
w /sys/kernel/mm/ksm/run - - - - 1
w /sys/kernel/mm/ksm/sleep_millisecs - - - - 500
w /sys/kernel/mm/ksm/pages_to_scan - - - - 100
EOF
    )
    if [ -e /sys/kernel/mm/ksm/use_zero_pages ]; then
        ksm_conf+=$'\n'"w /sys/kernel/mm/ksm/use_zero_pages - - - - 1"
    fi

    write_root_file_if_changed /etc/tmpfiles.d/ksm.conf 644 <<< "$ksm_conf" || true

    if command -v systemd-tmpfiles >/dev/null 2>&1; then
        run_root systemd-tmpfiles --create /etc/tmpfiles.d/ksm.conf 2>/dev/null || true
    elif [ -d /sys/kernel/mm/ksm ]; then
        echo 1 | run_root tee /sys/kernel/mm/ksm/run >/dev/null 2>&1 || true
        echo 500 | run_root tee /sys/kernel/mm/ksm/sleep_millisecs >/dev/null 2>&1 || true
        echo 100 | run_root tee /sys/kernel/mm/ksm/pages_to_scan >/dev/null 2>&1 || true
        [ -e /sys/kernel/mm/ksm/use_zero_pages ] && echo 1 | run_root tee /sys/kernel/mm/ksm/use_zero_pages >/dev/null 2>&1 || true
    fi
    log_ok "KSM habilitado (sleep_millisecs=500). Preservados power-profiles-daemon y ananicy-cpp."
}

configure_user_permissions() {
    log_info "Configurando grupos de usuario (libvirt, kvm, render) para $TARGET_USER..."
    if getent group render >/dev/null 2>&1; then
        run_root usermod -aG libvirt,kvm,render "$TARGET_USER"
    else
        run_root usermod -aG libvirt,kvm "$TARGET_USER"
    fi

    log_info "Verificando permisos ACL en /var/lib/libvirt/images..."
    if ! getfacl -p /var/lib/libvirt/images 2>/dev/null | grep -qE "^user:${TARGET_USER}:rw[xX]"; then
        run_root setfacl -R -m "u:${TARGET_USER}:rwX" /var/lib/libvirt/images 2>/dev/null || true
        run_root setfacl -d -m "u:${TARGET_USER}:rwX" /var/lib/libvirt/images 2>/dev/null || true
    fi
}

configure_user_env() {
    log_info "Configurando LIBVIRT_DEFAULT_URI para el usuario $TARGET_USER ($TARGET_HOME)..."

    # 1. Sesión de escritorio Hyprland / systemd --user (environment.d)
    write_user_file_if_changed "$TARGET_HOME/.config/environment.d/10-libvirt.conf" 644 <<'EOF' || true
LIBVIRT_DEFAULT_URI=qemu:///system
EOF

    # 2. Zsh modular (~/.zshrc.d) solo si existe o se usa zsh
    if [ -d "$TARGET_HOME/.zshrc.d" ] || [ -f "$TARGET_HOME/.zshrc" ] || command -v zsh >/dev/null 2>&1; then
        write_user_file_if_changed "$TARGET_HOME/.zshrc.d/virtualization.zsh" 644 <<'EOF' || true
# Configuración KVM/QEMU conectando al modo de sistema por defecto
export LIBVIRT_DEFAULT_URI="qemu:///system"
EOF
    fi

    # 3. Bash modular (~/.bashrc.d) y fallback en ~/.bashrc si no existe carga modular
    write_user_file_if_changed "$TARGET_HOME/.bashrc.d/virtualization.sh" 644 <<'EOF' || true
# Configuración KVM/QEMU conectando al modo de sistema por defecto
export LIBVIRT_DEFAULT_URI="qemu:///system"
EOF

    if [ -f "$TARGET_HOME/.bashrc" ] \
        && ! grep -q "bashrc\.d" "$TARGET_HOME/.bashrc" 2>/dev/null \
        && ! grep -q "LIBVIRT_DEFAULT_URI" "$TARGET_HOME/.bashrc" 2>/dev/null; then
        {
            echo ''
            echo '# Configuración KVM/QEMU conectando al modo de sistema por defecto'
            echo "export LIBVIRT_DEFAULT_URI='qemu:///system'"
        } | run_as_user tee -a "$TARGET_HOME/.bashrc" >/dev/null
    fi

    run_as_user dbus-update-activation-environment --systemd LIBVIRT_DEFAULT_URI=qemu:///system 2>/dev/null || true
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
    echo "     - Añadir Hardware -> Sistema de archivos -> Modo de acceso: 'virtiofs'"
    echo "       (requiere memoria compartida memfd en la sección Memoria)."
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
            --no-ksm)
                SKIP_KSM=true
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
    if [ -n "$SUDO" ]; then
        sudo -v
    fi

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
