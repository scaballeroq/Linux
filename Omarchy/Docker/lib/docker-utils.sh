#!/usr/bin/env bash
# =============================================================================
# docker-utils - CLI para gestionar proyectos y servicios Docker (Omarchy 4.6)
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOCKER_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TEMPLATES_DIR="$DOCKER_DIR/templates"
PROJECTS_DIR="$DOCKER_DIR/projects"
SHARED_DIR="$DOCKER_DIR/services-shared"

BOLD=$'\033[1m'
RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[1;33m'
BLUE=$'\033[0;34m'
CYAN=$'\033[0;36m'
NC=$'\033[0m'

log_info()  { echo -e "${YELLOW}[INFO]${NC} $1"; }
log_ok()    { echo -e "${GREEN}[OK]${NC}   $1"; }
log_error() { echo -e "${RED}[ERR]${NC}  $1" >&2; }
log_step()  { echo -e "${BLUE}>>${NC}    $1"; }

DOCKER_CMD=()
COMPOSE_CMD=()

get_omarchy_version() {
    if command -v omarchy-version >/dev/null 2>&1; then
        omarchy-version 2>/dev/null || echo "4.6"
    elif [ -f /usr/share/omarchy/version ]; then
        cat /usr/share/omarchy/version 2>/dev/null || echo "4.6"
    else
        echo "4.6"
    fi
}

init_compose_cmd() {
    if [ ${#COMPOSE_CMD[@]} -gt 0 ]; then
        return 0
    fi

    local prefix=()
    if command -v omarchy-sudo-docker &>/dev/null; then
        if omarchy-sudo-docker; then
            prefix=(sudo)
        fi
    elif [ "$EUID" -ne 0 ] && [ ! -w /var/run/docker.sock ] && ! id -nG "$USER" | grep -qw "docker"; then
        prefix=(sudo)
    fi

    DOCKER_CMD=("${prefix[@]}" docker)

    if docker compose version &>/dev/null; then
        COMPOSE_CMD=("${prefix[@]}" docker compose)
    elif command -v docker-compose &>/dev/null; then
        COMPOSE_CMD=("${prefix[@]}" docker-compose)
    else
        log_error "Docker Compose no está instalado."
        exit 1
    fi
}

ensure_docker_running() {
    init_compose_cmd
    if "${DOCKER_CMD[@]}" info &>/dev/null; then
        return 0
    fi

    if ! systemctl is-active docker.socket &>/dev/null && ! systemctl is-active docker.service &>/dev/null; then
        log_error "El servicio/socket de Docker no está activo."
        log_info "Inícialo con: sudo systemctl start docker.socket (o just docker-setup)"
        exit 1
    fi

    log_error "No se pudo conectar al daemon de Docker. Verifica 'systemctl status docker'."
    exit 1
}

get_compose_file() {
    local dir="$1"
    if [ -f "$dir/docker-compose.yml" ]; then
        echo "$dir/docker-compose.yml"
    elif [ -f "$dir/compose.yaml" ]; then
        echo "$dir/compose.yaml"
    else
        log_error "No se encontró docker-compose.yml ni compose.yaml en $dir"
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
        echo "Uso: docker-utils create <template> <nombre-proyecto>"
        echo ""
        cmd_list_templates
        exit 1
    fi

    if [[ ! "$project" =~ ^[a-z0-9][a-z0-9_-]*$ ]]; then
        log_error "Nombre de proyecto inválido: '$project'. Usa solo minúsculas, números, '-' o '_' (empezando por letra o número)."
        exit 1
    fi

    local template_dir="$TEMPLATES_DIR/$template"
    if [ ! -d "$template_dir" ]; then
        log_error "Template '$template' no existe"
        echo ""
        cmd_list_templates
        exit 1
    fi

    local project_dir="$PROJECTS_DIR/$project"
    if [ -d "$project_dir" ]; then
        log_error "El proyecto '$project' ya existe en $project_dir"
        exit 1
    fi

    log_step "Creando proyecto '$project' desde template '$template'..."

    mkdir -p "$project_dir"

    local project_upper
    project_upper=$(echo "$project" | tr '[:lower:]-' '[:upper:]_')

    cp -a "$template_dir"/. "$project_dir"/
    if [ -f "$template_dir/.env.example" ]; then
        cp "$template_dir/.env.example" "$project_dir/.env"
    fi

    # Reemplazar placeholders en todos los archivos relevantes (incluyendo .html)
    find "$project_dir" -type f \( \
        -name "docker-compose.yml" -o -name "compose.yaml" \
        -o -name ".env*" -o -name "*.py" -o -name "*.json" \
        -o -name "*.md" -o -name "*.html" \
    \) -print0 | while IFS= read -r -d '' file; do
        sed -i "s/__PROJECT__/$project/g" "$file"
        sed -i "s/__PROJECT_UPPER__/$project_upper/g" "$file"
        sed -i "s|__PROJECT_DIR__|$project_dir|g" "$file"
    done

    # Asegurar red global si el template la requiere y el daemon es accesible
    local compose_file="$project_dir/docker-compose.yml"
    [ -f "$compose_file" ] || compose_file="$project_dir/compose.yaml"
    if [ -f "$compose_file" ] && grep -q "proxy-net" "$compose_file" 2>/dev/null; then
        init_compose_cmd
        if "${DOCKER_CMD[@]}" info &>/dev/null; then
            "${DOCKER_CMD[@]}" network inspect proxy-net &>/dev/null || "${DOCKER_CMD[@]}" network create proxy-net >/dev/null 2>&1 || true
        fi
    fi

    echo ""
    log_ok "Proyecto '$project' creado exitosamente en: $project_dir"
    echo ""
    echo "Siguientes pasos:"
    echo "  1. Configura variables:  \$EDITOR $project_dir/.env"
    echo "  2. Inicia el proyecto:   docker-utils start $project"
    echo "  3. Ver logs:             docker-utils logs $project"
    echo "  4. Monitorizar:          docker-utils lazy $project"
    echo ""
}

# =============================================================================
# START / STOP / RESTART / DOWN
# =============================================================================
cmd_start() {
    local project="${1:-}"
    shift || true
    [ -z "$project" ] && { log_error "Uso: docker-utils start <proyecto> [--build]"; exit 1; }

    local project_dir="$PROJECTS_DIR/$project"
    [ ! -d "$project_dir" ] && { log_error "Proyecto '$project' no existe en $PROJECTS_DIR"; exit 1; }
    get_compose_file "$project_dir" >/dev/null

    ensure_docker_running
    log_step "Iniciando proyecto '$project'..."
    (cd "$project_dir" && "${COMPOSE_CMD[@]}" -p "$project" up -d "$@")

    log_ok "Proyecto '$project' iniciado"
    echo ""
    cmd_status "$project"
}

cmd_stop() {
    local project="${1:-}"
    [ -z "$project" ] && { log_error "Uso: docker-utils stop <proyecto>"; exit 1; }

    local project_dir="$PROJECTS_DIR/$project"
    [ ! -d "$project_dir" ] && { log_error "Proyecto '$project' no existe en $PROJECTS_DIR"; exit 1; }

    ensure_docker_running
    log_step "Deteniendo contenedores de '$project'..."
    (cd "$project_dir" && "${COMPOSE_CMD[@]}" -p "$project" stop)
    log_ok "Proyecto '$project' detenido"
}

cmd_down() {
    local project="${1:-}"
    [ -z "$project" ] && { log_error "Uso: docker-utils down <proyecto>"; exit 1; }

    local project_dir="$PROJECTS_DIR/$project"
    [ ! -d "$project_dir" ] && { log_error "Proyecto '$project' no existe en $PROJECTS_DIR"; exit 1; }

    ensure_docker_running
    log_step "Bajando contenedores y redes de '$project'..."
    (cd "$project_dir" && "${COMPOSE_CMD[@]}" -p "$project" down)
    log_ok "Proyecto '$project' bajado"
}

cmd_restart() {
    local project="${1:-}"
    [ -z "$project" ] && { log_error "Uso: docker-utils restart <proyecto>"; exit 1; }

    local project_dir="$PROJECTS_DIR/$project"
    [ ! -d "$project_dir" ] && { log_error "Proyecto '$project' no existe en $PROJECTS_DIR"; exit 1; }

    ensure_docker_running
    log_step "Reiniciando proyecto '$project'..."
    (cd "$project_dir" && "${COMPOSE_CMD[@]}" -p "$project" restart)
    log_ok "Proyecto '$project' reiniciado"
    cmd_status "$project"
}

# =============================================================================
# LOGS / STATUS / EXEC
# =============================================================================
cmd_logs() {
    local project="${1:-}"
    local service="${2:-}"
    [ -z "$project" ] && { log_error "Uso: docker-utils logs <proyecto> [servicio]"; exit 1; }

    local project_dir="$PROJECTS_DIR/$project"
    [ ! -d "$project_dir" ] && { log_error "Proyecto '$project' no existe"; exit 1; }

    ensure_docker_running
    if [ -n "$service" ]; then
        (cd "$project_dir" && "${COMPOSE_CMD[@]}" -p "$project" logs -f "$service")
    else
        (cd "$project_dir" && "${COMPOSE_CMD[@]}" -p "$project" logs -f)
    fi
}

cmd_status() {
    local project="${1:-}"
    if [ -z "$project" ]; then
        cmd_doctor
        return 0
    fi

    local project_dir="$PROJECTS_DIR/$project"
    [ ! -d "$project_dir" ] && { log_error "Proyecto '$project' no existe"; exit 1; }

    ensure_docker_running
    echo "=== Estado del Proyecto: $project ==="
    (cd "$project_dir" && "${COMPOSE_CMD[@]}" -p "$project" ps)
}

cmd_exec() {
    local project="${1:-}"
    local service="${2:-}"
    if [ -z "$project" ] || [ -z "$service" ]; then
        log_error "Uso: docker-utils exec <proyecto> <servicio> [comando]"
        exit 1
    fi
    shift 2

    local project_dir="$PROJECTS_DIR/$project"
    [ ! -d "$project_dir" ] && { log_error "Proyecto '$project' no existe"; exit 1; }

    ensure_docker_running
    local cmd=("$@")
    if [ ${#cmd[@]} -eq 0 ]; then
        cmd=("/bin/sh")
    fi
    (cd "$project_dir" && "${COMPOSE_CMD[@]}" -p "$project" exec "$service" "${cmd[@]}")
}

# =============================================================================
# DESTROY / CLEAN
# =============================================================================
cmd_destroy() {
    local project="${1:-}"
    local force="${2:-}"
    [ -z "$project" ] && { log_error "Uso: docker-utils destroy <proyecto> [-y]"; exit 1; }

    local project_dir="$PROJECTS_DIR/$project"
    if [ ! -d "$project_dir" ]; then
        log_error "Proyecto '$project' no existe en $PROJECTS_DIR"
        exit 1
    fi

    if [[ "$force" != "-y" && "$force" != "--yes" && "$force" != "-f" && "$force" != "--force" ]]; then
        echo -n "¿Estás seguro de que deseas eliminar '$project' y todos sus volúmenes y datos? [s/N]: "
        read -r confirm
        if [[ ! "$confirm" =~ ^[sSyY]$ ]]; then
            log_info "Operación cancelada."
            return 0
        fi
    fi

    if docker info &>/dev/null 2>&1; then
        init_compose_cmd
        (cd "$project_dir" && "${COMPOSE_CMD[@]}" -p "$project" down -v --remove-orphans 2>/dev/null || true)
    elif command -v sudo &>/dev/null; then
        init_compose_cmd
        (cd "$project_dir" && "${COMPOSE_CMD[@]}" -p "$project" down -v --remove-orphans 2>/dev/null || true)
    fi

    log_step "Eliminando directorio del proyecto..."
    rm -rf "$project_dir"

    log_ok "Proyecto '$project' eliminado completamente."
}

cmd_clean() {
    local force="${1:-}"
    ensure_docker_running

    if [[ "$force" != "-y" && "$force" != "--yes" && "$force" != "-f" && "$force" != "--force" ]]; then
        echo -n "¿Limpiar contenedores detenidos, redes sin uso, imágenes huérfanas y caché de build? [s/N]: "
        read -r confirm
        if [[ ! "$confirm" =~ ^[sSyY]$ ]]; then
            log_info "Operación cancelada."
            return 0
        fi
    fi

    log_step "Ejecutando limpieza segura de Docker..."
    "${DOCKER_CMD[@]}" system prune -f
    "${DOCKER_CMD[@]}" builder prune -f
    log_ok "Limpieza completada."
}

# =============================================================================
# SHARED / GLOBAL SERVICES
# =============================================================================
cmd_shared() {
    local action="${1:-status}"
    shift || true

    local compose_file="$SHARED_DIR/docker-compose.yml"
    if [ ! -f "$compose_file" ]; then
        log_error "No se encontró el archivo de servicios compartidos en $compose_file"
        exit 1
    fi

    if [ ! -f "$SHARED_DIR/.env" ] && [ -f "$SHARED_DIR/.env.example" ]; then
        cp "$SHARED_DIR/.env.example" "$SHARED_DIR/.env"
        log_ok "Archivo .env generado para servicios globales."
    fi

    ensure_docker_running

    case "$action" in
        up|start)
            log_step "Iniciando servicios globales compartidos..."
            "${DOCKER_CMD[@]}" network inspect proxy-net &>/dev/null || "${DOCKER_CMD[@]}" network create proxy-net >/dev/null 2>&1 || true
            (cd "$SHARED_DIR" && "${COMPOSE_CMD[@]}" -p "shared-services" up -d "$@")
            log_ok "Servicios globales iniciados."
            (cd "$SHARED_DIR" && "${COMPOSE_CMD[@]}" -p "shared-services" ps)
            ;;
        down|stop)
            log_step "Deteniendo servicios globales compartidos..."
            (cd "$SHARED_DIR" && "${COMPOSE_CMD[@]}" -p "shared-services" down "$@")
            log_ok "Servicios globales detenidos."
            ;;
        restart)
            log_step "Reiniciando servicios globales compartidos..."
            (cd "$SHARED_DIR" && "${COMPOSE_CMD[@]}" -p "shared-services" restart "$@")
            log_ok "Servicios globales reiniciados."
            ;;
        logs)
            (cd "$SHARED_DIR" && "${COMPOSE_CMD[@]}" -p "shared-services" logs -f "$@")
            ;;
        status|ps)
            echo "=== Servicios Globales Compartidos ==="
            (cd "$SHARED_DIR" && "${COMPOSE_CMD[@]}" -p "shared-services" ps)
            ;;
        *)
            echo "Uso: docker-utils shared <up|down|restart|logs|status> [servicio]"
            ;;
    esac
}

# =============================================================================
# LAZYDOCKER UI & OMARCHY DOCKER DBs
# =============================================================================
cmd_lazy() {
    local project="${1:-}"

    if ! command -v lazydocker &>/dev/null; then
        log_error "lazydocker no está instalado. Instálalo con: just lazydocker-install"
        exit 1
    fi

    local launcher=(lazydocker)
    if command -v omarchy-launch-docker-tui &>/dev/null; then
        launcher=(omarchy-launch-docker-tui)
    fi

    if [ -n "$project" ]; then
        local project_dir="$PROJECTS_DIR/$project"
        if [ -d "$project_dir" ]; then
            cd "$project_dir" && "${launcher[@]}"
            return 0
        elif [ "$project" = "shared" ] || [ "$project" = "global" ]; then
            cd "$SHARED_DIR" && "${launcher[@]}"
            return 0
        else
            log_error "Proyecto '$project' no encontrado en $PROJECTS_DIR"
            exit 1
        fi
    fi

    "${launcher[@]}"
}

cmd_dbs() {
    if ! command -v omarchy-install-docker-dbs &>/dev/null; then
        log_error "omarchy-install-docker-dbs no está disponible en este sistema."
        exit 1
    fi
    omarchy-install-docker-dbs "$@"
}

# =============================================================================
# LIST & DOCTOR
# =============================================================================
cmd_list() {
    echo "=== Proyectos Docker (Omarchy $(get_omarchy_version)) ==="
    echo ""

    local found=false
    for dir in "$PROJECTS_DIR"/*/; do
        [ -d "$dir" ] || continue
        found=true
        local name
        name="$(basename "$dir")"

        local running_containers=""
        if docker info &>/dev/null; then
            running_containers=$(docker ps --filter "label=com.docker.compose.project=$name" --format "{{.Names}}" 2>/dev/null | paste -sd ', ' - || true)
        elif sudo -n docker info &>/dev/null 2>&1; then
            running_containers=$(sudo -n docker ps --filter "label=com.docker.compose.project=$name" --format "{{.Names}}" 2>/dev/null | paste -sd ', ' - || true)
        fi

        if [ -n "$running_containers" ]; then
            printf "  ${GREEN}%-20s${NC} ${GREEN}[activo]${NC}   %s\n" "$name" "$running_containers"
        else
            printf "  ${YELLOW}%-20s${NC} ${RED}[detenido]${NC}\n" "$name"
        fi
    done

    if [ "$found" = false ]; then
        echo "  (ningún proyecto creado aún)"
        echo ""
        echo "Para crear uno, ejecuta: docker-utils create <template> <nombre>"
    fi
    echo ""
}

cmd_list_templates() {
    echo "Templates disponibles:"
    echo ""

    if [ -d "$TEMPLATES_DIR" ]; then
        for dir in "$TEMPLATES_DIR"/*/; do
            [ -d "$dir" ] || continue
            local name
            name="$(basename "$dir")"
            local desc=""

            case "$name" in
                python-postgres)       desc="FastAPI + PostgreSQL 17 (con hot reload)" ;;
                python-postgres-redis) desc="FastAPI + PostgreSQL 17 + Redis 7 (con hot reload)" ;;
                fullstack)             desc="Frontend Vite + FastAPI + PostgreSQL 17 + Keycloak 26 + Traefik" ;;
                *)                     desc="Plantilla personalizada" ;;
            esac

            printf "  ${CYAN}%-25s${NC} %s\n" "$name" "$desc"
        done
    fi
    echo ""
}

cmd_doctor() {
    if [ -x "$DOCKER_DIR/install/docker-setup.sh" ]; then
        "$DOCKER_DIR/install/docker-setup.sh" --status
    fi
    if [ -x "$DOCKER_DIR/install/lazydocker.sh" ]; then
        "$DOCKER_DIR/install/lazydocker.sh" --status
    fi
}

# =============================================================================
# USAGE
# =============================================================================
usage() {
    cat << EOF
======================================================================
  docker-utils - Gestor de Entornos Docker para Omarchy $(get_omarchy_version)
======================================================================

Uso: docker-utils <comando> [argumentos]

Gestión de Proyectos:
  create <template> <nombre>      Crear un nuevo proyecto desde plantilla
  start <nombre> [--build]        Iniciar contenedores del proyecto
  stop <nombre>                   Detener contenedores del proyecto
  down <nombre>                   Bajar contenedores y redes del proyecto
  restart <nombre>                Reiniciar proyecto
  logs <nombre> [servicio]        Ver logs en tiempo real
  status [nombre]                 Ver estado del proyecto (o del sistema si se omite)
  exec <nombre> <servicio> [cmd]  Ejecutar comando/shell en un contenedor
  destroy <nombre> [-y]           Eliminar proyecto y sus datos

Servicios Compartidos / Globales:
  shared <up|down|restart|logs|ps> Administrar Traefik, Keycloak, Postgres, Redis globales
  dbs [DB...]                     Instalar bases de datos rápidas (vía omarchy-install-docker-dbs)

Interfaz Gráfica / Mantenimiento:
  lazy [nombre|shared]            Abrir Lazydocker (usa omarchy-launch-docker-tui si aplica)
  clean [-y]                      Limpiar contenedores detenidos, imágenes huérfanas y caché
  doctor                          Diagnóstico completo de Docker, socket y Lazydocker

Información:
  list                            Listar todos los proyectos locales
  list-templates                  Listar plantillas disponibles
  help                            Mostrar esta ayuda
EOF
}

# =============================================================================
# MAIN
# =============================================================================
case "${1:-}" in
    create)           shift; cmd_create "$@" ;;
    start|up)         shift; cmd_start "$@" ;;
    stop)             shift; cmd_stop "$@" ;;
    down)             shift; cmd_down "$@" ;;
    restart)          shift; cmd_restart "$@" ;;
    logs)             shift; cmd_logs "$@" ;;
    status|ps|--status|-s) shift; cmd_status "$@" ;;
    exec)             shift; cmd_exec "$@" ;;
    destroy)          shift; cmd_destroy "$@" ;;
    clean|prune)      shift; cmd_clean "$@" ;;
    shared|global)    shift; cmd_shared "$@" ;;
    dbs|db)           shift; cmd_dbs "$@" ;;
    lazy|lzd)         shift; cmd_lazy "$@" ;;
    list)             cmd_list ;;
    list-templates)   cmd_list_templates ;;
    doctor)           cmd_doctor ;;
    help|--help|-h)   usage ;;
    *)                usage; exit 1 ;;
esac
