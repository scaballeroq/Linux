#!/usr/bin/env bash
# ==============================================================================
# virtualization.sh - Aprovisionamiento y Optimización KVM/QEMU para CachyOS
# ==============================================================================
# Hardware:  HP ProBook 455 G10
# CPU:       AMD Ryzen 7 7730U (8 núcleos / 16 hilos, Zen 3 / Barcelo-R, SVM + AVIC + VGIF)
# GPU:       AMD Radeon Graphics (Vega 8 / Barcelo, Mesa RADV, VirGL 3D /dev/dri/renderD128)
# RAM:       32 GB DDR4 3200 MHz + ZRAM Swap (zstd) + KSM Dinámico (0% CPU sin VMs)
# NVMe:      512 GB SSD NVMe Kioxia KBG50ZNV512G (Btrfs Subvolume NoCoW aislado de Snapper)
# Entorno:   CachyOS Linux (x86-64-v3, Kernel 7.x) + GNOME Shell (Wayland / Mutter)
# Red:       Firewalld exclusivo (zona 'libvirt' + NAT masquerade) + vhost_net / vhost_vsock
# ==============================================================================

set -euo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

# ------------------------------------------------------------------------------
# 1. CONSTANTES Y FORMATO VISUAL (ANSI)
# ------------------------------------------------------------------------------
BOLD=$'\033[1m'
GREEN=$'\033[0;32m'
BLUE=$'\033[0;34m'
YELLOW=$'\033[1;33m'
RED=$'\033[0;31m'
CYAN=$'\033[0;36m'
MAGENTA=$'\033[0;35m'
NC=$'\033[0m'

log_info()    { echo -e "${CYAN}ℹ️  $1${NC}"; }
log_ok()      { echo -e "${GREEN}✅ $1${NC}"; }
log_warn()    { echo -e "${YELLOW}⚠️  $1${NC}"; }
log_err()     { echo -e "${RED}❌ $1${NC}" >&2; }
log_section() {
    echo ""
    echo -e "${BOLD}${BLUE}=== $1 ===${NC}"
}

# ------------------------------------------------------------------------------
# 2. PRIVILEGIOS Y CONTEXTO DE USUARIO REAL (D-Bus / GNOME Wayland Aware)
# ------------------------------------------------------------------------------
if [[ $EUID -ne 0 ]]; then
    if command -v sudo &>/dev/null; then
        SUDO="sudo"
    else
        SUDO=""
    fi
else
    SUDO=""
fi

if [[ -n "${SUDO_USER:-}" && "$SUDO_USER" != "root" ]]; then
    REAL_USER="$SUDO_USER"
    USER_HOME=$(getent passwd "$SUDO_USER" 2>/dev/null | cut -d: -f6 || true)
else
    REAL_USER="${USER:-$(id -un)}"
    USER_HOME=$(getent passwd "$REAL_USER" 2>/dev/null | cut -d: -f6 || true)
fi
[[ -z "${USER_HOME:-}" ]] && USER_HOME="${HOME:-/home/$REAL_USER}"
REAL_UID=$(id -u "$REAL_USER" 2>/dev/null || echo "1000")

require_privilege() {
    if [[ $EUID -ne 0 && -z "$SUDO" ]]; then
        log_err "Se requieren privilegios de superusuario (root o sudo) para aplicar cambios."
        exit 1
    fi
}

run_as_user() {
    local runtime_dir="${XDG_RUNTIME_DIR:-/run/user/$REAL_UID}"
    local dbus_addr="${DBUS_SESSION_BUS_ADDRESS:-unix:path=$runtime_dir/bus}"
    if [[ $EUID -eq 0 && "$REAL_USER" != "root" ]]; then
        sudo -u "$REAL_USER" env \
            HOME="$USER_HOME" \
            USER="$REAL_USER" \
            XDG_RUNTIME_DIR="$runtime_dir" \
            DBUS_SESSION_BUS_ADDRESS="$dbus_addr" \
            "$@"
    else
        "$@"
    fi
}

has_systemd() {
    [[ -d /run/systemd/system ]]
}

is_pkg_installed() {
    pacman -Q "$1" &>/dev/null || pacman -T "$1" &>/dev/null
}

# Comprueba si una ruta es la raíz de un subvolumen Btrfs independiente (inodo 256)
is_btrfs_subvolume() {
    local path="$1"
    [[ -d "$path" ]] || return 1
    local fstype ino
    fstype=$(stat -f -c %T "$path" 2>/dev/null || true)
    [[ "$fstype" == "btrfs" ]] || return 1
    ino=$(stat -c %i "$path" 2>/dev/null || echo "0")
    [[ "$ino" == "256" ]]
}

# Actualiza un bloque delimitado de forma idempotente sin corromper comentarios originales
update_managed_block() {
    local file="$1"
    local content="$2"
    local begin_mark="# >>> CACHYOS-WORKSTATION-KVM BEGIN >>>"
    local end_mark="# <<< CACHYOS-WORKSTATION-KVM END <<<"
    local tmp_file
    tmp_file=$(mktemp)

    if [[ -f "$file" ]]; then
        awk -v b="$begin_mark" -v e="$end_mark" '
            $0 == b { skip=1; next }
            $0 == e { skip=0; next }
            !skip { print }
        ' "$file" > "$tmp_file"
    fi

    {
        echo ""
        echo "$begin_mark"
        echo "$content"
        echo "$end_mark"
    } >> "$tmp_file"

    $SUDO install -m 0644 "$tmp_file" "$file"
    rm -f "$tmp_file"
}

# ------------------------------------------------------------------------------
# 3. OPCIONES Y PARÁMETROS CLI
# ------------------------------------------------------------------------------
STATUS_ONLY=false
NO_INSTALL=false
WITH_WINDOWS=false
WITH_COCKPIT=false
WITH_BRIDGE=false

LIBVIRT_MODULAR_SOCKETS=(
    "virtqemud.socket"
    "virtlogd.socket"
    "virtlockd.socket"
    "virtnetworkd.socket"
    "virtstoraged.socket"
    "virtnodedevd.socket"
    "virtnwfilterd.socket"
    "virtsecretd.socket"
    "virtproxyd.socket"
)

show_help() {
    cat <<EOF
${BOLD}🚀 Aprovisionamiento y Optimización KVM/QEMU - CachyOS Workstation (GNOME Wayland)${NC}
Hardware objetivo: HP ProBook 455 G10 (AMD Ryzen 7 7730U 8C/16T | Radeon Vega 8 | 32 GB RAM | NVMe Btrfs)

${BOLD}Uso:${NC}
  $0 [OPCIONES]

${BOLD}Opciones:${NC}
  (sin argumentos)      Instala la pila KVM/QEMU y aplica todas las optimizaciones para este equipo.
  -s, --status, --check Diagnóstico completo de solo lectura (sin sudo) de KVM, AVIC, Btrfs, sockets y red.
  --no-install          Aplica las optimizaciones de kernel, Btrfs, Libvirt, Polkit y GNOME sin Pacman.
  --with-windows        Descarga la ISO oficial de controladores VirtIO para invitados Windows.
  --with-cockpit        Instala también cockpit-machines para administración web desde Cockpit (:9090).
  --with-bridge         Crea un bridge L2 (br0) si hay interfaz Ethernet activa (protege Wi-Fi 802.11).
  -h, --help            Muestra esta ayuda detallada.

${BOLD}Optimizaciones específicas aplicadas para HP ProBook 455 G10:${NC}
  • ${CYAN}CPU AMD Zen 3 (7730U):${NC}  kvm_amd con nested=1, avic=1 (menor latencia IRQ), npt=1 y vgif=1.
  • ${CYAN}GPU Radeon Vega 8:${NC}      Aceleración 3D VirGL/OpenGL vía /dev/dri/renderD128 (grupos render, kvm, input).
  • ${CYAN}NVMe Btrfs + Snapper:${NC}   /var/lib/libvirt/images como subvolumen Btrfs anidado + NoCoW (+C),
                            aislando los discos VM de los snapshots de Snapper en /@ y maximizando IOPS.
  • ${CYAN}GNOME Boxes Btrfs:${NC}      Preconfigura ~/.local/share/gnome-boxes/images con NoCoW (+C) y filtro Tracker 3.
  • ${CYAN}KSM Dinámico Portátil:${NC}  Hook en /etc/libvirt/hooks/qemu.d/ que activa KSM (smart_scan + zero_pages)
                            solo cuando hay VMs encendidas y deja 0% consumo CPU/batería en reposo.
  • ${CYAN}Libvirt 12+ Modular:${NC}    Activación bajo demanda por sockets systemd (incluidos virtlogd y virtlockd).
  • ${CYAN}Red y Firewalld:${NC}        vhost_net + vhost_vsock, zona 'libvirt' (virbr0) y NAT masquerade automático.
  • ${CYAN}GNOME Wayland UX:${NC}       Regla Polkit sin contraseñas, LIBVIRT_DEFAULT_URI y ajustes dconf de virt-manager.
EOF
}

# ------------------------------------------------------------------------------
# 4. DIAGNÓSTICO INTEGRAL DE SOLO LECTURA (--status, CERO SUDO)
# ------------------------------------------------------------------------------
check_status() {
    echo -e "${BOLD}${MAGENTA}======================================================================${NC}"
    echo -e "${BOLD}🔍 DIAGNÓSTICO KVM/QEMU - CACHYOS WORKSTATION (HP ProBook 455 G10)${NC}"
    echo -e "${BOLD}${MAGENTA}======================================================================${NC}"

    # 1. Host, CPU y Parámetros KVM
    local desktop="${XDG_CURRENT_DESKTOP:-Desconocido}"
    local session_type="${XDG_SESSION_TYPE:-Desconocido}"
    local cpu_model cpu_threads
    cpu_model=$(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2 | xargs || echo "Desconocido")
    cpu_threads=$(nproc 2>/dev/null || echo "16")

    echo -e "${BOLD}🖥️  Hardware Host y Aceleración CPU/GPU:${NC}"
    echo -e "  • Entorno Gráfico:             ${GREEN}✅ ${desktop} (${session_type})${NC}"
    if grep -Eq '(svm|vmx)' /proc/cpuinfo 2>/dev/null; then
        echo -e "  • Procesador y Virtualización: ${GREEN}✅ ${cpu_model} (${cpu_threads} hilos)${NC}"
    else
        echo -e "  • Procesador y Virtualización: ${RED}❌ SVM/VT-x no detectado en /proc/cpuinfo (revisar UEFI)${NC}"
    fi

    if [[ -d /sys/module/kvm_amd/parameters ]]; then
        local p_nested p_avic p_npt p_vgif
        p_nested=$(cat /sys/module/kvm_amd/parameters/nested 2>/dev/null || echo "?")
        p_avic=$(cat /sys/module/kvm_amd/parameters/avic 2>/dev/null || echo "?")
        p_npt=$(cat /sys/module/kvm_amd/parameters/npt 2>/dev/null || echo "?")
        p_vgif=$(cat /sys/module/kvm_amd/parameters/vgif 2>/dev/null || echo "?")
        if [[ "$p_avic" == "Y" || "$p_avic" == "1" ]]; then
            echo -e "  • Parámetros kvm_amd (Zen 3):  ${GREEN}✅ nested=${p_nested} avic=${p_avic} npt=${p_npt} vgif=${p_vgif}${NC}"
        else
            echo -e "  • Parámetros kvm_amd (Zen 3):  ${YELLOW}⚠️ nested=${p_nested} avic=${p_avic} npt=${p_npt} vgif=${p_vgif} (AVIC pendiente)${NC}"
        fi
    elif [[ -d /sys/module/kvm_intel/parameters ]]; then
        local p_inested p_ept
        p_inested=$(cat /sys/module/kvm_intel/parameters/nested 2>/dev/null || echo "?")
        p_ept=$(cat /sys/module/kvm_intel/parameters/ept 2>/dev/null || echo "?")
        echo -e "  • Parámetros kvm_intel:        ${GREEN}✅ nested=${p_inested} ept=${p_ept}${NC}"
    fi

    if [[ -e /dev/kvm ]]; then
        if [[ -r /dev/kvm && -w /dev/kvm ]]; then
            echo -e "  • Dispositivo /dev/kvm:        ${GREEN}✅ Accesible con lectura/escritura directa${NC}"
        else
            echo -e "  • Dispositivo /dev/kvm:        ${YELLOW}⚠️ Presente pero sin permisos R/W para la sesión actual${NC}"
        fi
    else
        echo -e "  • Dispositivo /dev/kvm:        ${RED}❌ No disponible${NC}"
    fi

    if [[ -e /dev/dri/renderD128 ]]; then
        if [[ -r /dev/dri/renderD128 && -w /dev/dri/renderD128 ]]; then
            echo -e "  • Nodo GPU 3D VirGL (Vega 8):  ${GREEN}✅ /dev/dri/renderD128 accesible (Mesa RADV / VirGL)${NC}"
        else
            echo -e "  • Nodo GPU 3D VirGL (Vega 8):  ${YELLOW}⚠️ /dev/dri/renderD128 requiere grupo 'render'${NC}"
        fi
    else
        echo -e "  • Nodo GPU 3D VirGL:           ${YELLOW}⚠️ /dev/dri/renderD128 no detectado${NC}"
    fi

    local kmods=("vhost_net" "vhost_vsock" "tun")
    local loaded_mods=()
    for mod in "${kmods[@]}"; do
        if [[ -d "/sys/module/$mod" ]] || lsmod 2>/dev/null | grep -q "^${mod} "; then
            loaded_mods+=("$mod")
        fi
    done
    if [[ ${#loaded_mods[@]} -eq ${#kmods[@]} ]]; then
        echo -e "  • Módulos Kernel VirtIO Red:   ${GREEN}✅ ${loaded_mods[*]}${NC}"
    else
        echo -e "  • Módulos Kernel VirtIO Red:   ${YELLOW}⚠️ Cargados: ${loaded_mods[*]:-ninguno} (esperados: ${kmods[*]})${NC}"
    fi

    # 2. Almacenamiento Btrfs, Subvolúmenes y NoCoW
    echo ""
    echo -e "${BOLD}💾 Almacenamiento NVMe Btrfs y Aislamiento Snapper:${NC}"
    local img_dir="/var/lib/libvirt/images"
    if [[ -d "$img_dir" ]]; then
        local fs_type nocow_state subvol_state
        fs_type=$(stat -f -c %T "$img_dir" 2>/dev/null || echo "desconocido")
        if [[ "$fs_type" == "btrfs" ]]; then
            if lsattr -d "$img_dir" 2>/dev/null | awk '{print $1}' | grep -q 'C'; then
                nocow_state="${GREEN}NoCoW (+C)${NC}"
            else
                nocow_state="${YELLOW}CoW activo (falta chattr +C)${NC}"
            fi
            if is_btrfs_subvolume "$img_dir"; then
                subvol_state="${GREEN}Subvolumen Btrfs aislado de Snapper${NC}"
            else
                subvol_state="${YELLOW}Directorio estándar en /@ (incluido en snapshots)${NC}"
            fi
            echo -e "  • Pool sistema ($img_dir): ${nocow_state} | ${subvol_state}"
        else
            echo -e "  • Pool sistema ($img_dir): ${GREEN}✅ Presente (${fs_type})${NC}"
        fi
    else
        echo -e "  • Pool sistema ($img_dir): ${YELLOW}ℹ️ Pendiente de creación${NC}"
    fi

    local boxes_dir="$USER_HOME/.local/share/gnome-boxes/images"
    if [[ -d "$boxes_dir" ]]; then
        local boxes_fs
        boxes_fs=$(stat -f -c %T "$boxes_dir" 2>/dev/null || echo "desconocido")
        if [[ "$boxes_fs" == "btrfs" ]] && lsattr -d "$boxes_dir" 2>/dev/null | awk '{print $1}' | grep -q 'C'; then
            echo -e "  • Pool GNOME Boxes (~/.local): ${GREEN}✅ Btrfs NoCoW (+C activo)${NC}"
        else
            echo -e "  • Pool GNOME Boxes (~/.local): ${YELLOW}⚠️ Presente (${boxes_fs}, sin atributo +C)${NC}"
        fi
    else
        echo -e "  • Pool GNOME Boxes (~/.local): ${CYAN}ℹ️ Se preconfigurará con NoCoW (+C) al ejecutar el script${NC}"
    fi

    # 3. Sockets Modulares Libvirt 12+
    echo ""
    echo -e "${BOLD}🔌 Daemons Modulares de Libvirt (Systemd Socket Activation):${NC}"
    if has_systemd; then
        if systemctl is-active --quiet libvirtd.service 2>/dev/null || systemctl is-enabled --quiet libvirtd.service 2>/dev/null; then
            echo -e "  • Conflicto monolítico:        ${RED}❌ libvirtd.service activo/habilitado (debe desactivarse)${NC}"
        fi
        local active_sockets=0
        for s in "${LIBVIRT_MODULAR_SOCKETS[@]}"; do
            local st
            st=$(systemctl is-active "$s" 2>/dev/null || true)
            if [[ "$st" == "active" || "$st" == "listening" ]]; then
                active_sockets=$((active_sockets + 1))
                echo -e "  • $(printf '%-26s' "$s") ${GREEN}✅ activo${NC}"
            else
                echo -e "  • $(printf '%-26s' "$s") ${YELLOW}⚪ ${st:-inactivo}${NC}"
            fi
        done
    else
        echo -e "  • Systemd Bus:                 ${YELLOW}ℹ️ Sesión actual sin PID 1 systemd (modo contenedor/sandbox)${NC}"
    fi

    # 4. Red Virtual y Cortafuegos Firewalld
    echo ""
    echo -e "${BOLD}🌐 Red Virtual NAT y Cortafuegos (Firewalld):${NC}"
    if ip link show virbr0 &>/dev/null; then
        local virbr_ip
        virbr_ip=$(ip -4 -br addr show virbr0 2>/dev/null | awk '{print $3}' || echo "192.168.122.1/24")
        echo -e "  • Red virtual 'default':       ${GREEN}✅ Activa (virbr0 -> ${virbr_ip})${NC}"
    elif has_systemd && command -v virsh &>/dev/null && LC_ALL=C virsh -c qemu:///system net-info default 2>/dev/null | grep -Eq "^Active:[[:space:]]+yes"; then
        echo -e "  • Red virtual 'default':       ${GREEN}✅ Activa en Libvirt${NC}"
    elif [[ -f /etc/libvirt/qemu/networks/default.xml ]]; then
        echo -e "  • Red virtual 'default':       ${YELLOW}ℹ️ Definida pero inactiva${NC}"
    else
        echo -e "  • Red virtual 'default':       ${YELLOW}⚠️ Pendiente de inicialización${NC}"
    fi

    if has_systemd && command -v firewall-cmd &>/dev/null && systemctl is-active --quiet firewalld 2>/dev/null; then
        local def_zone libvirt_zone_state masq_state
        def_zone=$(firewall-cmd --get-default-zone 2>/dev/null || echo "home")
        if firewall-cmd --get-zones 2>/dev/null | grep -qw "libvirt"; then
            libvirt_zone_state="${GREEN}✅ Zona 'libvirt' activa${NC}"
        else
            libvirt_zone_state="${YELLOW}⚠️ Zona 'libvirt' no cargada${NC}"
        fi
        if firewall-cmd --zone="$def_zone" --query-masquerade &>/dev/null; then
            masq_state="${GREEN}masquerade activo en '${def_zone}'${NC}"
        else
            masq_state="${YELLOW}masquerade inactivo en '${def_zone}'${NC}"
        fi
        echo -e "  • Firewalld:                   ${libvirt_zone_state} (${masq_state})"
    else
        echo -e "  • Firewalld:                   ${YELLOW}ℹ️ No activo o no accesible en este entorno${NC}"
    fi

    # 5. Memoria KSM Dinámico, Energía y Permisos GNOME
    echo ""
    echo -e "${BOLD}⚡ Memoria, Energía Portátil y Permisos GNOME ($REAL_USER):${NC}"
    local ksm_run ksm_shared ksm_hook
    ksm_run=$(cat /sys/kernel/mm/ksm/run 2>/dev/null || echo "0")
    ksm_shared=$(cat /sys/kernel/mm/ksm/pages_sharing 2>/dev/null || echo "0")
    if [[ -x /etc/libvirt/hooks/qemu.d/10-cachyos-ksm.sh ]]; then
        ksm_hook="Hook dinámico instalado (0% CPU sin VMs)"
    else
        ksm_hook="Sin hook dinámico"
    fi
    if [[ "$ksm_run" == "1" ]]; then
        echo -e "  • Deduplicación RAM (KSM):     ${GREEN}✅ Activo (${ksm_shared} páginas compartidas | ${ksm_hook})${NC}"
    else
        echo -e "  • Deduplicación RAM (KSM):     ${CYAN}ℹ️ En reposo ahorro batería (${ksm_hook})${NC}"
    fi

    local res_info=()
    if has_systemd; then
        systemctl is-active --quiet ananicy-cpp 2>/dev/null && res_info+=("ananicy-cpp")
        systemctl is-active --quiet power-profiles-daemon 2>/dev/null && res_info+=("power-profiles-daemon")
        systemctl is-active --quiet uksmd 2>/dev/null && res_info+=("uksmd")
    fi
    swapon --show 2>/dev/null | grep -qi zram && res_info+=("zram-zstd")
    echo -e "  • Gestores CachyOS activos:    ${CYAN}${res_info[*]:-Estándar}${NC}"

    if [[ -f /etc/polkit-1/rules.d/50-libvirt.rules ]]; then
        echo -e "  • Regla Polkit GNOME:          ${GREEN}✅ Configurada (/etc/polkit-1/rules.d/50-libvirt.rules)${NC}"
    else
        echo -e "  • Regla Polkit GNOME:          ${YELLOW}⚠️ No configurada${NC}"
    fi

    local user_groups missing_groups=()
    user_groups=" $(id -Gn "$REAL_USER" 2>/dev/null || echo "") "
    for grp in libvirt kvm render input; do
        if [[ "$user_groups" != *" ${grp} "* ]]; then
            missing_groups+=("$grp")
        fi
    done
    if [[ ${#missing_groups[@]} -eq 0 ]]; then
        echo -e "  • Grupos del usuario:          ${GREEN}✅ libvirt, kvm, render, input${NC}"
    else
        echo -e "  • Grupos del usuario:          ${YELLOW}⚠️ Faltan: ${missing_groups[*]}${NC}"
    fi

    if [[ -f "$USER_HOME/.config/environment.d/10-libvirt.conf" ]]; then
        echo -e "  • LIBVIRT_DEFAULT_URI:         ${GREEN}✅ qemu:///system (environment.d + shell)${NC}"
    else
        echo -e "  • LIBVIRT_DEFAULT_URI:         ${YELLOW}⚠️ Pendiente en ~/.config/environment.d/10-libvirt.conf${NC}"
    fi

    # 6. Paquetes Instalados
    echo ""
    echo -e "${BOLD}📦 Estado de Paquetes de Virtualización en CachyOS:${NC}"
    local check_pkgs=(
        "qemu-desktop" "libvirt" "virt-manager" "gnome-boxes"
        "edk2-ovmf" "swtpm" "virglrenderer" "virtiofsd"
        "dnsmasq" "usbredir" "libvirt-dbus" "cockpit-machines" "guestfs-tools"
    )
    local inst_pkgs=() miss_pkgs=()
    for p in "${check_pkgs[@]}"; do
        if pacman -Q "$p" &>/dev/null; then
            inst_pkgs+=("$p")
        else
            miss_pkgs+=("$p")
        fi
    done
    echo -e "  • Instalados (${#inst_pkgs[@]}):             ${GREEN}${inst_pkgs[*]:-ninguno}${NC}"
    if [[ ${#miss_pkgs[@]} -gt 0 ]]; then
        echo -e "  • No instalados (${#miss_pkgs[@]}):          ${YELLOW}${miss_pkgs[*]}${NC}"
    fi
    echo -e "${BOLD}${MAGENTA}======================================================================${NC}"
}

# ------------------------------------------------------------------------------
# 5. PARSEO DE ARGUMENTOS
# ------------------------------------------------------------------------------
while [[ $# -gt 0 ]]; do
    case "$1" in
        -s|--status|--check)
            STATUS_ONLY=true
            shift
            ;;
        --no-install)
            NO_INSTALL=true
            shift
            ;;
        --with-windows)
            WITH_WINDOWS=true
            shift
            ;;
        --with-cockpit)
            WITH_COCKPIT=true
            shift
            ;;
        --with-bridge)
            WITH_BRIDGE=true
            shift
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        *)
            log_err "Opción desconocida: $1"
            show_help
            exit 1
            ;;
    esac
done

if [[ "$STATUS_ONLY" == true ]]; then
    check_status
    exit 0
fi

require_privilege

echo -e "${BOLD}======================================================================${NC}"
echo -e "${BOLD}${CYAN}🚀 OPTIMIZADOR KVM/QEMU - CACHYOS WORKSTATION (HP ProBook 455 G10)${NC}"
echo -e "💻 AMD Ryzen 7 7730U (Zen 3) | Radeon Vega 8 VirGL | Btrfs NoCoW | Wayland"
echo -e "${BOLD}======================================================================${NC}"

# ------------------------------------------------------------------------------
# PASO 1: INSTALACIÓN IDEMPOTENTE O(1) DE PAQUETES EN PACMAN
# ------------------------------------------------------------------------------
if [[ "$NO_INSTALL" == false ]]; then
    log_section "1. Verificando e Instalando Pila KVM/QEMU en CachyOS (Pacman)"

    # Nota: En Arch/CachyOS actual, 'iptables' provee nativamente 'iptables-nft'.
    # No se instalan spice-vdagent ni qemu-guest-agent en el host (son exclusivos de VMs invitadas).
    CORE_PKGS=(
        qemu-desktop
        libvirt
        virt-manager
        virt-install
        virt-viewer
        gnome-boxes
        spice-gtk
        usbredir
        dnsmasq
        dmidecode
        openbsd-netcat
        iptables
        nftables
        edk2-ovmf
        swtpm
        acl
        libosinfo
        osinfo-db
        osinfo-db-tools
        virglrenderer
        virtiofsd
        libvirt-dbus
    )

    if [[ "$WITH_COCKPIT" == true ]]; then
        CORE_PKGS+=(cockpit cockpit-machines)
    fi

    MISSING_PKGS=()
    for pkg in "${CORE_PKGS[@]}"; do
        if ! is_pkg_installed "$pkg"; then
            MISSING_PKGS+=("$pkg")
        fi
    done

    if [[ ${#MISSING_PKGS[@]} -gt 0 ]]; then
        log_info "Instalando paquetes faltantes (${#MISSING_PKGS[@]}): ${MISSING_PKGS[*]}"
        $SUDO pacman -S --needed --noconfirm "${MISSING_PKGS[@]}"
        log_ok "Pila principal KVM/QEMU instalada correctamente."
    else
        log_ok "Todos los paquetes principales de KVM/QEMU ya están instalados."
    fi

    # Herramientas opcionales de inspección de imágenes (libguestfs)
    if ! is_pkg_installed "guestfs-tools"; then
        log_info "Instalando guestfs-tools (opcional para inspección de discos VM)..."
        $SUDO pacman -S --needed --noconfirm guestfs-tools 2>/dev/null || \
            log_warn "guestfs-tools no disponible temporalmente; omitiendo."
    fi
else
    log_info "Modo --no-install activo: omitiendo descargas de Pacman."
fi

# ------------------------------------------------------------------------------
# PASO 2: ISO VIRTIO PARA INVITADOS WINDOWS (OPCIONAL)
# ------------------------------------------------------------------------------
if [[ "$WITH_WINDOWS" == true ]]; then
    log_section "2. Descargando Controladores VirtIO para Windows"
    DOWNLOAD_BASE="$USER_HOME/Descargas"
    if command -v xdg-user-dir &>/dev/null; then
        XDG_DL=$(run_as_user xdg-user-dir DOWNLOAD 2>/dev/null || true)
        [[ -n "$XDG_DL" && -d "$XDG_DL" ]] && DOWNLOAD_BASE="$XDG_DL"
    fi
    VIRTIO_DIR="$DOWNLOAD_BASE/virtio-drivers"
    run_as_user mkdir -p "$VIRTIO_DIR"

    if [[ ! -s "$VIRTIO_DIR/virtio-win.iso" ]]; then
        log_info "Descargando virtio-win.iso oficial estable en $VIRTIO_DIR..."
        if run_as_user curl -fL --retry 3 -C - -o "$VIRTIO_DIR/virtio-win.iso.part" \
            "https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/stable-virtio/virtio-win.iso"; then
            run_as_user mv -f "$VIRTIO_DIR/virtio-win.iso.part" "$VIRTIO_DIR/virtio-win.iso"
            log_ok "ISO VirtIO descargada en $VIRTIO_DIR/virtio-win.iso"
        else
            rm -f "$VIRTIO_DIR/virtio-win.iso.part"
            log_warn "No se pudo descargar virtio-win.iso (verifica la conexión a Internet)."
        fi
    else
        log_ok "ISO VirtIO ya disponible en $VIRTIO_DIR/virtio-win.iso"
    fi
fi

# ------------------------------------------------------------------------------
# PASO 3: OPTIMIZACIÓN CPU AMD RYZEN 7 7730U (ZEN 3) Y MÓDULOS KERNEL
# ------------------------------------------------------------------------------
log_section "3. Optimizando Módulos KVM para AMD Ryzen Zen 3 y Red en Kernel"
$SUDO mkdir -p /etc/modprobe.d /etc/modules-load.d

CPU_VENDOR=$(grep -m1 'vendor_id' /proc/cpuinfo 2>/dev/null | awk '{print $3}' || true)
if [[ "$CPU_VENDOR" == "AuthenticAMD" ]]; then
    log_info "Procesador AMD Ryzen detectado: habilitando nested=1, avic=1, npt=1, vgif=1..."
    $SUDO tee /etc/modprobe.d/kvm_amd.conf > /dev/null <<'EOF'
# Optimización KVM para AMD Ryzen 7 7730U (Zen 3 / Barcelo-R) en CachyOS
# - nested=1 : Virtualización anidada (Podman/Docker/KVM dentro de VMs)
# - avic=1   : Advanced Virtual Interrupt Controller (reduce VM-Exits por IRQ)
# - npt=1    : Nested Page Tables (paginación MMU por hardware)
# - vgif=1   : Virtual Global Interrupt Flag (enmascaramiento rápido de interrupciones)
options kvm_amd nested=1 avic=1 npt=1 vgif=1
EOF

    # Recargar kvm_amd en caliente solo si no hay VMs reteniéndolo (refcnt == 0)
    KVM_REFCNT=$(cat /sys/module/kvm_amd/refcnt 2>/dev/null || echo "1")
    CUR_AVIC=$(cat /sys/module/kvm_amd/parameters/avic 2>/dev/null || echo "N")
    if [[ "$CUR_AVIC" != "Y" && "$CUR_AVIC" != "1" ]]; then
        if [[ "$KVM_REFCNT" == "0" ]]; then
            $SUDO modprobe -r kvm_amd 2>/dev/null || true
            $SUDO modprobe kvm_amd 2>/dev/null || true
            log_ok "Módulo kvm_amd recargado en caliente con AVIC activo."
        else
            log_info "kvm_amd en uso (refcnt=$KVM_REFCNT); AVIC se activará automáticamente en el próximo reinicio."
        fi
    else
        log_ok "Módulo kvm_amd ya opera con AVIC, NPT, VGIF y Nested KVM activos."
    fi
elif [[ "$CPU_VENDOR" == "GenuineIntel" ]]; then
    log_info "Procesador Intel detectado: habilitando nested=1, ept=1, vpid=1, pml=1..."
    $SUDO tee /etc/modprobe.d/kvm_intel.conf > /dev/null <<'EOF'
# Optimización KVM para procesadores Intel Core / Xeon
options kvm_intel nested=1 ept=1 vpid=1 pml=1
EOF
    if [[ "$(cat /sys/module/kvm_intel/refcnt 2>/dev/null || echo 1)" == "0" ]]; then
        $SUDO modprobe -r kvm_intel 2>/dev/null || true
        $SUDO modprobe kvm_intel 2>/dev/null || true
    fi
fi

# Módulos de aceleración VirtIO en espacio de kernel
$SUDO tee /etc/modules-load.d/kvm-vhost.conf > /dev/null <<'EOF'
# Aceleración en kernel para interfaces de red VirtIO y sockets Host <-> Guest
vhost_net
vhost_vsock
tun
EOF

for mod in vhost_net vhost_vsock tun; do
    $SUDO modprobe "$mod" 2>/dev/null || true
done
log_ok "Módulos de aceleración vhost_net, vhost_vsock y tun configurados."

# ------------------------------------------------------------------------------
# PASO 4: ALMACENAMIENTO NVMe BTRFS (SUBVOLUMEN AISLADO DE SNAPPER + NOCOW)
# ------------------------------------------------------------------------------
log_section "4. Optimizando Almacenamiento Btrfs NoCoW y Exclusión de Snapper"

$SUDO mkdir -p /var/lib/libvirt
PARENT_FS=$(stat -f -c %T /var/lib/libvirt 2>/dev/null || echo "unknown")
IMAGES_DIR="/var/lib/libvirt/images"

if [[ "$PARENT_FS" == "btrfs" ]]; then
    # Si /var/lib/libvirt/images no existe o está vacío y aún no es subvolumen,
    # lo creamos como subvolumen Btrfs anidado para excluirlo automáticamente de Snapper (/@).
    if [[ ! -e "$IMAGES_DIR" ]]; then
        if command -v btrfs &>/dev/null && $SUDO btrfs subvolume create "$IMAGES_DIR" >/dev/null 2>&1; then
            log_ok "Subvolumen Btrfs creado en $IMAGES_DIR (excluido automáticamente de snapshots Snapper)."
        else
            $SUDO mkdir -p "$IMAGES_DIR"
        fi
    elif [[ -d "$IMAGES_DIR" ]] && ! is_btrfs_subvolume "$IMAGES_DIR"; then
        if [[ -z "$(ls -A "$IMAGES_DIR" 2>/dev/null)" ]] && command -v btrfs &>/dev/null; then
            $SUDO rmdir "$IMAGES_DIR" 2>/dev/null || true
            if $SUDO btrfs subvolume create "$IMAGES_DIR" >/dev/null 2>&1; then
                log_ok "Directorio vacío convertido en subvolumen Btrfs $IMAGES_DIR (aislado de Snapper)."
            else
                $SUDO mkdir -p "$IMAGES_DIR"
            fi
        else
            log_info "$IMAGES_DIR ya contiene archivos; conservando estructura existente."
        fi
    else
        log_ok "$IMAGES_DIR ya es un subvolumen Btrfs dedicado."
    fi

    $SUDO chattr +C "$IMAGES_DIR" 2>/dev/null || true
    log_ok "Atributo Btrfs NoCoW (+C) garantizado en $IMAGES_DIR para máximo IOPS en NVMe Kioxia."
else
    $SUDO mkdir -p "$IMAGES_DIR"
    log_ok "Directorio $IMAGES_DIR verificado ($PARENT_FS)."
fi

# Permisos seguros y ACLs aditivas (sin borrar ACLs dinámicas de VMs en ejecución)
$SUDO chmod 0711 "$IMAGES_DIR"
if command -v setfacl &>/dev/null; then
    $SUDO setfacl -m "u:${REAL_USER}:rwx" "$IMAGES_DIR" 2>/dev/null || true
    $SUDO setfacl -d -m "u:${REAL_USER}:rwx" "$IMAGES_DIR" 2>/dev/null || true
fi

# Preconfigurar también GNOME Boxes (~/.local/share/gnome-boxes/images) con NoCoW en /@home
BOXES_PARENT="$USER_HOME/.local/share/gnome-boxes"
BOXES_IMAGES="$BOXES_PARENT/images"
run_as_user mkdir -p "$BOXES_PARENT"
HOME_FS=$(stat -f -c %T "$BOXES_PARENT" 2>/dev/null || echo "unknown")

if [[ "$HOME_FS" == "btrfs" ]]; then
    if [[ ! -e "$BOXES_IMAGES" ]]; then
        if command -v btrfs &>/dev/null && run_as_user btrfs subvolume create "$BOXES_IMAGES" >/dev/null 2>&1; then
            log_ok "Subvolumen Btrfs de usuario creado para GNOME Boxes ($BOXES_IMAGES)."
        else
            run_as_user mkdir -p "$BOXES_IMAGES"
        fi
    elif [[ -d "$BOXES_IMAGES" ]] && ! is_btrfs_subvolume "$BOXES_IMAGES" && [[ -z "$(ls -A "$BOXES_IMAGES" 2>/dev/null)" ]]; then
        run_as_user rmdir "$BOXES_IMAGES" 2>/dev/null || true
        run_as_user btrfs subvolume create "$BOXES_IMAGES" >/dev/null 2>&1 || run_as_user mkdir -p "$BOXES_IMAGES"
    fi
    run_as_user chattr +C "$BOXES_IMAGES" 2>/dev/null || $SUDO chattr +C "$BOXES_IMAGES" 2>/dev/null || true
    # Evitar que Tracker 3 / LocalSearch de GNOME escanee discos virtuales de GNOME Boxes
    run_as_user touch "$BOXES_PARENT/.nomedia" "$BOXES_IMAGES/.trackerignore" 2>/dev/null || true
    log_ok "GNOME Boxes optimizado con Btrfs NoCoW (+C) e indexación Tracker excluida."
fi

# ------------------------------------------------------------------------------
# PASO 5: CONFIGURACIÓN LIMPIA DE LIBVIRT (qemu.conf, network.conf, libvirt-guests)
# ------------------------------------------------------------------------------
log_section "5. Configurando Permisos QEMU, PipeWire/SPICE y Apagado Limpio"

if [[ -f /etc/libvirt/qemu.conf ]]; then
    # Limpiar posibles líneas descomentadas duplicadas por ejecuciones antiguas de sed
    $SUDO sed -i -E '/^(user|group|dynamic_ownership|remember_owner)[[:space:]]*=/d' /etc/libvirt/qemu.conf

    QEMU_CONF_BLOCK=$(cat <<EOF
user = "${REAL_USER}"
group = "kvm"
dynamic_ownership = 1
remember_owner = 0
EOF
)
    update_managed_block "/etc/libvirt/qemu.conf" "$QEMU_CONF_BLOCK"
    log_ok "/etc/libvirt/qemu.conf configurado de forma idempotente (usuario=${REAL_USER}, grupo=kvm)."
fi

if [[ -f /etc/libvirt/network.conf ]]; then
    $SUDO sed -i -E '/^firewall_backend[[:space:]]*=/d' /etc/libvirt/network.conf
    # Con Firewalld activo en Arch/CachyOS, 'iptables' (provisto por iptables-nft) integra
    # limpiamente la zona 'libvirt' evitando colisiones con tablas nftables independientes.
    update_managed_block "/etc/libvirt/network.conf" 'firewall_backend = "iptables"'
    log_ok "/etc/libvirt/network.conf alineado con Firewalld (backend iptables-nft)."
fi

# Configurar apagado limpio, paralelo y rápido de VMs al apagar/reiniciar el portátil
$SUDO mkdir -p /etc/conf.d
$SUDO tee /etc/conf.d/libvirt-guests > /dev/null <<'EOF'
# Apagado limpio y paralelo de máquinas virtuales en portátil CachyOS Workstation
ON_BOOT=ignore
ON_SHUTDOWN=shutdown
PARALLEL_SHUTDOWN=4
SHUTDOWN_TIMEOUT=25
SYNC_TIME=1
EOF
log_ok "/etc/conf.d/libvirt-guests configurado (apagado limpio ACPI en máx. 25s)."

# ------------------------------------------------------------------------------
# PASO 6: CORTAFUEGOS EXCLUSIVO FIREWALLD (ZONA LIBVIRT + MASQUERADE)
# ------------------------------------------------------------------------------
log_section "6. Configurando Cortafuegos Exclusivo Firewalld para KVM/Libvirt"

if has_systemd; then
    # Política estricta del monorepo: neutralizar UFW si estuviera activo
    if systemctl is-active --quiet ufw.service 2>/dev/null; then
        log_warn "UFW activo detectado (prohibido por política del monorepo). Desactivando en favor de Firewalld..."
        $SUDO ufw disable 2>/dev/null || true
        $SUDO systemctl disable --now ufw.service 2>/dev/null || true
        $SUDO systemctl mask ufw.service 2>/dev/null || true
    fi

    if command -v firewall-cmd &>/dev/null && systemctl is-active --quiet firewalld.service 2>/dev/null; then
        # Recargar primero para registrar /usr/lib/firewalld/zones/libvirt.xml si libvirt acaba de instalarse
        $SUDO firewall-cmd --reload >/dev/null 2>&1 || true

        DEFAULT_ZONE=$(firewall-cmd --get-default-zone 2>/dev/null || echo "home")
        if firewall-cmd --get-zones 2>/dev/null | grep -qw "libvirt"; then
            $SUDO firewall-cmd --permanent --zone=libvirt --add-interface=virbr0 >/dev/null 2>&1 || true
            $SUDO firewall-cmd --permanent --zone=libvirt --add-forward >/dev/null 2>&1 || true
        else
            $SUDO firewall-cmd --permanent --zone=trusted --add-interface=virbr0 >/dev/null 2>&1 || true
        fi

        # Habilitar masquerade en la zona activa por defecto (y home/public) para salida NAT por Wi-Fi/Ethernet
        for z in "$DEFAULT_ZONE" home public; do
            if firewall-cmd --get-zones 2>/dev/null | grep -qw "$z"; then
                $SUDO firewall-cmd --permanent --zone="$z" --add-masquerade >/dev/null 2>&1 || true
            fi
        done

        $SUDO firewall-cmd --reload >/dev/null 2>&1 || true
        log_ok "Firewalld configurado: zona 'libvirt' (virbr0) y NAT masquerade en '${DEFAULT_ZONE}'."
    else
        log_warn "Firewalld no está en ejecución actualmente; ejecuta './Setup/seguridad.sh' para activarlo."
    fi
fi

# ------------------------------------------------------------------------------
# PASO 7: POLKIT Y GRUPOS DE USUARIO (GNOME WAYLAND + 3D VIRGL)
# ------------------------------------------------------------------------------
log_section "7. Configurando Polkit sin Contraseñas y Grupos de Acceso Hardware"

$SUDO mkdir -p /etc/polkit-1/rules.d
$SUDO tee /etc/polkit-1/rules.d/50-libvirt.rules > /dev/null <<'EOF'
/* Permitir a miembros del grupo 'libvirt' gestionar KVM/QEMU sin diálogos de contraseña en GNOME */
polkit.addRule(function(action, subject) {
    if (action.id.indexOf("org.libvirt") === 0 && subject.isInGroup("libvirt")) {
        return polkit.Result.YES;
    }
});
EOF
$SUDO chmod 0644 /etc/polkit-1/rules.d/50-libvirt.rules
log_ok "Regla Polkit desplegada en /etc/polkit-1/rules.d/50-libvirt.rules."

TARGET_GROUPS=()
for grp in libvirt kvm render input; do
    if getent group "$grp" >/dev/null 2>&1; then
        TARGET_GROUPS+=("$grp")
    fi
done

if [[ ${#TARGET_GROUPS[@]} -gt 0 ]]; then
    GROUPS_CSV=$(IFS=,; echo "${TARGET_GROUPS[*]}")
    $SUDO usermod -aG "$GROUPS_CSV" "$REAL_USER"
    log_ok "Usuario '$REAL_USER' añadido a los grupos: ${GROUPS_CSV}."
fi

# ------------------------------------------------------------------------------
# PASO 8: KSM DINÁMICO CONSCIENTE DE BATERÍA (HOOK LIBVIRT + KERNEL 7.x)
# ------------------------------------------------------------------------------
log_section "8. Configurando Deduplicación RAM (KSM Dinámico para Portátil)"

# Eliminar configuración antigua que forzaba ksmd activo 24/7 gastando batería sin VMs abiertas
$SUDO rm -f /etc/tmpfiles.d/ksm.conf

# Preparar parámetros modernos de KSM del Kernel CachyOS 7.x en reposo (run=0 hasta iniciar una VM)
$SUDO mkdir -p /etc/tmpfiles.d
$SUDO tee /etc/tmpfiles.d/ksm-cachyos.conf > /dev/null <<'EOF'
# Parámetros optimizados de KSM para CachyOS Kernel 7.x en portátil (activado bajo demanda por Libvirt)
w- /sys/kernel/mm/ksm/use_zero_pages - - - - 1
w- /sys/kernel/mm/ksm/smart_scan - - - - 1
w- /sys/kernel/mm/ksm/sleep_millisecs - - - - 200
w- /sys/kernel/mm/ksm/advisor_mode - - - - scan-time
EOF

if [[ -d /sys/kernel/mm/ksm ]]; then
    [[ -w /sys/kernel/mm/ksm/use_zero_pages ]] && echo 1 | $SUDO tee /sys/kernel/mm/ksm/use_zero_pages >/dev/null 2>&1 || true
    [[ -w /sys/kernel/mm/ksm/smart_scan ]]     && echo 1 | $SUDO tee /sys/kernel/mm/ksm/smart_scan >/dev/null 2>&1 || true
    [[ -w /sys/kernel/mm/ksm/sleep_millisecs ]] && echo 200 | $SUDO tee /sys/kernel/mm/ksm/sleep_millisecs >/dev/null 2>&1 || true
    [[ -w /sys/kernel/mm/ksm/advisor_mode ]]   && echo "scan-time" | $SUDO tee /sys/kernel/mm/ksm/advisor_mode >/dev/null 2>&1 || true
fi

# Hook modular nativo de Libvirt 6.5+/12+ en /etc/libvirt/hooks/qemu.d/
$SUDO mkdir -p /etc/libvirt/hooks/qemu.d
$SUDO tee /etc/libvirt/hooks/qemu.d/10-cachyos-ksm.sh > /dev/null <<'EOF'
#!/usr/bin/env bash
# Activa KSM automáticamente al arrancar una VM y lo suspende al apagar la última VM
# (0% consumo de CPU/batería en reposo para portátil HP ProBook 455 G10).
KSM_RUN="/sys/kernel/mm/ksm/run"
[[ -w "$KSM_RUN" ]] || exit 0

# Si uksmd gestiona KSM en el sistema, respetar su control
if systemctl is-active --quiet uksmd.service 2>/dev/null; then
    exit 0
fi

ACTION="${2:-}"
case "$ACTION" in
    prepare|started)
        echo 1 > "$KSM_RUN" 2>/dev/null || true
        ;;
    release)
        # Si no quedan otros procesos qemu-system ejecutándose, desactivar KSM
        if ! pgrep -x "qemu-system-x86" >/dev/null 2>&1 && ! pgrep -f "/usr/bin/qemu-system-" >/dev/null 2>&1; then
            echo 0 > "$KSM_RUN" 2>/dev/null || true
        fi
        ;;
esac
exit 0
EOF
$SUDO chmod 0755 /etc/libvirt/hooks/qemu.d/10-cachyos-ksm.sh

# Ajustar estado inmediato de KSM según haya o no VMs activas ahora mismo
if [[ -d /sys/kernel/mm/ksm ]] && ! (has_systemd && systemctl is-active --quiet uksmd.service 2>/dev/null); then
    if pgrep -f "/usr/bin/qemu-system-" >/dev/null 2>&1; then
        echo 1 | $SUDO tee /sys/kernel/mm/ksm/run >/dev/null 2>&1 || true
    else
        echo 0 | $SUDO tee /sys/kernel/mm/ksm/run >/dev/null 2>&1 || true
    fi
fi
log_ok "Hook dinámico KSM instalado (smart_scan + zero_pages activos con VMs; 0% CPU en reposo)."

# ------------------------------------------------------------------------------
# PASO 9: ACTIVACIÓN DE SOCKETS MODULARES LIBVIRT 12+ Y RED/POOL DEFAULT
# ------------------------------------------------------------------------------
log_section "9. Activando Sockets Modulares Libvirt 12+ y Recursos por Defecto"

if has_systemd; then
    $SUDO systemctl daemon-reload 2>/dev/null || true

    # Desactivar por completo el demonio monolítico heredado para evitar colisiones de sockets
    $SUDO systemctl disable --now \
        libvirtd.service \
        libvirtd.socket \
        libvirtd-ro.socket \
        libvirtd-admin.socket \
        libvirtd-tcp.socket \
        libvirtd-tls.socket 2>/dev/null || true

    # Habilitar activación bajo demanda de todos los sockets modulares (incluidos virtlogd y virtlockd)
    $SUDO systemctl enable --now "${LIBVIRT_MODULAR_SOCKETS[@]}"
    $SUDO systemctl enable libvirt-guests.service 2>/dev/null || true
    log_ok "Sockets modulares de Libvirt habilitados bajo demanda (0 MB RAM en reposo)."

    # Reiniciar demonios si ya estaban despiertos para que recarguen qemu.conf, network.conf y hooks
    systemctl is-active --quiet virtqemud.service 2>/dev/null    && $SUDO systemctl try-restart virtqemud.service || true
    systemctl is-active --quiet virtnetworkd.service 2>/dev/null && $SUDO systemctl try-restart virtnetworkd.service || true

    # Asegurar red virtual NAT 'default' (virbr0) usando salida en inglés determinista (LC_ALL=C)
    if command -v virsh &>/dev/null; then
        if ! LC_ALL=C $SUDO virsh -c qemu:///system net-info default >/dev/null 2>&1; then
            if [[ -f /etc/libvirt/qemu/networks/default.xml ]]; then
                $SUDO virsh -c qemu:///system net-define /etc/libvirt/qemu/networks/default.xml >/dev/null 2>&1 || true
            fi
        fi

        if ! LC_ALL=C $SUDO virsh -c qemu:///system net-info default 2>/dev/null | grep -Eq "^Active:[[:space:]]+yes"; then
            $SUDO virsh -c qemu:///system net-start default >/dev/null 2>&1 || true
        fi
        $SUDO virsh -c qemu:///system net-autostart default >/dev/null 2>&1 || true
        log_ok "Red virtual NAT 'default' (virbr0) activa y con autoarranque habilitado."

        # Asegurar storage pool 'default' apuntando a /var/lib/libvirt/images
        if ! LC_ALL=C $SUDO virsh -c qemu:///system pool-info default >/dev/null 2>&1; then
            $SUDO virsh -c qemu:///system pool-define-as --name default --type dir --target "$IMAGES_DIR" >/dev/null 2>&1 || true
        fi
        if ! LC_ALL=C $SUDO virsh -c qemu:///system pool-info default 2>/dev/null | grep -Eq "^State:[[:space:]]+running"; then
            $SUDO virsh -c qemu:///system pool-start default >/dev/null 2>&1 || true
        fi
        $SUDO virsh -c qemu:///system pool-autostart default >/dev/null 2>&1 || true
        log_ok "Pool de almacenamiento 'default' ($IMAGES_DIR) activo."
    fi
else
    log_warn "Entorno sin systemd activo: los sockets y redes se iniciarán en el arranque real del sistema."
fi

# Bridge L2 opcional (--with-bridge): nunca secuestra interfaces de red del portátil sin permiso explícito
if [[ "$WITH_BRIDGE" == true ]] && has_systemd; then
    log_section "9b. Configurando Bridge L2 Opcional (--with-bridge)"
    PHYS_IFACE=$(ip route show default 2>/dev/null | awk '{print $5}' | head -n1 || true)
    if [[ -z "$PHYS_IFACE" ]]; then
        log_warn "No se detectó interfaz física con ruta por defecto; omitiendo bridge br0."
    elif [[ "$PHYS_IFACE" =~ ^wl || -d "/sys/class/net/$PHYS_IFACE/wireless" ]]; then
        log_warn "La interfaz activa '$PHYS_IFACE' es Wi-Fi (802.11). Omitiendo bridge L2 para evitar pérdida de conectividad; usa la red NAT 'default' (virbr0)."
    elif [[ "$PHYS_IFACE" != "br0" ]] && command -v nmcli &>/dev/null; then
        if ! nmcli con show br0 >/dev/null 2>&1; then
            log_info "Creando bridge NetworkManager 'br0' sobre Ethernet '$PHYS_IFACE'..."
            $SUDO nmcli con add type bridge ifname br0 con-name br0 ipv4.method auto ipv6.method auto >/dev/null
            $SUDO nmcli con add type bridge-slave ifname "$PHYS_IFACE" con-name "br0-${PHYS_IFACE}" master br0 >/dev/null
            TMP_BR_XML=$(mktemp)
            cat <<'EOF' > "$TMP_BR_XML"
<network>
  <name>host-bridge</name>
  <forward mode='bridge'/>
  <bridge name='br0'/>
</network>
EOF
            $SUDO virsh -c qemu:///system net-define "$TMP_BR_XML" >/dev/null 2>&1 || true
            $SUDO virsh -c qemu:///system net-start host-bridge >/dev/null 2>&1 || true
            $SUDO virsh -c qemu:///system net-autostart host-bridge >/dev/null 2>&1 || true
            rm -f "$TMP_BR_XML"
            log_ok "Bridge L2 'br0' creado y registrado en Libvirt como 'host-bridge'."
        else
            log_ok "El bridge 'br0' ya existe en NetworkManager."
        fi
    fi
fi

# ------------------------------------------------------------------------------
# PASO 10: INTEGRACIÓN DE SESIÓN GNOME WAYLAND, SHELLS Y VIRT-MANAGER
# ------------------------------------------------------------------------------
log_section "10. Integrando Entorno de Usuario GNOME Wayland, Shells y Virt-Manager"

# 10.1. Variable de sesión gráfica systemd/Wayland (~/.config/environment.d/)
run_as_user mkdir -p "$USER_HOME/.config/environment.d"
cat <<'EOF' | run_as_user tee "$USER_HOME/.config/environment.d/10-libvirt.conf" > /dev/null
LIBVIRT_DEFAULT_URI=qemu:///system
EOF

# 10.2. Módulos de Zsh (~/.zshrc.d) y Bash (~/.bashrc.d) con helpers rápidos
run_as_user mkdir -p "$USER_HOME/.zshrc.d" "$USER_HOME/.bashrc.d"
SHELL_VIRT_CONTENT=$(cat <<'EOF'
# Configuración KVM/QEMU conectando al hipervisor del sistema por defecto
export LIBVIRT_DEFAULT_URI="qemu:///system"

# Alias rápidos de gestión KVM/Libvirt en CachyOS Workstation
alias vms='virsh list --all'
alias vm-nets='virsh net-list --all'
alias vm-pools='virsh pool-list --all'
EOF
)
printf '%s\n' "$SHELL_VIRT_CONTENT" | run_as_user tee "$USER_HOME/.zshrc.d/virtualization.zsh" > /dev/null
printf '%s\n' "$SHELL_VIRT_CONTENT" | run_as_user tee "$USER_HOME/.bashrc.d/virtualization.sh" > /dev/null

# Propagar variable en caliente al bus D-Bus / systemd --user si la sesión gráfica está activa
if [[ -d "/run/user/$REAL_UID" ]] && command -v dbus-update-activation-environment &>/dev/null; then
    run_as_user dbus-update-activation-environment --systemd LIBVIRT_DEFAULT_URI=qemu:///system 2>/dev/null || true
fi

# 10.3. Preconfigurar preferencias óptimas de Virt-Manager para GNOME Wayland
if command -v gsettings &>/dev/null && (run_as_user gsettings list-schemas 2>/dev/null || true) | grep -qx "org.virt-manager.virt-manager"; then
    run_as_user gsettings set org.virt-manager.virt-manager xmleditor-enabled true 2>/dev/null || true
    run_as_user gsettings set org.virt-manager.virt-manager system-tray false 2>/dev/null || true
    run_as_user gsettings set org.virt-manager.virt-manager.connections uris "['qemu:///system']" 2>/dev/null || true
    run_as_user gsettings set org.virt-manager.virt-manager.connections autoconnect "['qemu:///system']" 2>/dev/null || true
    run_as_user gsettings set org.virt-manager.virt-manager.stats enable-cpu-poll true 2>/dev/null || true
    run_as_user gsettings set org.virt-manager.virt-manager.stats enable-disk-poll true 2>/dev/null || true
    run_as_user gsettings set org.virt-manager.virt-manager.stats enable-net-poll true 2>/dev/null || true
    log_ok "Preferencias de Virt-Manager optimizadas en dconf (autoconnect, editor XML, telemetría I/O, Wayland puro)."
fi

# 10.4. Validación final del host
if command -v virt-host-validate &>/dev/null; then
    echo ""
    log_info "Validando capacidades hardware del hipervisor (virt-host-validate qemu):"
    virt-host-validate qemu || log_warn "Alguna comprobación opcional de virt-host-validate reportó advertencias."
fi

# ------------------------------------------------------------------------------
# RESUMEN Y PERFIL RECOMENDADO PARA ESTE EQUIPO (HP PROBOOK 455 G10)
# ------------------------------------------------------------------------------
echo ""
echo -e "${BOLD}${GREEN}======================================================================${NC}"
echo -e "${BOLD}✅ VIRTUALIZACIÓN KVM/QEMU OPTIMIZADA PARA HP PROBOOK 455 G10${NC}"
echo -e "${BOLD}${GREEN}======================================================================${NC}"
cat <<EOF
${BOLD}💡 PERFIL ÓPTIMO DE VM RECOMENDADO EN ESTE EQUIPO (Ryzen 7 7730U / 32 GB RAM):${NC}
  1. ${CYAN}CPU (Zen 3 - 8C/16T disponibles):${NC}
     • Modelo: ${BOLD}host-passthrough${NC} (habilita AVX2, AES-NI y extensiones Zen 3 nativas).
     • Topología sugerida: 1 socket, ${BOLD}4 núcleos, 2 hilos${NC} (8 vCPUs, reservando 8 hilos al host).
  2. ${CYAN}Memoria (32 GB DDR4 en Host):${NC}
     • Asignar ${BOLD}4096 - 12288 MiB${NC} por VM + activar ${BOLD}Enable shared memory${NC} (memfd para VirtioFS).
  3. ${CYAN}Gráficos 3D a 60 FPS (AMD Radeon Vega 8 / GNOME Wayland):${NC}
     • Pantalla ${BOLD}SPICE${NC} -> Tipo de escucha: ${BOLD}Ninguno${NC} + marcar ${BOLD}Aceleración OpenGL${NC}.
     • Vídeo ${BOLD}VirtIO${NC} -> marcar ${BOLD}Aceleración 3D${NC} (VirGL sobre /dev/dri/renderD128).
  4. ${CYAN}Disco NVMe Kioxia (Btrfs NoCoW):${NC}
     • Bus ${BOLD}VirtIO${NC} o ${BOLD}VirtIO-SCSI${NC} | Caché: ${BOLD}none${NC} o ${BOLD}writeback${NC} | IO mode: ${BOLD}io_uring${NC} | Discard: ${BOLD}unmap${NC}.
  5. ${CYAN}Dentro del Linux Invitado (Guest):${NC}
     • Instalar ${BOLD}qemu-guest-agent${NC} y ${BOLD}spice-vdagent${NC} para portapapeles y resolución dinámica.

${YELLOW}🔄 Nota:${NC} Cierra sesión en GNOME o reinicia una vez para aplicar los grupos (${BOLD}libvirt, kvm, render, input${NC})
   y la recarga del módulo ${BOLD}kvm_amd (avic=1)${NC} si estaba en uso.
EOF
