#!/bin/bash
# =============================================================================
# podman-utils - CLI para gestión de proyectos y servicios Quadlets con Podman en CachyOS Workstation
# =============================================================================

set -euo pipefail

REAL_SCRIPT="$(readlink -f "${BASH_SOURCE[0]:-$0}")"
SCRIPT_DIR="$(cd "$(dirname "$REAL_SCRIPT")" && pwd)"
PODMAN_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TEMPLATES_DIR="$PODMAN_DIR/templates"
PROJECTS_DIR="$PODMAN_DIR/projects"
SERVICES_SHARED="$PODMAN_DIR/services-shared"
SYSTEMD_DIR="$HOME/.config/containers/systemd"
SYSTEMD_GLOBAL="$SYSTEMD_DIR/global"
SYSTEMD_USER_DIR="$HOME/.config/systemd/user"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

log_info()  { echo -e "${YELLOW}[INFO]${NC} $1"; }
log_ok()    { echo -e "${GREEN}[OK]${NC}   $1"; }
log_error() { echo -e "${RED}[ERR]${NC}  $1"; }
log_step()  { echo -e "${BLUE}>>${NC}    $1"; }

validate_project_name() {
    local project="${1:-}"
    if [[ ! "$project" =~ ^[a-z0-9][a-z0-9-]*$ ]]; then
        log_error "Nombre de proyecto inválido: '$project'."
        echo "  Usa únicamente minúsculas, números y guiones (ej: mi-api, app-v2)."
        exit 1
    fi
}

# =============================================================================
# CREATE
# =============================================================================
cmd_create() {
    local template="${1:-}"
    local project="${2:-}"

    if [ -z "$template" ] || [ -z "$project" ]; then
        echo "Uso: podman-utils create <template> <nombre-proyecto>"
        echo ""
        echo "Templates disponibles:"
        ls -1 "$TEMPLATES_DIR" 2>/dev/null | sed 's/^/  • /' || echo "  (ninguno)"
        exit 1
    fi

    validate_project_name "$project"

    local template_dir="$TEMPLATES_DIR/$template"
    if [ ! -d "$template_dir" ]; then
        log_error "El template '$template' no existe."
        echo "Templates disponibles:"
        ls -1 "$TEMPLATES_DIR" 2>/dev/null | sed 's/^/  • /'
        exit 1
    fi

    local project_dir="$PROJECTS_DIR/$project"
    if [ -d "$project_dir" ]; then
        log_error "El proyecto '$project' ya existe en $project_dir."
        exit 1
    fi

    log_step "Creando proyecto '$project' desde template '$template'..."

    mkdir -p "$project_dir"

    local project_upper
    project_upper=$(echo "$project" | tr '[:lower:]-' '[:upper:]_')
    local socket_path="/run/user/$(id -u)/podman/podman.sock"

    cp -a "$template_dir"/. "$project_dir"/
    if [ -f "$project_dir/.env.example" ]; then
        cp "$project_dir/.env.example" "$project_dir/.env"
    fi

    # Reemplazar placeholders en todos los archivos del proyecto (código, configs, quadlets)
    while IFS= read -r -d '' file; do
        sed -i "s/__PROJECT__/$project/g" "$file"
        sed -i "s/__PROJECT_UPPER__/$project_upper/g" "$file"
        sed -i "s|__PROJECT_DIR__|$project_dir|g" "$file"
        sed -i "s|__PODMAN_SOCKET__|$socket_path|g" "$file"
    done < <(find "$project_dir" -type f -print0)

    # Renombrar archivos con placeholder
    while IFS= read -r -d '' file; do
        mv "$file" "${file//__PROJECT__/$project}"
    done < <(find "$project_dir" -depth -name "*__PROJECT__*" -print0)

    # Asegurar que los archivos .container lleven el prefijo del proyecto
    for file in "$project_dir"/*.container; do
        [ -f "$file" ] || continue
        local fname
        fname="$(basename "$file")"
        if [[ "$fname" != "${project}-"* ]]; then
            mv "$file" "$project_dir/${project}-${fname}"
        fi
    done

    # Crear symlinks en systemd
    link_project_to_systemd "$project"

    systemctl --user daemon-reload 2>/dev/null || true

    echo ""
    log_ok "Proyecto '$project' creado exitosamente en: $project_dir"
    echo ""
    echo "Pasos recomendados:"
    echo "  1. Configura tus variables: nano $project_dir/.env"
    echo "  2. Inicia los servicios:    podman-utils start $project"
    echo "  3. Ver estado:              podman-utils status $project"
    echo "  4. Ver logs en vivo:        podman-utils logs $project"
    echo ""
}

# =============================================================================
# START / STOP / RESTART
# =============================================================================
cmd_start() {
    local project="${1:-}"
    [ -z "$project" ] && { log_error "Uso: podman-utils start <proyecto>"; exit 1; }

    local project_dir="$PROJECTS_DIR/$project"
    [ ! -d "$project_dir" ] && { log_error "El proyecto '$project' no existe en $PROJECTS_DIR."; exit 1; }

    log_step "Iniciando proyecto '$project' mediante systemd user..."
    systemctl --user daemon-reload

    if [ -f "$project_dir/${project}.target" ]; then
        systemctl --user start "${project}.target"
    else
        for c in "$project_dir"/*.container; do
            [ -f "$c" ] || continue
            local base
            base="$(basename "$c" .container)"
            systemctl --user start "${base}.service" 2>/dev/null || true
        done
    fi

    log_ok "Comando de inicio enviado para el proyecto '$project'."
    sleep 1
    cmd_status "$project"
}

cmd_stop() {
    local project="${1:-}"
    [ -z "$project" ] && { log_error "Uso: podman-utils stop <proyecto>"; exit 1; }

    log_step "Deteniendo proyecto '$project'..."
    systemctl --user stop "${project}.target" 2>/dev/null || true

    for c in "$PROJECTS_DIR/$project"/*.container; do
        [ -f "$c" ] || continue
        local base
        base="$(basename "$c" .container)"
        systemctl --user stop "${base}.service" 2>/dev/null || true
    done
    systemctl --user stop "${project}-network.service" 2>/dev/null || true

    log_ok "Proyecto '$project' detenido."
}

cmd_restart() {
    local project="${1:-}"
    [ -z "$project" ] && { log_error "Uso: podman-utils restart <proyecto>"; exit 1; }

    cmd_stop "$project"
    sleep 1
    cmd_start "$project"
}

cmd_enable() {
    local project="${1:-}"
    [ -z "$project" ] && { log_error "Uso: podman-utils enable <proyecto>"; exit 1; }
    [ ! -d "$PROJECTS_DIR/$project" ] && { log_error "El proyecto '$project' no existe."; exit 1; }

    link_project_to_systemd "$project"
    systemctl --user daemon-reload
    systemctl --user enable "${project}.target"
    log_ok "Autoinicio habilitado para '$project' (${project}.target en default.target)."
}

cmd_disable() {
    local project="${1:-}"
    [ -z "$project" ] && { log_error "Uso: podman-utils disable <proyecto>"; exit 1; }

    systemctl --user disable "${project}.target" 2>/dev/null || true
    log_ok "Autoinicio deshabilitado para '$project'."
}

# =============================================================================
# LOGS
# =============================================================================
cmd_logs() {
    local project="${1:-}"
    local service="${2:-}"
    [ -z "$project" ] && { log_error "Uso: podman-utils logs <proyecto> [servicio]"; exit 1; }

    if [ -n "$service" ]; then
        if [[ "$service" == "${project}-"* ]]; then
            journalctl --user -u "${service}.service" -f --no-pager
        else
            journalctl --user -u "${project}-${service}.service" -f --no-pager
        fi
    else
        journalctl --user -u "${project}-*.service" -f --no-pager
    fi
}

# =============================================================================
# STATUS
# =============================================================================
cmd_status() {
    local project="${1:-}"
    [ -z "$project" ] && { log_error "Uso: podman-utils status <proyecto>"; exit 1; }

    echo ""
    echo -e "${CYAN}=================================================================${NC}"
    echo -e "${CYAN}📊 ESTADO DEL PROYECTO: $project${NC}"
    echo -e "${CYAN}=================================================================${NC}"
    echo ""
    echo "• Unidades Systemd asociadas:"
    systemctl --user list-units "${project}.target" "${project}-*" --all --no-pager 2>/dev/null || echo "  (Ninguna unidad registrada)"
    echo ""
    echo "• Contenedores Podman asociados (activos y detenidos):"
    podman ps -a --filter "name=^/?${project}-" --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}" 2>/dev/null || echo "  (Sin contenedores)"
    echo ""
}

# =============================================================================
# DESTROY
# =============================================================================
remove_project_symlinks() {
    local project="$1"
    rm -f "$SYSTEMD_DIR/${project}.network" "$SYSTEMD_DIR/${project}.volume" "$SYSTEMD_DIR/${project}.container" 2>/dev/null || true
    rm -f "$SYSTEMD_DIR/${project}-"*.container "$SYSTEMD_DIR/${project}-"*.network "$SYSTEMD_DIR/${project}-"*.volume 2>/dev/null || true
    rm -f "$SYSTEMD_USER_DIR/${project}.target" 2>/dev/null || true
}

cmd_destroy() {
    local project="${1:-}"
    [ -z "$project" ] && { log_error "Uso: podman-utils destroy <proyecto>"; exit 1; }
    validate_project_name "$project"

    local project_dir="$PROJECTS_DIR/$project"
    if [ ! -d "$project_dir" ]; then
        log_error "El proyecto '$project' no existe."
        exit 1
    fi

    log_step "Deteniendo servicios asociados a '$project'..."
    systemctl --user disable "${project}.target" 2>/dev/null || true
    cmd_stop "$project" 2>/dev/null || true

    log_step "Eliminando symlinks de systemd en ~/.config/containers/systemd/ y ~/.config/systemd/user/..."
    remove_project_symlinks "$project"

    log_step "Eliminando contenedores de Podman del proyecto '$project'..."
    local cname
    while IFS= read -r cname; do
        [ -n "$cname" ] && podman rm -f "$cname" 2>/dev/null || true
    done < <(podman ps -a --format '{{.Names}}' 2>/dev/null | grep -E "^${project}-" || true)

    log_step "Eliminando volúmenes dedicados del proyecto '$project'..."
    local vname
    while IFS= read -r vname; do
        [ -n "$vname" ] && podman volume rm "$vname" 2>/dev/null || true
    done < <(podman volume ls --format '{{.Name}}' 2>/dev/null | grep -E "^(systemd-)?${project}(-[a-z0-9_-]+)?$" | grep -E "^(systemd-)?${project}(-pg-data|-redis-data|-pip-cache|-data|$)" || true)

    log_step "Eliminando red del proyecto..."
    podman network rm "${project}-net" "systemd-${project}" "$project" 2>/dev/null || true

    log_step "Eliminando directorio del proyecto en $project_dir..."
    rm -rf "$project_dir"

    systemctl --user daemon-reload 2>/dev/null || true

    log_ok "Proyecto '$project' eliminado completamente."
}

# =============================================================================
# LINK / UNLINK
# =============================================================================
link_project_to_systemd() {
    local project="${1:-}"
    local project_dir="$PROJECTS_DIR/$project"

    [ -z "$project" ] && return 1
    [ ! -d "$project_dir" ] && return 1

    mkdir -p "$SYSTEMD_DIR" "$SYSTEMD_USER_DIR"

    for file in "$project_dir"/*.container "$project_dir"/*.network "$project_dir"/*.volume; do
        [ -f "$file" ] || continue
        local basename
        basename="$(basename "$file")"
        if [[ "$basename" == *.container ]] && [[ "$basename" != "${project}-"* ]]; then
            ln -sf "$file" "$SYSTEMD_DIR/${project}-${basename}"
        else
            ln -sf "$file" "$SYSTEMD_DIR/$basename"
        fi
    done

    # Los archivos .target son unidades nativas de systemd (systemd user search path)
    for file in "$project_dir"/*.target; do
        [ -f "$file" ] || continue
        ln -sf "$file" "$SYSTEMD_USER_DIR/$(basename "$file")"
    done
}

cmd_link() {
    local project="${1:-}"
    [ -z "$project" ] && { log_error "Uso: podman-utils link <proyecto>"; exit 1; }

    link_project_to_systemd "$project"
    systemctl --user daemon-reload
    log_ok "Proyecto '$project' enlazado a ~/.config/containers/systemd/ y ~/.config/systemd/user/."
}

cmd_unlink() {
    local project="${1:-}"
    [ -z "$project" ] && { log_error "Uso: podman-utils unlink <proyecto>"; exit 1; }

    systemctl --user disable "${project}.target" 2>/dev/null || true
    remove_project_symlinks "$project"
    systemctl --user daemon-reload
    log_ok "Proyecto '$project' desenlazado de systemd."
}

# =============================================================================
# GLOBAL SHARED SERVICES
# =============================================================================
cmd_install_global() {
    local service="${1:-}"
    [ -z "$service" ] && { log_error "Uso: podman-utils install-global <servicio|all>"; exit 1; }

    mkdir -p "$SYSTEMD_GLOBAL"
    local socket_path="/run/user/$(id -u)/podman/podman.sock"

    if [ "$service" = "all" ]; then
        log_step "Instalando todos los servicios compartidos..."
        for file in "$SERVICES_SHARED"/*; do
            [ -f "$file" ] || continue
            local bname
            bname="$(basename "$file")"
            if grep -q "__PODMAN_SOCKET__" "$file" 2>/dev/null; then
                sed "s|__PODMAN_SOCKET__|$socket_path|g" "$file" > "$SYSTEMD_GLOBAL/$bname"
            else
                cp "$file" "$SYSTEMD_GLOBAL/$bname"
            fi
            log_ok "  $bname -> ~/.config/containers/systemd/global/"
        done
        systemctl --user daemon-reload
        log_ok "Todos los servicios compartidos han sido instalados."
        return 0
    fi

    local container_file="$SERVICES_SHARED/${service}.container"

    if [ ! -f "$container_file" ]; then
        log_error "El servicio '$service' no existe en $SERVICES_SHARED."
        echo "Servicios compartidos disponibles:"
        ls -1 "$SERVICES_SHARED"/*.container 2>/dev/null | xargs -n1 basename | sed 's/\.container$//' | sed 's/^/  • /'
        echo "  • all (Instala todos los servicios y recursos)"
        exit 1
    fi

    log_step "Instalando servicio compartido '$service' y recursos asociados..."

    # Copiar .container
    local target="$SYSTEMD_GLOBAL/${service}.container"
    if grep -q "__PODMAN_SOCKET__" "$container_file" 2>/dev/null; then
        sed "s|__PODMAN_SOCKET__|$socket_path|g" "$container_file" > "$target"
    else
        cp "$container_file" "$target"
    fi
    log_ok "  ${service}.container instalado."

    # Copiar volumen companion si existe (ej. service-data.volume o service*.volume)
    for companion in "$SERVICES_SHARED/${service}"*.volume "$SERVICES_SHARED/${service}"*.network; do
        if [ -f "$companion" ]; then
            local comp_name
            comp_name="$(basename "$companion")"
            cp "$companion" "$SYSTEMD_GLOBAL/$comp_name"
            log_ok "  $comp_name instalado."
        fi
    done

    # Si es traefik, copiar red proxy-net y traefik-config.volume
    if [ "$service" = "traefik" ]; then
        [ -f "$SERVICES_SHARED/proxy-net.network" ] && cp "$SERVICES_SHARED/proxy-net.network" "$SYSTEMD_GLOBAL/proxy-net.network"
        [ -f "$SERVICES_SHARED/traefik-config.volume" ] && cp "$SERVICES_SHARED/traefik-config.volume" "$SYSTEMD_GLOBAL/traefik-config.volume"
    fi

    systemctl --user daemon-reload
    log_ok "Servicio global '$service' instalado en ~/.config/containers/systemd/global/."
    echo "  Para iniciar: systemctl --user start ${service}.service"
}

cmd_uninstall_global() {
    local service="${1:-}"
    [ -z "$service" ] && { log_error "Uso: podman-utils uninstall-global <servicio|all>"; exit 1; }

    if [ "$service" = "all" ]; then
        log_step "Desinstalando todos los servicios compartidos..."
        for file in "$SYSTEMD_GLOBAL"/*.container; do
            [ -f "$file" ] || continue
            systemctl --user stop "$(basename "$file" .container).service" 2>/dev/null || true
        done
        for file in "$SYSTEMD_GLOBAL"/*.volume; do
            [ -f "$file" ] || continue
            systemctl --user stop "$(basename "$file" .volume)-volume.service" 2>/dev/null || true
        done
        for file in "$SYSTEMD_GLOBAL"/*.network; do
            [ -f "$file" ] || continue
            systemctl --user stop "$(basename "$file" .network)-network.service" 2>/dev/null || true
        done
        find "$SYSTEMD_GLOBAL" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null || true
        systemctl --user daemon-reload
        log_ok "Todos los servicios globales han sido desinstalados."
        return 0
    fi

    systemctl --user stop "${service}.service" 2>/dev/null || true
    for vol in "$SYSTEMD_GLOBAL/${service}"*.volume; do
        [ -f "$vol" ] || continue
        systemctl --user stop "$(basename "$vol" .volume)-volume.service" 2>/dev/null || true
    done
    rm -f "$SYSTEMD_GLOBAL/${service}.container" "$SYSTEMD_GLOBAL/${service}-"*.volume "$SYSTEMD_GLOBAL/${service}-"*.network 2>/dev/null || true
    if [ "$service" = "traefik" ]; then
        systemctl --user stop "traefik-config-volume.service" "proxy-net-network.service" 2>/dev/null || true
        rm -f "$SYSTEMD_GLOBAL/traefik-config.volume" "$SYSTEMD_GLOBAL/proxy-net.network" 2>/dev/null || true
    fi
    systemctl --user daemon-reload
    log_ok "Servicio global '$service' desinstalado."
}

cmd_global_status() {
    echo "================================================================="
    echo "🌐 SERVICIOS GLOBALES COMPARTIDOS (~/.config/containers/systemd/global)"
    echo "================================================================="
    if [ ! -d "$SYSTEMD_GLOBAL" ] || [ -z "$(find "$SYSTEMD_GLOBAL" -maxdepth 1 -name '*.container' 2>/dev/null)" ]; then
        echo "  (Ningún servicio global instalado. Usa: podman-utils install-global <servicio|all>)"
        echo "  Disponibles en repositorio:"
        for f in "$SERVICES_SHARED"/*.container; do
            [ -f "$f" ] && echo "    • $(basename "$f" .container)"
        done
        echo "================================================================="
        return 0
    fi

    for file in "$SYSTEMD_GLOBAL"/*.container; do
        [ -f "$file" ] || continue
        local sname unit_state
        sname="$(basename "$file" .container)"
        unit_state=$(systemctl --user is-active "${sname}.service" 2>/dev/null || true)
        printf "  • ${CYAN}%-22s${NC} systemd: %-12s\n" "$sname" "[${unit_state:-inactivo}]"
    done
    echo "================================================================="
}

# =============================================================================
# LIST
# =============================================================================
cmd_list() {
    echo "================================================================="
    echo "📂 PROYECTOS PODMAN QUADLETS"
    echo "================================================================="

    if [ ! -d "$PROJECTS_DIR" ] || [ -z "$(ls -A "$PROJECTS_DIR" 2>/dev/null | grep -v '^\.gitkeep$')" ]; then
        echo "  (Ningún proyecto creado aún. Crea uno con: podman-utils create <template> <nombre>)"
        echo "================================================================="
        return 0
    fi

    for dir in "$PROJECTS_DIR"/*/; do
        [ -d "$dir" ] || continue
        local name
        name="$(basename "$dir")"
        [ "$name" = ".gitkeep" ] && continue

        local status="detenido"
        if systemctl --user is-active "${name}.target" &>/dev/null; then
            status="activo"
        fi

        local containers
        containers=$(podman ps --filter "name=^/?${name}-" --format "{{.Names}}" 2>/dev/null | tr '\n' ',' | sed 's/,$//' | sed 's/,/, /g')

        printf "  • ${GREEN}%-20s${NC} %-10s %s\n" "$name" "[$status]" "${containers:-sin contenedores corriendo}"
    done
    echo "================================================================="
}

cmd_list_templates() {
    echo "================================================================="
    echo "📋 PLANTILLAS DE PROYECTOS DISPONIBLES"
    echo "================================================================="

    for dir in "$TEMPLATES_DIR"/*/; do
        [ -d "$dir" ] || continue
        local name
        name="$(basename "$dir")"
        local desc=""

        case "$name" in
            python-postgres)       desc="Python (FastAPI/Flask) + PostgreSQL" ;;
            python-postgres-redis) desc="Python + PostgreSQL + Redis (Celery/Cache)" ;;
            fullstack)             desc="Frontend + Backend + PostgreSQL + Traefik + Keycloak" ;;
            *)                     desc="Plantilla personalizada" ;;
        esac

        printf "  • ${YELLOW}%-25s${NC} %s\n" "$name" "$desc"
    done
    echo "================================================================="
}

# =============================================================================
# DOCTOR / DIAGNOSTICS
# =============================================================================
cmd_doctor() {
    echo "================================================================="
    echo "🩺 DIAGNÓSTICO DE PODMAN ROOTLESS - CACHYOS (GNOME)"
    echo "================================================================="

    # 1. Podman CLI
    if command -v podman &>/dev/null; then
        log_ok "Podman: $(podman --version)"
    else
        log_error "Podman no está instalado."
    fi

    # 2. Systemd Socket
    if systemctl --user is-active podman.socket &>/dev/null; then
        log_ok "Socket de Podman: Activo (/run/user/$(id -u)/podman/podman.sock)"
    else
        log_info "Socket de Podman: Inactivo (Ejecuta: systemctl --user enable --now podman.socket)"
    fi

    # 3. Linger
    local linger_val
    linger_val=$(loginctl show-user "$USER" 2>/dev/null | grep -i "Linger=" | cut -d= -f2 || echo "no")
    if [ "$linger_val" = "yes" ]; then
        log_ok "Persistencia Linger: Habilitada (los contenedores persisten sin terminal)"
    else
        log_info "Persistencia Linger: Deshabilitada (Ejecuta: loginctl enable-linger $USER)"
    fi

    # 4. SubUID / SubGID
    if grep -q "^$USER:" /etc/subuid 2>/dev/null; then
        log_ok "SubUID/SubGID: Mapeo configurado ($(grep "^$USER:" /etc/subuid | cut -d: -f2,3))"
    else
        log_error "SubUID/SubGID no configurado para $USER en /etc/subuid."
    fi

    # 5. DOCKER_HOST
    if [ -n "${DOCKER_HOST:-}" ]; then
        log_ok "DOCKER_HOST: $DOCKER_HOST"
    else
        local reload_hint="source ~/.bashrc"
        if [ -n "${ZSH_VERSION:-}" ] || [[ "${SHELL:-}" == *"zsh"* ]]; then
            reload_hint="source ~/.zshrc"
        fi
        log_info "DOCKER_HOST: No exportado en el shell actual (Carga con: $reload_hint)"
    fi

    # 6. Generador y Sintaxis Quadlet
    if [ -e /usr/lib/systemd/user-generators/podman-user-generator ]; then
        log_ok "Generador Quadlet: Integrado (/usr/lib/systemd/user-generators/podman-user-generator)"
        if [ -x /usr/lib/podman/quadlet ]; then
            local dry_out dry_rc=0
            dry_out=$(/usr/lib/podman/quadlet -user -dryrun 2>&1) || dry_rc=$?
            if [ "$dry_rc" -ne 0 ] || echo "$dry_out" | grep -qiE "(error|invalid|unknown key)"; then
                log_error "Validación Quadlet (dry-run): Se detectaron errores en ~/.config/containers/systemd/"
            else
                log_ok "Validación Quadlet (dry-run): Sintaxis correcta"
            fi
        fi
    else
        log_error "Generador Quadlet no encontrado en /usr/lib/systemd/user-generators/podman-user-generator."
    fi

    # 7. Red y Cortafuegos Firewalld
    if [ -f /etc/firewalld/zones/trusted.xml ] && grep -q 'name="podman+"' /etc/firewalld/zones/trusted.xml 2>/dev/null; then
        log_ok "Firewalld: Interfaz podman+ autorizada en la zona trusted (/etc/firewalld/zones/trusted.xml)"
    elif command -v firewall-cmd &>/dev/null && timeout 2 firewall-cmd --zone=trusted --list-interfaces 2>/dev/null | grep -qw "podman+"; then
        log_ok "Firewalld: Interfaz podman+ autorizada en la zona trusted"
    else
        log_info "Firewalld: Interfaz podman+ pendiente de agregar a la zona trusted (ejecuta ./Setup/seguridad.sh)"
    fi

    # 8. Puertos sin privilegios (<1024 para Traefik 80/443)
    local port_start
    port_start=$(sysctl -n net.ipv4.ip_unprivileged_port_start 2>/dev/null || echo "1024")
    if [ "$port_start" -le 80 ]; then
        log_ok "Puertos Rootless: net.ipv4.ip_unprivileged_port_start=$port_start (80/443 habilitados para Traefik)"
    else
        log_info "Puertos Rootless: net.ipv4.ip_unprivileged_port_start=$port_start (Traefik 80/443 requiere <=80 via ./Setup/seguridad.sh)"
    fi

    # 9. Runtime OCI, Red Rootless y Almacenamiento Btrfs
    local oci_runtime net_backend rootless_net store_driver backing_fs
    oci_runtime=$(podman info --format '{{.Host.OCIRuntime.Name}}' 2>/dev/null || echo 'crun')
    net_backend=$(podman info --format '{{.Host.NetworkBackend}}' 2>/dev/null || echo 'netavark')
    rootless_net=$(podman info --format '{{.Host.RootlessNetworkCmd}}' 2>/dev/null || echo 'pasta')
    store_driver=$(podman info --format '{{.Store.GraphDriverName}}' 2>/dev/null || echo 'overlay')
    backing_fs=$(podman info --format '{{index .Store.GraphStatus "Backing Filesystem"}}' 2>/dev/null || echo 'btrfs')
    log_ok "Motor: Runtime ($oci_runtime) | Red ($net_backend/$rootless_net) | Storage ($store_driver sobre $backing_fs)"

    echo "================================================================="
}

# =============================================================================
# MAINTENANCE (UPDATE / PRUNE)
# =============================================================================
cmd_update() {
    log_step "Comprobando actualizaciones de imágenes para Quadlets con AutoUpdate=registry..."
    podman auto-update
    log_ok "Proceso podman auto-update finalizado."
}

cmd_prune() {
    log_step "Limpiando contenedores detenidos, redes huérfanas e imágenes colgantes (dangling)..."
    podman container prune -f
    podman image prune -f
    podman network prune -f
    log_ok "Limpieza segura completada (los volúmenes de datos se han conservado intactos)."
    podman system df 2>/dev/null || true
}

# =============================================================================
# USAGE
# =============================================================================
usage() {
    cat <<EOF
🐳 podman-utils - Gestor de Proyectos y Contenedores Quadlets (CachyOS Workstation)

Uso:
  podman-utils <comando> [argumentos]

Proyectos:
  create <template> <nombre>   Crea un nuevo proyecto a partir de una plantilla
  start <nombre>               Inicia todos los contenedores del proyecto vía systemd
  stop <nombre>                Detiene el proyecto y sus contenedores
  restart <nombre>             Reinicia el proyecto
  enable <nombre>              Habilita el autoinicio del proyecto al iniciar sesión
  disable <nombre>             Deshabilita el autoinicio del proyecto
  logs <nombre> [servicio]     Muestra los logs en vivo vía journalctl
  status <nombre>              Muestra el estado detallado de contenedores y servicios
  destroy <nombre>             Elimina por completo el proyecto (archivos, contenedores, volúmenes)
  link <nombre>                Enlaza los archivos Quadlet del proyecto a systemd
  unlink <nombre>              Desenlaza los archivos Quadlet de systemd

Servicios Globales:
  install-global <servicio>    Instala un servicio compartido (postgres-global, redis-global, traefik, keycloak, all)
  uninstall-global <servicio>  Desinstala un servicio compartido (o 'all' para todos)
  global-status                Muestra el estado de los servicios globales compartidos

Mantenimiento y Diagnóstico:
  list                         Lista todos los proyectos creados y su estado
  list-templates               Muestra las plantillas disponibles
  update                       Actualiza contenedores Quadlet con AutoUpdate=registry
  prune                        Limpia contenedores detenidos, redes e imágenes sin uso (conserva volúmenes)
  doctor                       Ejecuta un diagnóstico completo del entorno Podman y Quadlets
  help                         Muestra este mensaje de ayuda
EOF
}

# =============================================================================
# MAIN ENTRYPOINT
# =============================================================================
case "${1:-}" in
    create)           shift; cmd_create "$@" ;;
    start)            shift; cmd_start "$@" ;;
    stop)             shift; cmd_stop "$@" ;;
    restart)          shift; cmd_restart "$@" ;;
    enable)           shift; cmd_enable "$@" ;;
    disable)          shift; cmd_disable "$@" ;;
    logs)             shift; cmd_logs "$@" ;;
    status)           shift; cmd_status "$@" ;;
    destroy)          shift; cmd_destroy "$@" ;;
    link)             shift; cmd_link "$@" ;;
    unlink)           shift; cmd_unlink "$@" ;;
    install-global)   shift; cmd_install_global "$@" ;;
    uninstall-global) shift; cmd_uninstall_global "$@" ;;
    global-status)    cmd_global_status ;;
    list|ps)          cmd_list ;;
    list-templates)   cmd_list_templates ;;
    update)           cmd_update ;;
    prune|clean)      cmd_prune ;;
    doctor|check)     cmd_doctor ;;
    help|--help|-h)   usage ;;
    *)                usage; exit 1 ;;
esac
