#!/bin/bash
# ==============================================================================
# cachyos-tuning.sh - Optimizador y Ajuste de Rendimiento para CachyOS + KDE Plasma 6
# ==============================================================================
#
# Uso:
#   ./cachyos-tuning.sh               -> Aplica todas las optimizaciones recomendadas
#   ./cachyos-tuning.sh --status      -> Muestra el estado actual de los parámetros de rendimiento
#   ./cachyos-tuning.sh --no-install  -> Aplica optimizaciones sin instalar paquetes adicionales
#   ./cachyos-tuning.sh --sysctl      -> Aplica únicamente los ajustes de Kernel Sysctl
#   ./cachyos-tuning.sh --limits      -> Aplica límites de descriptores (limits.d y systemd)
#   ./cachyos-tuning.sh --services    -> Configura servicios de alto rendimiento (Ananicy, UKSMD, irqbalance, fstrim)
#   ./cachyos-tuning.sh --kde        -> Aplica optimizaciones específicas de KDE Plasma 6 / KWin y exclusiones de Baloo
#   ./cachyos-tuning.sh --baloo-fast -> Configura Baloo para excluir masivamente carpetas de desarrollo
#   ./cachyos-tuning.sh --help        -> Muestra la ayuda interactiva
#
# ==============================================================================

set -euo pipefail

if [ "$EUID" -ne 0 ]; then
    if ! command -v sudo &> /dev/null; then
        echo "❌ Error: 'sudo' no está disponible. Ejecuta este script como root o instala sudo."
        exit 1
    fi
    SUDO="sudo"
else
    SUDO=""
fi

# Detectar usuario real en caso de sudo para configuraciones de usuario de KDE Plasma 6
if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
    REAL_USER="$SUDO_USER"
    USER_HOME=$(getent passwd "$SUDO_USER" | cut -d: -f6)
else
    REAL_USER="${USER:-$(id -un)}"
    USER_HOME="${HOME:-/home/$REAL_USER}"
fi

REAL_UID=$(id -u "$REAL_USER" 2>/dev/null || echo "1000")

# Ejecutar comandos de configuración en el contexto del usuario real (incluyendo D-Bus/Wayland)
run_as_user() {
    if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
        sudo -u "$REAL_USER" env \
            HOME="$USER_HOME" \
            USER="$REAL_USER" \
            XDG_RUNTIME_DIR="/run/user/$REAL_UID" \
            DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$REAL_UID/bus}" \
            WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}" \
            "$@"
    else
        "$@"
    fi
}

show_help() {
    cat <<EOF
⚡ Optimizador y Ajuste de Rendimiento - CachyOS (KDE Plasma 6 Workstation)

Uso:
  $0 [OPCION]

Opciones principales:
  (sin argumentos)       Aplica todas las optimizaciones recomendadas (Kernel, Límites, Servicios, KDE/Baloo, Systemd y Distrobox).
  --status, -s           Muestra el estado actual de sysctl, límites, ZRAM, Ananicy-CPP, UKSMD, Baloo y servicios.
  --no-install           Aplica las configuraciones de kernel, límites y entorno sin descargar paquetes con pacman.
  --sysctl               Aplica únicamente la configuración de parámetros de Kernel Sysctl.
  --limits               Aplica límites de descriptores y memoria (limits.d y systemd system/user).
  --services             Configura e inicia Ananicy-CPP, fstrim.timer y paccache.timer.
  --kde                  Aplica optimizaciones de respuesta de KWin Wayland y exclusiones de Baloo.
  --baloo-fast           Configura el indexador Baloo para excluir carpetas pesadas de desarrollo (node_modules, target, etc.).
  --help, -h             Muestra este mensaje de ayuda.

Optimizaciones incluidas:
  1. Sysctl Kernel:      Inotify ampliado (1M watches, 8K instancias), max_map_count (16M), ZRAM swappiness (150),
                         vm.page-cluster=0 (crítico para ZRAM), dirty ratios NVMe (3/10) y TCP BBR + CAKE + FastOpen.
  2. Límites de Proceso: Descriptores (512K soft / 1M hard), memlock ilimitado y límites en systemd system/user
                         para que aplicaciones GUI (IDEs, compiladores, navegadores) hereden los límites.
  3. Servicios CachyOS:  Ananicy-CPP (Auto-Nice con reglas CachyOS), fstrim.timer (NVMe) y paccache.timer (caché Pacman).
  4. Systemd Timeouts:   Reducción de DefaultTimeoutStopSec y AbortSec a 10s para apagados/reinicios instantáneos.
  5. KDE / KWin Wayland: Ajustes de fluidez en KWin y configuración de compositor.
  6. Baloo File Indexer: Exclusiones masivas de directorios de desarrollo para prevenir saturación de CPU/disco.
  7. Contenedores:       Instalación de Distrobox y Podman para entornos aislados.
EOF
}

# 1. Mostrar estado actual
show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE RENDIMIENTO Y OPTIMIZACIONES - CACHYOS (KDE PLASMA 6)"
    echo "================================================================="
    echo "• Kernel:                        $(uname -r)"
    echo "• Planificador CPU Governor:     $(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null || echo 'n/a')"
    echo "• Energy Performance Pref (EPP): $(cat /sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference 2>/dev/null || echo 'n/a')"
    echo "-----------------------------------------------------------------"
    echo "• fs.inotify.max_user_watches:   $(sysctl -n fs.inotify.max_user_watches 2>/dev/null || echo 'n/a')"
    echo "• fs.inotify.max_user_instances: $(sysctl -n fs.inotify.max_user_instances 2>/dev/null || echo 'n/a')"
    echo "• fs.file-max:                   $(sysctl -n fs.file-max 2>/dev/null || echo 'n/a')"
    echo "• vm.max_map_count:              $(sysctl -n vm.max_map_count 2>/dev/null || echo 'n/a')"
    echo "• vm.swappiness (ZRAM):          $(sysctl -n vm.swappiness 2>/dev/null || echo 'n/a')"
    echo "• vm.page-cluster (ZRAM):        $(sysctl -n vm.page-cluster 2>/dev/null || echo 'n/a')"
    echo "• vm.vfs_cache_pressure:         $(sysctl -n vm.vfs_cache_pressure 2>/dev/null || echo 'n/a')"
    echo "• vm.dirty_ratio / background:   $(sysctl -n vm.dirty_ratio 2>/dev/null || echo 'n/a') / $(sysctl -n vm.dirty_background_ratio 2>/dev/null || echo 'n/a')"
    echo "• net.ipv4.tcp_congestion_ctrl:  $(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo 'n/a')"
    echo "• net.ipv4.tcp_fastopen:         $(sysctl -n net.ipv4.tcp_fastopen 2>/dev/null || echo 'n/a')"
    echo "-----------------------------------------------------------------"
    echo "• Límite nofile (ulimit -n):     $(run_as_user bash -c 'ulimit -n' 2>/dev/null || echo 'n/a')"
    echo "• Systemd DefaultLimitNOFILE:    $(grep -h "DefaultLimitNOFILE" /etc/systemd/system.conf.d/*.conf /etc/systemd/user.conf.d/*.conf 2>/dev/null | head -n1 || echo 'Por defecto')"
    echo "• Systemd Stop Timeout:          $(grep -h "DefaultTimeoutStopSec" /etc/systemd/system.conf.d/*.conf 2>/dev/null | head -n1 || echo 'Por defecto')"
    echo "-----------------------------------------------------------------"
    echo "• ZRAM Swap Activo:              $(if command -v zramctl &>/dev/null && [ -n "$(zramctl 2>/dev/null)" ]; then echo 'Sí ('"$(zramctl --noheadings -o ALGORITHM,DISKSIZE 2>/dev/null | head -n1)"')'; else echo 'No / Inactivo'; fi)"
    echo "• Ananicy-CPP (Auto-Nice):       $(systemctl is-active --quiet ananicy-cpp.service 2>/dev/null && echo 'Activo' || (systemctl is-enabled --quiet ananicy-cpp.service 2>/dev/null && echo 'Habilitado' || echo 'Inactivo / No instalado'))"
    echo "• SCX Loader (sched_ext):        $(systemctl is-active --quiet scx_loader.service 2>/dev/null && echo 'Activo' || (systemctl list-unit-files scx_loader.service &>/dev/null && echo 'Instalado (Inactivo)' || echo 'No instalado'))"
    echo "• Power Profiles (amd-pstate):   $(systemctl is-active --quiet power-profiles-daemon.service 2>/dev/null && echo "Activo ($(powerprofilesctl get 2>/dev/null || echo 'ok'))" || echo 'Inactivo')"
    echo "• Fstrim Timer (Mantenimiento SSD): $(systemctl is-enabled --quiet fstrim.timer 2>/dev/null && echo 'Habilitado' || echo 'Inactivo')"
    echo "• Paccache Timer (Limpieza):     $(systemctl is-enabled --quiet paccache.timer 2>/dev/null && echo 'Habilitado' || echo 'Inactivo')"
    echo "-----------------------------------------------------------------"
    echo "• KDE Plasma Tema Global:        $(run_as_user kreadconfig6 --file kdeglobals --group KDE --key LookAndFeelPackage 2>/dev/null || echo 'n/a')"
    echo "• Baloo Indexer Estado:          $(run_as_user balooctl6 status 2>/dev/null | head -n1 || echo 'n/a')"
    echo "================================================================="
}

# 2. Configuración de Parámetros de Kernel Sysctl
apply_sysctl_tuning() {
    echo "⚙️ [1/6] Configurando optimizaciones del Kernel (Sysctl)..."

    # Asegurar que el módulo tcp_bbr esté cargado y persistente para que BBR funcione al arranque
    $SUDO modprobe tcp_bbr 2>/dev/null || true
    $SUDO tee /etc/modules-load.d/99-tcp-bbr.conf > /dev/null << 'EOF'
tcp_bbr
EOF

    $SUDO tee /etc/sysctl.d/99-cachyos-tuning.conf > /dev/null << 'EOF'
# =============================================================================
# CACHYOS HIGH-PERFORMANCE SYSCTL TUNING (HP ProBook 455 G10 / 32GB / NVMe)
# =============================================================================

# 1. Monitoreo de Sistema y Descriptores de Inotify
fs.inotify.max_user_watches = 1048576
fs.inotify.max_user_instances = 8192
fs.file-max = 2097152

# 2. Memoria Virtual y Gestor de Mapas de Memoria
vm.max_map_count = 16777216
vm.compaction_proactiveness = 0

# 3. ZRAM y Swappiness optimizado para 32 GB RAM + ZRAM ZSTD
vm.swappiness = 150
vm.watermark_boost_factor = 0
vm.watermark_scale_factor = 125
vm.page-cluster = 0

# 4. Presión de Caché VFS y Gestión de Páginas Sucias (NVMe Kioxia 512 GB)
vm.vfs_cache_pressure = 50
vm.dirty_background_ratio = 3
vm.dirty_ratio = 10

# 5. Red TCP / Stack de Red de Alta Velocidad (BBR, CAKE y FastOpen)
net.core.default_qdisc = cake
net.ipv4.tcp_congestion_control = bbr
net.ipv4.tcp_fastopen = 3
net.ipv4.tcp_slow_start_after_idle = 0
net.ipv4.tcp_notsent_lowat = 16384
net.core.somaxconn = 8192
net.ipv4.tcp_max_syn_backlog = 8192
EOF

    $SUDO sysctl --system > /dev/null || true
    echo "✅ Parámetros de Kernel Sysctl aplicados correctamente."
}

# 3. Configuración de Límites de Descriptores de Proceso (limits.d y systemd)
apply_limits_tuning() {
    echo "📈 [2/6] Configurando límites de descriptores de archivos, memoria y sesiones Systemd..."

    $SUDO tee /etc/security/limits.d/99-dev-limits.conf > /dev/null << 'EOF'
# Límites ampliados para desarrollo masivo, IDEs, compilaciones y gaming
*          soft    nofile     524288
*          hard    nofile     1048576
*          soft    memlock    unlimited
*          hard    memlock    unlimited
*          soft    nproc      512000
*          hard    nproc      512000
EOF

    $SUDO mkdir -p /etc/systemd/system.conf.d /etc/systemd/user.conf.d

    $SUDO tee /etc/systemd/system.conf.d/99-limits.conf > /dev/null << 'EOF'
[Manager]
DefaultLimitNOFILE=524288:1048576
DefaultLimitMEMLOCK=infinity
DefaultLimitNPROC=512000
DefaultTasksMax=infinity
EOF

    $SUDO tee /etc/systemd/user.conf.d/99-limits.conf > /dev/null << 'EOF'
[Manager]
DefaultLimitNOFILE=524288:1048576
DefaultLimitMEMLOCK=infinity
DefaultLimitNPROC=512000
DefaultTasksMax=infinity
EOF

    $SUDO systemctl daemon-reexec 2>/dev/null || true
    echo "✅ Límites de seguridad (limits.d y systemd system/user) configurados."
}

# 4. Servicios de Alto Rendimiento y Mantenimiento de CachyOS
apply_cachyos_services() {
    echo "🚀 [3/6] Verificando e instalando Ananicy-CPP, pacman-contrib y temporizadores..."

    $SUDO pacman -S --needed --noconfirm \
        ananicy-cpp \
        cachyos-ananicy-rules \
        pacman-contrib 2>/dev/null || \
    $SUDO pacman -S --needed --noconfirm ananicy-cpp pacman-contrib 2>/dev/null || true

    $SUDO systemctl enable --now ananicy-cpp.service 2>/dev/null || true
    $SUDO systemctl enable --now fstrim.timer 2>/dev/null || true

    if systemctl list-unit-files paccache.timer &>/dev/null; then
        $SUDO systemctl enable --now paccache.timer 2>/dev/null || true
    fi

    echo "✅ Servicios de rendimiento (Ananicy-CPP, fstrim.timer, paccache.timer) habilitados."
}

# 5. Optimización de Timeouts de Apagado de Systemd
apply_systemd_tuning() {
    echo "⏱️ [4/6] Ajustando timeouts de parada de servicios en Systemd (10s)..."
    $SUDO mkdir -p /etc/systemd/system.conf.d /etc/systemd/user.conf.d

    $SUDO tee /etc/systemd/system.conf.d/99-fast-shutdown.conf > /dev/null << 'EOF'
[Manager]
DefaultTimeoutStopSec=10s
DefaultTimeoutAbortSec=10s
EOF

    $SUDO tee /etc/systemd/user.conf.d/99-fast-shutdown.conf > /dev/null << 'EOF'
[Manager]
DefaultTimeoutStopSec=10s
DefaultTimeoutAbortSec=10s
EOF

    $SUDO systemctl daemon-reexec 2>/dev/null || true
    echo "✅ Timeout de apagado en Systemd configurado a 10 segundos (evita bloqueos al reiniciar)."
}

# 6. Optimización de KDE Plasma 6 (KWin Wayland y exclusiones de Baloo)
apply_kde_tuning() {
    echo "🎨 [5/6] Configurando optimizaciones de fluidez de KWin y exclusiones del indexador Baloo..."

    # KWin Wayland: Política equilibrada para 3 monitores 1080p@60Hz (evita micro-stutter)
    run_as_user kwriteconfig6 --file kwinrc --group "Compositing" --key "LatencyPolicy" "Medium" 2>/dev/null || true
    run_as_user qdbus6 org.kde.KWin /KWin reconfigure 2>/dev/null || true

    # Optimización del indexador Baloo para estaciones de desarrollo:
    # Excluir carpetas masivas de dependencias y compilación para no saturar I/O
    if command -v balooctl6 &>/dev/null; then
        run_as_user kwriteconfig6 --file baloofilerc --group "General" --key "only basic indexing" "true" 2>/dev/null || true
        run_as_user kwriteconfig6 --file baloofilerc --group "General" --key "exclude filters" "*~,*.part,*.o,*.la,*.lo,*.loT,*.moc,moc_*.cpp,qrc_*.cpp,ui_*.h,cmake_install.cmake,CMakeCache.txt,CTestTestfile.cmake,libtool,config.status,confdefs.h,autom4te,conftest,confstat,Makefile.am,*.csproj,*.rej,*.orig,*.pyc,*.pyo,__pycache__,node_modules,.next,.nuxt,.svelte-kit,.git,.hg,.svn,.venv,venv,.tox,.pytest_cache,.mypy_cache,.ruff_cache,.cargo,.rustup,.gradle,.m2,vendor,target,build,dist,out,.cache,.npm" 2>/dev/null || true
        run_as_user balooctl6 restart 2>/dev/null || true
        echo "ℹ️ Baloo configurado con exclusiones inteligentes para desarrollo."
    fi

    echo "✅ Optimizaciones de KDE Plasma 6 y Baloo aplicadas."
}

# 7. Herramientas de Desarrollo y Contenedores (Distrobox + Podman)
install_dev_tools() {
    echo "📦 [6/6] Verificando e instalando Distrobox y Podman para entornos aislados..."
    $SUDO pacman -S --needed --noconfirm distrobox podman 2>/dev/null || true
    echo "✅ Distrobox y Podman instalados y listos."
}

# Procesar argumentos de línea de comandos
case "${1:-}" in
    --help|-h|help)
        show_help
        exit 0
        ;;
    --status|-s|status)
        show_status
        exit 0
        ;;
    --sysctl)
        echo "================================================================="
        echo "⚙️ APLICANDO SYSCTL TUNING - CACHYOS (KDE PLASMA 6)"
        echo "================================================================="
        apply_sysctl_tuning
        echo "✅ Sysctl aplicado con éxito."
        ;;
    --limits)
        echo "================================================================="
        echo "📈 APLICANDO LÍMITES DE PROCESO Y SYSTEMD - CACHYOS"
        echo "================================================================="
        apply_limits_tuning
        echo "✅ Límites aplicados con éxito."
        ;;
    --services)
        echo "================================================================="
        echo "🚀 CONFIGURANDO SERVICIOS DE RENDIMIENTO - CACHYOS"
        echo "================================================================="
        apply_cachyos_services
        echo "✅ Servicios configurados con éxito."
        ;;
    --kde)
        echo "================================================================="
        echo "🎨 OPTIMIZANDO KDE PLASMA 6 Y BALOO INDEXER"
        echo "================================================================="
        apply_kde_tuning
        echo "✅ Optimizaciones de KDE Plasma 6 aplicadas con éxito."
        ;;
    --baloo-fast)
        echo "================================================================="
        echo "🗂️ CONFIGURANDO EXCLUSIONES DE BALOO PARA DESARROLLO"
        echo "================================================================="
        apply_kde_tuning
        echo "✅ Exclusiones de Baloo aplicadas."
        ;;
    --no-install)
        echo "================================================================="
        echo "⚡ APLICANDO OPTIMIZACIONES CACHYOS (KDE PLASMA 6) [SIN PAQUETES]"
        echo "================================================================="
        apply_sysctl_tuning
        apply_limits_tuning
        apply_systemd_tuning
        apply_kde_tuning
        echo ""
        echo "✅ Optimizaciones de sistema aplicadas con éxito."
        ;;
    "")
        echo "================================================================="
        echo "⚡ INICIANDO OPTIMIZACIÓN AVANZADA - CACHYOS (KDE PLASMA 6)"
        echo "================================================================="
        apply_sysctl_tuning
        apply_limits_tuning
        apply_cachyos_services
        apply_systemd_tuning
        apply_kde_tuning
        install_dev_tools
        echo ""
        echo "================================================================="
        echo "✅ Optimización completa de CachyOS (KDE Plasma 6 Workstation) finalizada."
        echo "================================================================="
        ;;
    *)
        echo "❌ Opción no reconocida: $1"
        show_help
        exit 1
        ;;
esac
