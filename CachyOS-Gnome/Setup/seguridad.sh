#!/usr/bin/env bash
# ==============================================================================
#  seguridad.sh - Endurecimiento de Seguridad, Red, Privacidad y Firewalld
#  Sistema: CachyOS Linux (x86-64-v3, Kernel 7.x, GNOME Shell Wayland)
#  Hardware: HP ProBook 455 G10 (AMD Ryzen 7 7730U | MediaTek MT7922 Wi-Fi 6E)
# ==============================================================================
# Características principales:
#   - Migración limpia desde UFW (preinstalado en CachyOS) hacia FIREWALLD exclusivo
#     con backend nativo nftables (integración D-Bus con KVM/Libvirt, Podman,
#     NetworkManager y Cockpit; opción --purge-ufw para desinstalar paquete ufw).
#   - Perfiles de zona inteligentes para portátil:
#     * Zona 'home' (predeterminada en casa/estudio): GSConnect (kdeconnect),
#       mDNS, ipp-client (impresora HP), samba-client, LocalSend (53317), SSH y NAT masquerade.
#     * Zona 'public' (redes Wi-Fi públicas / viaje, asignable por red con --public-mode):
#       sin puertos entrantes expuestos, conservando salida NAT masquerade para VMs/Podman.
#   - Aislamiento sin colisiones (ZONE_CONFLICT) de interfaces virtuales:
#     * podman+, cni-podman+ -> zona 'trusted'
#     * virbr0, virbr+       -> zona 'libvirt' (con forward) o 'trusted'
#   - Privacidad Wi-Fi e IPv6 para portátil:
#     * Aleatorización MAC en escaneos Wi-Fi y MAC estable por SSID en NetworkManager.
#     * IPv6 Privacy Extensions (use_tempaddr = 2, RFC 4941).
#   - DNS-over-TLS oportunista en systemd-resolved:
#     * LLMNR=no (mitiga spoofing en LAN) y MulticastDNS=no cuando Avahi está presente
#       (evita colisión en 5353/UDP con impresoras HP CUPS y GSConnect).
#   - Endurecimiento Kernel Sysctl compatible con CachyOS 7.x, Podman Rootless y KVM:
#     * Puertos rootless >= 80, ping ICMP rootless, ip_forward IPv4 (sin convertir el
#       portátil en router IPv6), rp_filter=2 + IPv6_rpfilter=loose (Wi-Fi + Dock/VPN),
#       ptrace_scope=1, unprivileged_bpf_disabled=1, sin recortar user.max_user_namespaces.
#   - Zonas memorizadas por red Wi-Fi en NetworkManager (--home-mode / --public-mode).
#   - SSH y LocalSend solo se abren si el servicio/aplicación está realmente instalado.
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
# 2. PRIVILEGIOS Y CONTEXTO DE USUARIO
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

require_privilege() {
    if [[ $EUID -ne 0 && -z "$SUDO" ]]; then
        log_err "Se requieren privilegios de superusuario (root o sudo) para aplicar cambios."
        exit 1
    fi
}

has_systemd() {
    [[ -d /run/systemd/system ]]
}

# ------------------------------------------------------------------------------
# 3. RUTAS DE CONFIGURACIÓN Y PARÁMETROS
# ------------------------------------------------------------------------------
# Nota: Se mantiene el nombre exacto 99-cachyos-security-podman.conf por compatibilidad
# con las verificaciones de Podman Quadlets y diagnósticos del monorepo.
SYSCTL_SEC_FILE="/etc/sysctl.d/99-cachyos-security-podman.conf"
RESOLVED_DROPIN_DIR="/etc/systemd/resolved.conf.d"
RESOLVED_DROPIN_FILE="$RESOLVED_DROPIN_DIR/99-dns-over-tls.conf"
NM_CONF_DIR="/etc/NetworkManager/conf.d"
NM_MAC_FILE="$NM_CONF_DIR/50-mac-randomization.conf"

DEV_PORTS=(
    "3000/tcp"   # Next.js / React / Node.js
    "5173/tcp"   # Vite / Vue / Svelte / Astro
    "8000/tcp"   # FastAPI / Django / Python uv
    "8080/tcp"   # Web Proxy / Spring Boot / Contenedores
)

ACTION="apply"
NO_INSTALL=false
PURGE_UFW=false
DEV_PORTS_MODE="none"
COCKPIT_MODE="none"
PRIVATE_DNS=false

# ------------------------------------------------------------------------------
# 4. AYUDA Y DIAGNÓSTICO DE SOLO LECTURA (CERO SUDO EN --status)
# ------------------------------------------------------------------------------
show_help() {
    cat <<EOF
${BOLD}🛡️  Gestor de Seguridad, Privacidad y Firewalld - CachyOS Workstation (GNOME Wayland)${NC}
Hardware: HP ProBook 455 G10 (AMD Ryzen 7 7730U | Wi-Fi 6E MediaTek MT7922 | Podman | KVM)

Migra limpiamente desde ${BOLD}UFW${NC} (preinstalado en CachyOS) hacia ${BOLD}Firewalld${NC} (nftables),
configura perfiles de zona para portátil (${BOLD}home${NC} / ${BOLD}public${NC}), aísla redes de ${BOLD}Podman${NC} y ${BOLD}KVM/Libvirt${NC},
activa ${BOLD}DNS-over-TLS${NC} sin colisionar con Avahi, habilita privacidad MAC/IPv6 y endurece el Kernel.

${BOLD}Uso:${NC}
  $0 [OPCIONES]

${BOLD}Opciones Principales:${NC}
  (sin argumentos)     Aplica configuración integral (Firewalld, Wi-Fi MAC, DNS-over-TLS y sysctl).
  -s, --status         Diagnóstico completo de solo lectura (sin sudo) de red, Firewalld, DNS y Kernel.
  --no-install         Aplica configuraciones sin instalar ni eliminar paquetes con Pacman.
  --purge-ufw          Desinstala además el paquete 'ufw' preinstalado tras activar Firewalld.
  -h, --help           Muestra esta ayuda detallada.

${BOLD}Modos de Red para Portátil y Puertos Modulares:${NC}
  --home-mode          Marca la red Wi-Fi/Ethernet ACTUAL como 'home' (se recuerda por red).
  --public-mode        Marca la red Wi-Fi/Ethernet ACTUAL como 'public' blindada (cafeterías/hoteles).
  --private-dns        Fuerza DNS cifrado real (Cloudflare/Quad9 por DoT) en lugar del DNS del router.
  -d, --dev-ports      Abre puertos locales de desarrollo en zona activa (3000, 5173, 8000, 8080 TCP).
  --close-dev          Cierra los puertos locales de desarrollo en Firewalld.
  --cockpit            Habilita el servicio Cockpit (9090/tcp) en la zona 'home'.
  --close-cockpit      Retira el servicio Cockpit (9090/tcp) de Firewalld.
EOF
}

show_status() {
    echo -e "${BOLD}${MAGENTA}======================================================================${NC}"
    echo -e "  🛡️  ${BOLD}ESTADO DE SEGURIDAD, PRIVACIDAD Y RED - CACHYOS WORKSTATION${NC}"
    echo -e "${BOLD}${MAGENTA}======================================================================${NC}"

    # 1. Firewalld vs UFW
    local fw_active="inactivo" fw_pkg="no"
    pacman -Q firewalld &>/dev/null && fw_pkg="sí"
    if has_systemd && systemctl is-active --quiet firewalld.service 2>/dev/null; then
        fw_active="activo"
        local fw_backend="nftables"
        if [[ -r /etc/firewalld/firewalld.conf ]]; then
            fw_backend=$(awk -F= '/^FirewallBackend=/{print $2}' /etc/firewalld/firewalld.conf 2>/dev/null || echo "nftables")
        fi
        echo -e "  • Servicio Firewalld:        ${GREEN}✅ Activo (backend: ${fw_backend:-nftables})${NC}"
    elif [[ "$fw_pkg" == "sí" ]]; then
        echo -e "  • Servicio Firewalld:        ${YELLOW}⚠️ Instalado pero inactivo (o entorno sin bus systemd)${NC}"
    else
        echo -e "  • Servicio Firewalld:        ${RED}❌ No instalado (ejecuta $0 para instalar y activar)${NC}"
    fi

    local ufw_state="inactive" ufw_enabled="" ufw_pkg="no"
    pacman -Q ufw &>/dev/null && ufw_pkg="sí"
    if has_systemd; then
        ufw_state=$(systemctl is-active ufw.service 2>/dev/null || true)
        ufw_enabled=$(systemctl is-enabled ufw.service 2>/dev/null || true)
    fi
    if [[ "$ufw_state" == "active" ]]; then
        echo -e "  • Estado de UFW (conflicto): ${RED}❌ Activo (ejecuta $0 para migrar a Firewalld)${NC}"
    elif [[ "$ufw_pkg" == "sí" ]]; then
        if [[ "$ufw_enabled" == "masked" || -L /etc/systemd/system/ufw.service ]]; then
            echo -e "  • Estado de UFW (CachyOS):   ${GREEN}✅ Neutralizado y enmascarado${NC} ${CYAN}(usa --purge-ufw si deseas desinstalarlo)${NC}"
        else
            echo -e "  • Estado de UFW (CachyOS):   ${YELLOW}⚠️ Instalado e inactivo, pero no enmascarado${NC}"
        fi
    else
        echo -e "  • Estado de UFW (CachyOS):   ${GREEN}✅ Desinstalado / Ausente${NC}"
    fi

    # 2. Zonas y Reglas Activas de Firewalld (lectura sin sudo si Polkit/grupo lo permite o vía XML)
    if [[ "$fw_active" == "activo" ]] && command -v firewall-cmd &>/dev/null; then
        local def_zone active_services active_ports trusted_ifaces masq_state
        def_zone=$(firewall-cmd --get-default-zone 2>/dev/null || echo "home")
        active_services=$(firewall-cmd --zone="$def_zone" --list-services 2>/dev/null || echo "lectura requiere privilegios")
        active_ports=$(firewall-cmd --zone="$def_zone" --list-ports 2>/dev/null || echo "")
        trusted_ifaces=$(firewall-cmd --zone=trusted --list-interfaces 2>/dev/null || echo "")
        if firewall-cmd --zone="$def_zone" --query-masquerade &>/dev/null; then
            masq_state="${GREEN}✅ Activo (NAT Podman/KVM)${NC}"
        else
            masq_state="${YELLOW}⚠️ Inactivo${NC}"
        fi

        echo ""
        echo -e "${BOLD}🔥 Perfil Activo en Firewalld (Zona predeterminada: ${CYAN}${def_zone}${NC}${BOLD}):${NC}"
        if [[ "$def_zone" == "public" ]]; then
            echo -e "  • Modo de Portátil:          ${CYAN}🔒 Modo Wi-Fi Pública / Viaje (puertos locales cerrados)${NC}"
        else
            echo -e "  • Modo de Portátil:          ${GREEN}🏠 Modo Estación de Confianza (${def_zone})${NC}"
        fi
        echo -e "  • Servicios permitidos:      ${GREEN}${active_services:-ninguno}${NC}"
        echo -e "  • Puertos adicionales:       ${GREEN}${active_ports:-ninguno}${NC}"
        echo -e "  • Zona 'trusted' (Podman):   ${CYAN}${trusted_ifaces:-ninguna}${NC}"
        if firewall-cmd --get-zones 2>/dev/null | grep -qw "libvirt"; then
            local libvirt_ifaces
            libvirt_ifaces=$(firewall-cmd --zone=libvirt --list-interfaces 2>/dev/null || echo "")
            echo -e "  • Zona 'libvirt' (KVM):      ${CYAN}${libvirt_ifaces:-virbr0 (bajo demanda)}${NC}"
        fi
        echo -e "  • IP Masquerade (NAT):       ${masq_state}"
    fi

    # 3. Privacidad Wi-Fi e IPv6
    echo ""
    echo -e "${BOLD}📡 Privacidad Wi-Fi (MediaTek MT7922) e IPv6:${NC}"
    if [[ -f "$NM_MAC_FILE" ]]; then
        echo -e "  • MAC Randomization Wi-Fi:   ${GREEN}✅ Activa (${NM_MAC_FILE})${NC}"
    else
        echo -e "  • MAC Randomization Wi-Fi:   ${YELLOW}⚠️ No configurada${NC}"
    fi
    local ip6_temp
    ip6_temp=$(cat /proc/sys/net/ipv6/conf/all/use_tempaddr 2>/dev/null || echo "0")
    if [[ "$ip6_temp" -ge 2 ]]; then
        echo -e "  • IPv6 Privacy Extensions:   ${GREEN}✅ Activas (use_tempaddr = ${ip6_temp}, RFC 4941)${NC}"
    else
        echo -e "  • IPv6 Privacy Extensions:   ${YELLOW}⚠️ Estándar (${ip6_temp}; recomendado: 2)${NC}"
    fi

    # 4. Parámetros Kernel Sysctl
    echo ""
    echo -e "${BOLD}⚙️  Parámetros Kernel Sysctl (Endurecimiento, Podman Rootless y KVM):${NC}"
    local ip4_fwd ip6_fwd rp_val port_start ping_min kptr dmesg ptrace bpf_dis userns
    ip4_fwd=$(cat /proc/sys/net/ipv4/ip_forward 2>/dev/null || echo "N/A")
    ip6_fwd=$(cat /proc/sys/net/ipv6/conf/all/forwarding 2>/dev/null || echo "N/A")
    rp_val=$(cat /proc/sys/net/ipv4/conf/default/rp_filter 2>/dev/null || echo "N/A")
    port_start=$(cat /proc/sys/net/ipv4/ip_unprivileged_port_start 2>/dev/null || echo "1024")
    ping_min=$(awk '{print $1, $2}' /proc/sys/net/ipv4/ping_group_range 2>/dev/null || echo "N/A")
    kptr=$(cat /proc/sys/kernel/kptr_restrict 2>/dev/null || echo "N/A")
    dmesg=$(cat /proc/sys/kernel/dmesg_restrict 2>/dev/null || echo "N/A")
    ptrace=$(cat /proc/sys/kernel/yama/ptrace_scope 2>/dev/null || echo "N/A")
    bpf_dis=$(cat /proc/sys/kernel/unprivileged_bpf_disabled 2>/dev/null || echo "N/A")
    userns=$(cat /proc/sys/user/max_user_namespaces 2>/dev/null || echo "N/A")

    echo -e "  • Reenvío IPv4 / IPv6:                      ${CYAN}${ip4_fwd} / ${ip6_fwd}${NC} $([[ "$ip4_fwd" == "1" ]] && echo -e "${GREEN}(NAT Podman/KVM listo)${NC}" || echo -e "${YELLOW}(Inactivo)${NC}")"
    echo -e "  • Anti-Spoofing Multi-homing (rp_filter):   ${CYAN}${rp_val}${NC} $([[ "$rp_val" == "2" ]] && echo -e "${GREEN}(✅ Loose RFC 3704: Wi-Fi + Dock/VPN compatible)${NC}" || echo -e "${YELLOW}(Modo actual: ${rp_val})${NC}")"
    echo -e "  • Puertos sin privilegios (Podman 80/443):  ${CYAN}${port_start}${NC} $([[ "$port_start" -le 80 ]] 2>/dev/null && echo -e "${GREEN}(✅ HTTP/HTTPS rootless permitido)${NC}" || echo -e "${YELLOW}(⚠️ Recomendado: 80)${NC}")"
    echo -e "  • Ping ICMP en contenedores rootless:       ${CYAN}${ping_min}${NC} $([[ "$ping_min" == "0 2147483647" ]] && echo -e "${GREEN}(✅ Habilitado)${NC}" || echo -e "${YELLOW}(⚠️ Restringido)${NC}")"
    echo -e "  • Protección memoria (kptr / dmesg):        ${CYAN}${kptr} / ${dmesg}${NC} $([[ "$kptr" == "2" && "$dmesg" == "1" ]] && echo -e "${GREEN}(✅ Endurecido)${NC}" || echo "")"
    echo -e "  • Aislamiento Yama ptrace / eBPF:           ${CYAN}${ptrace} / ${bpf_dis}${NC}"
    echo -e "  • Límite User Namespaces (CachyOS Kernel):  ${CYAN}${userns}${NC}"

    # 5. DNS-over-TLS y Coexistencia Avahi
    echo ""
    echo -e "${BOLD}🌐 Resolución DNS Cifrada (systemd-resolved) y mDNS:${NC}"
    [[ -f "$SYSCTL_SEC_FILE" ]]     && echo -e "  • Perfil sysctl desplegado:  ${GREEN}✅ ${SYSCTL_SEC_FILE}${NC}" || echo -e "  • Perfil sysctl desplegado:  ${YELLOW}⚠️ Pendiente${NC}"
    [[ -f "$RESOLVED_DROPIN_FILE" ]] && echo -e "  • Drop-in DNS-over-TLS:      ${GREEN}✅ ${RESOLVED_DROPIN_FILE}${NC}" || echo -e "  • Drop-in DNS-over-TLS:      ${YELLOW}⚠️ Por defecto${NC}"
    if has_systemd && command -v resolvectl &>/dev/null && systemctl is-active --quiet systemd-resolved.service 2>/dev/null; then
        local dot_state
        dot_state=$(resolvectl status 2>/dev/null | grep -oE "[-+]?DNSOverTLS(=[a-zA-Z]+)?" | head -n1 || echo "activo")
        echo -e "  • Estado systemd-resolved:   ${GREEN}✅ Activo (${dot_state})${NC}"
    elif has_systemd; then
        echo -e "  • Estado systemd-resolved:   ${YELLOW}ℹ️ Inactivo${NC}"
    fi
    echo -e "${BOLD}${MAGENTA}======================================================================${NC}"
}

# ------------------------------------------------------------------------------
# 5. GESTIÓN MODULAR DE ZONAS Y PUERTOS EN FIREWALLD
# ------------------------------------------------------------------------------
ensure_firewalld_running() {
    if ! has_systemd; then
        log_warn "Entorno actual sin PID 1 systemd; no se pueden aplicar cambios en caliente a firewalld."
        return 1
    fi
    if ! pacman -Q firewalld &>/dev/null; then
        if [[ "$NO_INSTALL" == false ]]; then
            log_info "Instalando paquete 'firewalld' antes de aplicar reglas..."
            $SUDO pacman -S --needed --noconfirm firewalld
        else
            log_err "Firewalld no está instalado y se especificó --no-install."
            return 1
        fi
    fi
    if systemctl is-active --quiet ufw.service 2>/dev/null; then
        command -v ufw &>/dev/null && $SUDO ufw --force disable >/dev/null 2>&1 || true
        $SUDO systemctl disable --now ufw.service >/dev/null 2>&1 || true
        $SUDO systemctl mask ufw.service >/dev/null 2>&1 || true
    fi
    if ! systemctl is-active --quiet firewalld.service 2>/dev/null; then
        $SUDO systemctl unmask firewalld.service 2>/dev/null || true
        $SUDO systemctl enable --now firewalld.service
    fi
}

manage_dev_ports() {
    local mode="$1"
    require_privilege
    ensure_firewalld_running || return 0

    local target_zone="home"
    if ! firewall-cmd --get-zones 2>/dev/null | grep -qw "home"; then
        target_zone=$(firewall-cmd --get-default-zone 2>/dev/null || echo "public")
    fi

    if [[ "$mode" == "open" ]]; then
        log_info "Abriendo puertos locales de desarrollo en zona '${target_zone}': ${DEV_PORTS[*]}..."
        for p in "${DEV_PORTS[@]}"; do
            $SUDO firewall-cmd --permanent --zone="$target_zone" --add-port="$p" >/dev/null 2>&1 || true
        done
        $SUDO firewall-cmd --reload >/dev/null
        log_ok "Puertos de desarrollo (3000, 5173, 8000, 8080 TCP) habilitados en zona '${target_zone}'."
    elif [[ "$mode" == "close" ]]; then
        log_info "Cerrando puertos locales de desarrollo en Firewalld..."
        for z in home public; do
            for p in "${DEV_PORTS[@]}"; do
                $SUDO firewall-cmd --permanent --zone="$z" --remove-port="$p" >/dev/null 2>&1 || true
            done
        done
        $SUDO firewall-cmd --reload >/dev/null
        log_ok "Puertos de desarrollo cerrados."
    fi
}

manage_cockpit_port() {
    local mode="$1"
    require_privilege
    ensure_firewalld_running || return 0

    if [[ "$mode" == "open" ]]; then
        log_info "Habilitando servicio Cockpit (9090/tcp) en zona 'home'..."
        $SUDO firewall-cmd --permanent --zone=home --add-service=cockpit >/dev/null 2>&1 || \
            $SUDO firewall-cmd --permanent --zone=home --add-port=9090/tcp >/dev/null
        $SUDO firewall-cmd --reload >/dev/null
        log_ok "Consola web Cockpit autorizada en zona 'home' (cerrada en Wi-Fi 'public')."
    elif [[ "$mode" == "close" ]]; then
        log_info "Retirando servicio Cockpit (9090/tcp) de Firewalld..."
        for z in home public; do
            $SUDO firewall-cmd --permanent --zone="$z" --remove-service=cockpit >/dev/null 2>&1 || true
            $SUDO firewall-cmd --permanent --zone="$z" --remove-port=9090/tcp >/dev/null 2>&1 || true
        done
        $SUDO firewall-cmd --reload >/dev/null
        log_ok "Servicio Cockpit retirado de Firewalld."
    fi
}

# Asigna la zona a la conexión activa de NetworkManager (persistente por SSID/conexión).
# Así cada red Wi-Fi recuerda su zona: casa -> 'home', cafetería/hotel -> 'public'.
switch_laptop_zone() {
    local target_zone="$1"
    require_privilege
    ensure_firewalld_running || return 0

    local con_uuid="" con_name=""
    if command -v nmcli &>/dev/null; then
        # Primera conexión activa que no sea loopback, bridge virtual ni túnel de contenedores
        while IFS=: read -r uuid ctype cname; do
            case "$ctype" in
                802-11-wireless|802-3-ethernet|wireguard|vpn)
                    con_uuid="$uuid"; con_name="$cname"; break ;;
            esac
        done < <(nmcli -t -f UUID,TYPE,NAME connection show --active 2>/dev/null || true)
    fi

    if [[ -n "$con_uuid" ]]; then
        log_info "Asignando la conexión activa '${con_name}' a la zona '${target_zone}'..."
        $SUDO nmcli connection modify "$con_uuid" connection.zone "$target_zone"
        $SUDO nmcli connection up "$con_uuid" >/dev/null 2>&1 || true
        log_ok "La red '${con_name}' usará siempre la zona '${target_zone}' (memorizado en NetworkManager)."
    else
        log_warn "No se detectó conexión activa en NetworkManager; cambiando la zona predeterminada global."
        $SUDO firewall-cmd --set-default-zone="$target_zone" >/dev/null
        $SUDO firewall-cmd --reload >/dev/null
    fi

    if [[ "$target_zone" == "public" ]]; then
        log_ok "Modo Wi-Fi Pública: puertos entrantes locales cerrados (VMs y contenedores siguen con salida a Internet)."
    else
        log_ok "Modo Red de Confianza: GSConnect, impresora HP y LocalSend operativos."
    fi
}

# ------------------------------------------------------------------------------
# 6. PARSEO DE ARGUMENTOS CLI
# ------------------------------------------------------------------------------
while [[ $# -gt 0 ]]; do
    case "$1" in
        -s|--status|--check) ACTION="status"; shift ;;
        --no-install)        NO_INSTALL=true; shift ;;
        --purge-ufw)         PURGE_UFW=true; shift ;;
        -d|--dev-ports)      DEV_PORTS_MODE="open"; [[ "$ACTION" == "apply" ]] && ACTION="dev-only"; shift ;;
        --close-dev)         DEV_PORTS_MODE="close"; ACTION="dev-only"; shift ;;
        --cockpit)           COCKPIT_MODE="open"; [[ "$ACTION" == "apply" ]] && ACTION="cockpit-only"; shift ;;
        --close-cockpit)     COCKPIT_MODE="close"; ACTION="cockpit-only"; shift ;;
        --public-mode)       ACTION="switch-public"; shift ;;
        --home-mode)         ACTION="switch-home"; shift ;;
        --private-dns)       PRIVATE_DNS=true; shift ;;
        -h|--help)           show_help; exit 0 ;;
        *) log_err "Opción desconocida: $1"; show_help; exit 1 ;;
    esac
done

case "$ACTION" in
    status)
        show_status
        exit 0
        ;;
    dev-only)
        manage_dev_ports "$DEV_PORTS_MODE"
        echo ""
        show_status
        exit 0
        ;;
    cockpit-only)
        manage_cockpit_port "$COCKPIT_MODE"
        echo ""
        show_status
        exit 0
        ;;
    switch-public)
        switch_laptop_zone "public"
        echo ""
        show_status
        exit 0
        ;;
    switch-home)
        switch_laptop_zone "home"
        echo ""
        show_status
        exit 0
        ;;
esac

require_privilege

echo -e "${BOLD}======================================================================${NC}"
echo -e "  🛡️  ${BOLD}ENDURECIENDO SEGURIDAD, RED Y FIREWALLD - CACHYOS WORKSTATION${NC}"
echo -e "  💻 HP ProBook 455 G10 (AMD Ryzen 7 7730U | GNOME Wayland | Podman & KVM)"
echo -e "${BOLD}======================================================================${NC}"

# ------------------------------------------------------------------------------
# PASO 1: TRANSICIÓN LIMPIA DESDE UFW (CACHYOS DEFAULT) A FIREWALLD EXCLUSIVO
# ------------------------------------------------------------------------------
log_section "1. Configurando Firewalld Exclusivo (nftables) y Neutralizando UFW"

if [[ "$NO_INSTALL" == false ]]; then
    if ! pacman -Q firewalld &>/dev/null; then
        log_info "Instalando paquete 'firewalld' desde repositorios optimizados CachyOS..."
        $SUDO pacman -S --needed --noconfirm firewalld
    else
        log_ok "Paquete 'firewalld' ya instalado."
    fi
fi

# CachyOS instala 'ufw' por defecto en su imagen base: limpiar sus cadenas del kernel y enmascarar
if command -v ufw &>/dev/null; then
    log_info "Limpiando reglas activas de UFW en el kernel..."
    $SUDO ufw --force disable >/dev/null 2>&1 || true
fi

if has_systemd; then
    $SUDO systemctl disable --now ufw.service >/dev/null 2>&1 || true
    $SUDO systemctl mask ufw.service >/dev/null 2>&1 || true
fi

if [[ "$PURGE_UFW" == true && "$NO_INSTALL" == false ]]; then
    if pacman -Q ufw &>/dev/null; then
        log_info "Opción --purge-ufw activa: desinstalando ufw y complementos..."
        $SUDO systemctl unmask ufw.service >/dev/null 2>&1 || true
        for upkg in ufw-extras gufw ufw; do
            pacman -Q "$upkg" &>/dev/null && $SUDO pacman -Rns --noconfirm "$upkg" || true
        done
        $SUDO systemctl mask ufw.service >/dev/null 2>&1 || true
        log_ok "UFW desinstalado completamente del sistema."
    fi
fi

# Asegurar backend nftables y filtro anti-spoofing IPv6 en modo 'loose':
# el modo estricto por defecto puede descartar tráfico legítimo cuando el portátil
# usa a la vez Wi-Fi (MT7922) y Ethernet del dock USB-C o una VPN WireGuard.
if [[ -f /etc/firewalld/firewalld.conf ]]; then
    if grep -Eq "^FirewallBackend=" /etc/firewalld/firewalld.conf; then
        $SUDO sed -i 's/^FirewallBackend=.*/FirewallBackend=nftables/' /etc/firewalld/firewalld.conf
    fi
    if grep -Eq "^IPv6_rpfilter=" /etc/firewalld/firewalld.conf; then
        $SUDO sed -i 's/^IPv6_rpfilter=.*/IPv6_rpfilter=loose/' /etc/firewalld/firewalld.conf
    else
        echo "IPv6_rpfilter=loose" | $SUDO tee -a /etc/firewalld/firewalld.conf >/dev/null
    fi
fi

if has_systemd; then
    $SUDO systemctl unmask firewalld.service >/dev/null 2>&1 || true
    $SUDO systemctl enable --now firewalld.service
    log_ok "Firewalld activo con backend nftables (UFW neutralizado y enmascarado)."
fi

# ------------------------------------------------------------------------------
# PASO 2: ZONAS INTELIGENTES DE FIREWALLD ('home' vs 'public' + Podman + KVM)
# ------------------------------------------------------------------------------
log_section "2. Configurando Perfiles de Zona ('home' / 'public') y Redes Virtuales"

if has_systemd && command -v firewall-cmd &>/dev/null && systemctl is-active --quiet firewalld.service 2>/dev/null; then
    # 2.1. Zona 'home' (Estación de trabajo en red doméstica/estudio de confianza)
    log_info "Configurando zona 'home' (GSConnect, mDNS, impresora HP IPP, LocalSend, SSH y NAT)..."
    if firewall-cmd --get-services 2>/dev/null | grep -qw "kdeconnect"; then
        $SUDO firewall-cmd --permanent --zone=home --add-service=kdeconnect >/dev/null 2>&1 || true
    else
        $SUDO firewall-cmd --permanent --zone=home --add-port=1714-1764/tcp >/dev/null 2>&1 || true
        $SUDO firewall-cmd --permanent --zone=home --add-port=1714-1764/udp >/dev/null 2>&1 || true
    fi
    $SUDO firewall-cmd --permanent --zone=home --add-service=mdns >/dev/null 2>&1 || true
    $SUDO firewall-cmd --permanent --zone=home --add-service=ipp-client >/dev/null 2>&1 || true
    $SUDO firewall-cmd --permanent --zone=home --add-service=samba-client >/dev/null 2>&1 || true
    $SUDO firewall-cmd --permanent --zone=home --add-masquerade >/dev/null 2>&1 || true

    # SSH: solo se abre si el servidor sshd está habilitado (la zona 'home' lo trae abierto de fábrica)
    if systemctl is-enabled --quiet sshd.service 2>/dev/null; then
        $SUDO firewall-cmd --permanent --zone=home --add-service=ssh >/dev/null 2>&1 || true
    else
        $SUDO firewall-cmd --permanent --zone=home --remove-service=ssh >/dev/null 2>&1 || true
        log_info "sshd no está habilitado: puerto 22 cerrado (se abrirá al re-ejecutar si activas sshd)."
    fi

    # LocalSend (53317 TCP/UDP): solo si la aplicación está instalada (Pacman/AUR o Flatpak)
    if pacman -Qq 2>/dev/null | grep -qx -E "localsend(-bin)?" || \
       (command -v flatpak &>/dev/null && flatpak info org.localsend.localsend_app &>/dev/null) || \
       (command -v flatpak &>/dev/null && flatpak --user info org.localsend.localsend_app &>/dev/null); then
        $SUDO firewall-cmd --permanent --zone=home --add-port=53317/tcp >/dev/null 2>&1 || true
        $SUDO firewall-cmd --permanent --zone=home --add-port=53317/udp >/dev/null 2>&1 || true
    else
        $SUDO firewall-cmd --permanent --zone=home --remove-port=53317/tcp >/dev/null 2>&1 || true
        $SUDO firewall-cmd --permanent --zone=home --remove-port=53317/udp >/dev/null 2>&1 || true
    fi

    # 2.2. Zona 'public' (Blindada para Wi-Fi públicas / viaje, conservando NAT saliente para Podman/KVM)
    log_info "Endureciendo zona 'public' para redes Wi-Fi externas (sin puertos locales expuestos)..."
    for svc in kdeconnect samba-client ipp-client cockpit ssh; do
        $SUDO firewall-cmd --permanent --zone=public --remove-service="$svc" >/dev/null 2>&1 || true
    done
    $SUDO firewall-cmd --permanent --zone=public --remove-port=53317/tcp >/dev/null 2>&1 || true
    $SUDO firewall-cmd --permanent --zone=public --remove-port=53317/udp >/dev/null 2>&1 || true
    $SUDO firewall-cmd --permanent --zone=public --add-masquerade >/dev/null 2>&1 || true

    # 2.3. Interfaces de Contenedores Podman y Máquinas Virtuales KVM (usando --change-interface para evitar ZONE_CONFLICT)
    log_info "Aislando interfaces virtuales de Podman ('trusted') y KVM/Libvirt ('libvirt')..."
    # podman0 = bridge por defecto de netavark (Podman 5 rootful). En rootless se usa 'pasta'
    # y los puertos publicados quedan sujetos a la zona de la red física (home/public).
    $SUDO firewall-cmd --permanent --zone=trusted --change-interface=podman0 >/dev/null 2>&1 || true
    $SUDO firewall-cmd --permanent --zone=trusted --change-interface=podman+ >/dev/null 2>&1 || true
    $SUDO firewall-cmd --permanent --zone=trusted --change-interface=cni-podman+ >/dev/null 2>&1 || true

    if firewall-cmd --get-zones 2>/dev/null | grep -qw "libvirt"; then
        $SUDO firewall-cmd --permanent --zone=trusted --remove-interface=virbr0 >/dev/null 2>&1 || true
        $SUDO firewall-cmd --permanent --zone=trusted --remove-interface=virbr+ >/dev/null 2>&1 || true
        $SUDO firewall-cmd --permanent --zone=libvirt --change-interface=virbr0 >/dev/null 2>&1 || true
        $SUDO firewall-cmd --permanent --zone=libvirt --change-interface=virbr+ >/dev/null 2>&1 || true
        $SUDO firewall-cmd --permanent --zone=libvirt --add-forward >/dev/null 2>&1 || true
    else
        $SUDO firewall-cmd --permanent --zone=trusted --change-interface=virbr0 >/dev/null 2>&1 || true
        $SUDO firewall-cmd --permanent --zone=trusted --change-interface=virbr+ >/dev/null 2>&1 || true
    fi

    # Establecer 'home' como zona predeterminada de la estación si aún estaba en el 'public' inicial de fábrica
    CUR_DEF_ZONE=$(firewall-cmd --get-default-zone 2>/dev/null || echo "public")
    if [[ "$CUR_DEF_ZONE" == "public" ]]; then
        $SUDO firewall-cmd --set-default-zone=home >/dev/null 2>&1 || true
    fi

    $SUDO firewall-cmd --reload >/dev/null
    log_ok "Zonas de Firewalld aplicadas (predeterminada: 'home'; modo viaje disponible con --public-mode)."
fi

# ------------------------------------------------------------------------------
# PASO 3: PRIVACIDAD WI-FI (MAC RANDOMIZATION) EN NETWORKMANAGER
# ------------------------------------------------------------------------------
log_section "3. Configurando Privacidad Wi-Fi (MAC Randomization MediaTek MT7922)"

if [[ -d /etc/NetworkManager ]]; then
    $SUDO mkdir -p "$NM_CONF_DIR"
    # Se fusiona limpiamente con 99-wifi-powersave.conf sin alterar wifi.powersave = 2
    $SUDO tee "$NM_MAC_FILE" > /dev/null <<'EOF'
# ==============================================================================
# Privacidad Wi-Fi para Portátil HP ProBook 455 G10 (CachyOS Workstation)
# - Aleatoriza la MAC física en todos los escaneos Wi-Fi pasivos/activos.
# - Genera una MAC aleatoria única pero estable por cada red Wi-Fi (preserva DHCP/portales).
# ==============================================================================
[device]
wifi.scan-rand-mac-address=yes

[connection]
wifi.cloned-mac-address=stable
ethernet.cloned-mac-address=preserve
EOF
    $SUDO chmod 0644 "$NM_MAC_FILE"
    if has_systemd && systemctl is-active --quiet NetworkManager.service 2>/dev/null; then
        $SUDO nmcli general reload conf >/dev/null 2>&1 || true
    fi
    log_ok "Aleatorización de dirección MAC Wi-Fi configurada en $NM_MAC_FILE."
fi

# ------------------------------------------------------------------------------
# PASO 4: DNS-OVER-TLS OPORTUNISTA Y COEXISTENCIA LIMPIA CON AVAHI (5353/UDP)
# ------------------------------------------------------------------------------
log_section "4. Configurando DNS-over-TLS en systemd-resolved"

# Si Avahi está instalado (usado por GNOME, GSConnect e impresora HP LaserJet),
# desactivar el listener mDNS duplicado de systemd-resolved para evitar colisión en 5353/UDP.
MDNS_SETTING="yes"
if pacman -Q avahi &>/dev/null || (has_systemd && systemctl is-enabled --quiet avahi-daemon.service 2>/dev/null); then
    MDNS_SETTING="no"
fi

$SUDO mkdir -p "$RESOLVED_DROPIN_DIR"
$SUDO tee "$RESOLVED_DROPIN_FILE" > /dev/null <<EOF
# ==============================================================================
# DNS-over-TLS y Mitigación de Spoofing LAN - CachyOS Workstation
# - DNSOverTLS=opportunistic : Cifra consultas DNS sin bloquear portales cautivos Wi-Fi.
# - DNSSEC=no                : Evita falsos fallos en routers domésticos y hoteles.
# - LLMNR=no                 : Cierra vector de envenenamiento LLMNR en redes locales.
# - MulticastDNS=${MDNS_SETTING}          : Cede 5353/UDP a avahi-daemon cuando Avahi está instalado.
# ==============================================================================
[Resolve]
DNSOverTLS=opportunistic
DNSSEC=no
LLMNR=no
MulticastDNS=${MDNS_SETTING}
FallbackDNS=1.1.1.1#cloudflare-dns.com 9.9.9.9#dns.quad9.net 1.0.0.1#cloudflare-dns.com 2606:4700:4700::1111#cloudflare-dns.com 2620:fe::fe#dns.quad9.net
EOF

# --private-dns: los routers domésticos no soportan DoT, así que en modo oportunista el DNS
# sigue yendo en claro. Con DNS global + Domains=~. todas las consultas van cifradas a
# Cloudflare/Quad9 (si un portal cautivo bloquea el 853/TCP, se degrada a 53 y sigue funcionando).
# Contrapartida: dejan de resolverse nombres locales del router (*.home, *.lan); *.local (Avahi) sigue OK.
if [[ "$PRIVATE_DNS" == true ]]; then
    $SUDO tee -a "$RESOLVED_DROPIN_FILE" > /dev/null <<'EOF'
DNS=1.1.1.1#cloudflare-dns.com 9.9.9.9#dns.quad9.net 2606:4700:4700::1111#cloudflare-dns.com 2620:fe::fe#dns.quad9.net
Domains=~.
EOF
    log_ok "DNS privado activado: todas las consultas DNS se cifran mediante DoT (Cloudflare / Quad9)."
fi
$SUDO chmod 0644 "$RESOLVED_DROPIN_FILE"

if has_systemd; then
    $SUDO systemctl enable --now systemd-resolved.service >/dev/null 2>&1 || true
    $SUDO systemctl reload-or-restart systemd-resolved.service >/dev/null 2>&1 || true
    log_ok "systemd-resolved activo con DNS-over-TLS oportunista y LLMNR deshabilitado (MulticastDNS=${MDNS_SETTING})."
fi

# ------------------------------------------------------------------------------
# PASO 5: ENDURECIMIENTO DE KERNEL SYSCTL (CACHYOS 7.x + PODMAN + KVM + IPv6)
# ------------------------------------------------------------------------------
log_section "5. Aplicando Endurecimiento de Kernel Sysctl ($SYSCTL_SEC_FILE)"

$SUDO mkdir -p /etc/sysctl.d
$SUDO tee "$SYSCTL_SEC_FILE" > /dev/null <<'EOF'
# ==============================================================================
#  Endurecimiento de Seguridad, Privacidad IPv6 y Soporte Podman/KVM
#  CachyOS Workstation - HP ProBook 455 G10 (AMD Ryzen 7 7730U / Kernel 7.x)
# ==============================================================================

# 1. Soporte Podman Rootless (puertos HTTP/HTTPS 80/443, ping ICMP y namespaces)
net.ipv4.ip_unprivileged_port_start = 80
-net.ipv4.ping_group_range = 0 2147483647
-kernel.unprivileged_userns_clone = 1

# 2. Enrutamiento IPv4 para contenedores Podman y máquinas virtuales KVM (virbr0 NAT).
#    El reenvío IPv6 NO se fuerza: la red 'default' de libvirt es solo IPv4 y activar
#    net.ipv6.conf.all.forwarding convierte el portátil en router IPv6 (ignora RAs).
#    Libvirt lo activa por sí mismo si algún día defines una red virtual con IPv6.
net.ipv4.ip_forward = 1

# 3. Privacidad IPv6 (RFC 4941): direcciones temporales para conexiones salientes
net.ipv6.conf.all.use_tempaddr = 2
net.ipv6.conf.default.use_tempaddr = 2
-net.ipv6.conf.*.use_tempaddr = 2

# 4. Anti-Spoofing RFC 3704 en modo Loose (2): protege contra IPs falsas sin romper
#    multi-homing (Wi-Fi + Dock USB-C Ethernet), VPNs (WireGuard) ni puentes virtuales
net.ipv4.conf.default.rp_filter = 2
net.ipv4.conf.all.rp_filter = 2
-net.ipv4.conf.*.rp_filter = 2

# 5. Protección TCP/ICMP contra SYN Flood, TIME-WAIT assassination, Redirects y Source Routing
net.ipv4.tcp_syncookies = 1
net.ipv4.tcp_rfc1337 = 1
net.ipv4.conf.all.accept_source_route = 0
net.ipv4.conf.default.accept_source_route = 0
net.ipv6.conf.all.accept_source_route = 0
net.ipv6.conf.default.accept_source_route = 0
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.conf.all.secure_redirects = 0
net.ipv4.conf.default.secure_redirects = 0
net.ipv6.conf.all.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0

# 6. Protección VFS contra ataques de enlaces simbólicos/duros y FIFOs en /tmp
fs.protected_hardlinks = 1
fs.protected_symlinks = 1
fs.protected_regular = 2
fs.protected_fifos = 2

# 7. Endurecimiento de memoria del Kernel, ptrace (compatible con GDB/IDEs) y eBPF
kernel.kptr_restrict = 2
kernel.dmesg_restrict = 1
-kernel.yama.ptrace_scope = 1
-kernel.unprivileged_bpf_disabled = 1
EOF
$SUDO chmod 0644 "$SYSCTL_SEC_FILE"

# Usar systemd-sysctl para procesar comodines (conf.*.) y prefijos tolerantes (-)
if [[ -x /usr/lib/systemd/systemd-sysctl ]]; then
    $SUDO /usr/lib/systemd/systemd-sysctl "$SYSCTL_SEC_FILE" >/dev/null 2>&1 || true
else
    $SUDO sysctl --system >/dev/null 2>&1 || true
fi
log_ok "Parámetros de seguridad del Kernel aplicados en caliente."

# ------------------------------------------------------------------------------
# PASO 6: AUDITORÍA DE PERMISOS CRÍTICOS DEL SISTEMA Y CLAVES SSH
# ------------------------------------------------------------------------------
log_section "6. Verificando Permisos de Directorios Sensibles (/root y ~/.ssh)"

[[ -d /root ]] && $SUDO chmod 0700 /root 2>/dev/null || true

if [[ -d "$USER_HOME/.ssh" ]]; then
    chmod 0700 "$USER_HOME/.ssh" 2>/dev/null || $SUDO chmod 0700 "$USER_HOME/.ssh" 2>/dev/null || true
    find "$USER_HOME/.ssh" -maxdepth 1 -type f -name "id_*" ! -name "*.pub" -exec chmod 0600 {} + 2>/dev/null || true
    find "$USER_HOME/.ssh" -maxdepth 1 -type f -name "*.pub" -exec chmod 0644 {} + 2>/dev/null || true
    log_ok "Permisos de /root (0700) y $USER_HOME/.ssh verificados."
else
    log_ok "Permisos de /root (0700) verificados."
fi

echo ""
show_status
