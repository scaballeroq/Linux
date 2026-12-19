#!/bin/bash
# =============================================================================
# FUNCIONES PARA PODMAN (podman-functions.sh) - Debian Testing (Forky)
# =============================================================================

# Ejecutar comandos o abrir shell interactiva en un contenedor
pexec() {
    if [ -z "${1:-}" ]; then
        echo "Uso: pexec <nombre_o_id_contenedor> [comando]"
        return 1
    fi
    local container="$1"
    local cmd="${2:-bash}"
    podman exec -it "$container" "$cmd"
}
alias psh='pexec'

# Ver logs de un contenedor en tiempo real
plogs() {
    if [ -z "${1:-}" ]; then
        echo "Uso: plogs <nombre_o_id_contenedor> [lineas]"
        return 1
    fi
    local lines="${2:-100}"
    podman logs -f --tail "$lines" "$1"
}

# Inspeccionar contenedor
pinfo() {
    if [ -z "${1:-}" ]; then
        echo "Uso: pinfo <nombre_o_id_contenedor>"
        return 1
    fi
    podman inspect "$1" | ${PAGER:-less}
}

# Estadísticas de recursos de contenedores
pstats() {
    podman stats --no-stream "$@"
}

# Copiar archivos entre contenedor y host
pcp() {
    if [ $# -lt 2 ]; then
        echo "Uso: pcp <origen> <destino> (ej. contenedor:/ruta /local)"
        return 1
    fi
    podman cp "$1" "$2"
}

# -----------------------------------------------------------------------------
# LIMPIEZA Y CONTROL MASIVO
# -----------------------------------------------------------------------------

# Limpieza total del sistema (imágenes, contenedores parados, redes y caché)
pclean-total() {
    echo "⚠️  Se eliminarán TODOS los contenedores parados, imágenes sin uso, redes y volúmenes."
    read -rp "¿Continuar? (s/N): " confirm
    if [[ "$confirm" =~ ^[Ss]$ ]]; then
        podman system prune -af --volumes
    else
        echo "❌ Cancelado"
    fi
}
alias pclean='podman system prune -f'

# Eliminar contenedores parados
prm-stopped() {
    local stopped_containers=()
    mapfile -t stopped_containers < <(podman ps -aq -f status=exited)
    if [ ${#stopped_containers[@]} -gt 0 ]; then
        podman rm "${stopped_containers[@]}"
    else
        echo "No hay contenedores parados para eliminar."
    fi
}

# Eliminar imágenes huérfanas
prmi-dangling() {
    local dangling_images=()
    mapfile -t dangling_images < <(podman images -f "dangling=true" -q)
    if [ ${#dangling_images[@]} -gt 0 ]; then
        podman rmi "${dangling_images[@]}"
    else
        echo "No hay imágenes huérfanas para eliminar."
    fi
}

# Detener todos los contenedores en ejecución
pstop-all() {
    local running=()
    mapfile -t running < <(podman ps -q)
    if [ ${#running[@]} -gt 0 ]; then
        podman stop "${running[@]}"
    else
        echo "No hay contenedores en ejecución."
    fi
}

# Eliminar todos los contenedores
prm-all() {
    local all_containers=()
    mapfile -t all_containers < <(podman ps -aq)
    if [ ${#all_containers[@]} -eq 0 ]; then
        echo "No hay contenedores para eliminar."
        return 0
    fi
    read -rp "⚠️  ¿Eliminar los ${#all_containers[@]} contenedores? (s/N): " confirm
    [[ "$confirm" =~ ^[Ss]$ ]] && podman rm -f "${all_containers[@]}" || echo "❌ Cancelado"
}

# Eliminar todas las imágenes
prmi-all() {
    local all_images=()
    mapfile -t all_images < <(podman images -q)
    if [ ${#all_images[@]} -eq 0 ]; then
        echo "No hay imágenes para eliminar."
        return 0
    fi
    read -rp "⚠️  ¿Eliminar las ${#all_images[@]} imágenes? (s/N): " confirm
    [[ "$confirm" =~ ^[Ss]$ ]] && podman rmi -f "${all_images[@]}" || echo "❌ Cancelado"
}

# -----------------------------------------------------------------------------
# ALIASES RÁPIDOS (sin sobrescribir 'ps' del sistema)
# -----------------------------------------------------------------------------
alias p='podman'
alias pps='podman ps --format "table {{.ID}}\t{{.Names}}\t{{.Status}}\t{{.Ports}}"'
alias psa='podman ps -a'
alias pi='podman images'
alias pv='podman volume ls'
alias podman-utils="$HOME/Proyectos/Linux/DebianTesting/Podman/lib/podman-utils.sh"

if [[ $- == *i* ]] && [ -z "${BASH_SETUP_QUIET:-}" ]; then
    echo "✅ Funciones de Podman cargadas"
fi
