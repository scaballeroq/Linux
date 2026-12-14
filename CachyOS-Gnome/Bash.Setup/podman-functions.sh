# =============================================================================
# FUNCIONES PARA PODMAN (podman-functions.sh) - Adaptado para Zsh y Bash
# =============================================================================

# Evitar ejecución en subshells y sesiones no interactivas
[[ $- != *i* ]] && return 0 2>/dev/null || true

# -----------------------------------------------------------------------------
# pexec: Ejecutar comandos en un contenedor
# Uso: pexec <contenedor> [comando]
# -----------------------------------------------------------------------------
pexec() {
    if [ -z "$1" ]; then
        echo "Uso: pexec <nombre_o_id_contenedor> [comando]"
        return 1
    fi
    local cmd="${2:-bash}"
    podman exec -it "$1" "$cmd"
}

# -----------------------------------------------------------------------------
# plogs: Ver logs de un contenedor
# Uso: plogs <contenedor> [lineas]
# -----------------------------------------------------------------------------
plogs() {
    if [ -z "$1" ]; then
        echo "Uso: plogs <nombre_o_id_contenedor> [lineas]"
        return 1
    fi
    local lines="${2:-100}"
    podman logs -f --tail "$lines" "$1"
}

# -----------------------------------------------------------------------------
# pinfo: Inspeccionar contenedor
# -----------------------------------------------------------------------------
pinfo() {
    if [ -z "$1" ]; then
        echo "Uso: pinfo <nombre_o_id_contenedor>"
        return 1
    fi
    podman inspect "$1" | less
}

# -----------------------------------------------------------------------------
# pcp: Copiar archivos
# -----------------------------------------------------------------------------
pcp() {
    if [ $# -lt 2 ]; then
        echo "Uso: pcp <contenedor:ruta_origen> <ruta_destino>"
        return 1
    fi
    podman cp "$1" "$2"
}

# -----------------------------------------------------------------------------
# LIMPIEZA
# -----------------------------------------------------------------------------

# Limpieza total del sistema (imágenes, contenedores parados, redes y caché)
pclean-total() {
    echo "⚠️ Realizando limpieza total de Podman..."
    podman system prune -af --volumes
}

# Eliminar contenedores parados (compatible con Zsh y Bash sin word-splitting inseguro)
prm-stopped() {
    local -a stopped_containers=()
    local cid
    while IFS= read -r cid; do
        [ -n "$cid" ] && stopped_containers+=("$cid")
    done < <(podman ps -aq -f status=exited 2>/dev/null)
    if [ ${#stopped_containers[@]} -gt 0 ]; then
        podman rm "${stopped_containers[@]}"
    else
        echo "ℹ️ No hay contenedores parados para eliminar."
    fi
}

# Eliminar imágenes huérfanas
prmi-dangling() {
    local -a dangling_images=()
    local iid
    while IFS= read -r iid; do
        [ -n "$iid" ] && dangling_images+=("$iid")
    done < <(podman images -f "dangling=true" -q 2>/dev/null)
    if [ ${#dangling_images[@]} -gt 0 ]; then
        podman rmi "${dangling_images[@]}"
    else
        echo "ℹ️ No hay imágenes huérfanas para eliminar."
    fi
}

# -----------------------------------------------------------------------------
# ALIASES RÁPIDOS Y QUADLETS
# -----------------------------------------------------------------------------
alias p='podman'
alias pps='podman ps --format "table {{.ID}}\t{{.Names}}\t{{.Status}}\t{{.Ports}}"'
alias psa='podman ps -a'
alias pi='podman images'
alias pv='podman volume ls'

# Parada y eliminación segura (compatible con Zsh y Bash)
pstop-all() {
    local -a running=()
    local cid
    while IFS= read -r cid; do
        [ -n "$cid" ] && running+=("$cid")
    done < <(podman ps -q 2>/dev/null)
    if [ ${#running[@]} -gt 0 ]; then
        podman stop "${running[@]}"
    else
        echo "ℹ️ No hay contenedores en ejecución para detener."
    fi
}

prm-all() {
    local -a all_containers=()
    local cid
    while IFS= read -r cid; do
        [ -n "$cid" ] && all_containers+=("$cid")
    done < <(podman ps -aq 2>/dev/null)
    if [ ${#all_containers[@]} -gt 0 ]; then
        podman rm -f "${all_containers[@]}"
    else
        echo "ℹ️ No hay contenedores para eliminar."
    fi
}

prmi-all() {
    local -a all_images=()
    local iid
    while IFS= read -r iid; do
        [ -n "$iid" ] && all_images+=("$iid")
    done < <(podman images -q 2>/dev/null)
    if [ ${#all_images[@]} -gt 0 ]; then
        podman rmi -f "${all_images[@]}"
    else
        echo "ℹ️ No hay imágenes para eliminar."
    fi
}

# Quadlets de Podman (Systemd User Units)
alias quadlet-reload='systemctl --user daemon-reload'
quadlet-status() {
    local -a units=()
    if [ -d "$HOME/.config/containers/systemd" ]; then
        while IFS= read -r -d '' f; do
            local base
            base="$(basename "$f" .container).service"
            units+=("$base")
        done < <(find "$HOME/.config/containers/systemd" -name "*.container" -print0 2>/dev/null)
    fi
    if [ ${#units[@]} -gt 0 ]; then
        systemctl --user status --no-pager "${units[@]}" || true
    else
        systemctl --user list-units "*podman*" --no-pager 2>/dev/null || echo "ℹ️ No hay servicios Quadlets configurados."
    fi
}
quadlet-logs() {
    local service="${1:-}"
    if [ -z "$service" ]; then
        echo "Uso: quadlet-logs <unidad-servicio>"
        return 1
    fi
    journalctl --user -u "$service" -f -n 50 --no-pager
}

echo "✅ Funciones y atajos de Podman cargados (pps, pexec, Quadlets)"

