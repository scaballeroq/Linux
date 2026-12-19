# =============================================================================
# ARCHIVO DE ALIASES PARA RCLONE (rclone_aliases.sh)
# =============================================================================
# Atajos para sincronización y copia con Google Drive y OneDrive.
# La creación del directorio de logs se difiere hasta la ejecución real.

_rclone_exec() {
    if ! command -v rclone &> /dev/null; then
        echo "❌ rclone no está instalado."
        return 1
    fi

    local mode="$1" src="$2" dst="$3" log_name="$4"
    shift 4

    local log_dir="${RCLONE_LOG_DIR:-$HOME/Workspace/rclone_logs}"
    mkdir -p "$log_dir"

    rclone "$mode" "$src" "$dst" \
        --fast-list --transfers 8 --checkers 16 --tpslimit 10 --verbose -P \
        --log-file "$log_dir/$log_name" "$@"
}

# Generador compacto de variantes: sync, sync-dry, copy, copy-dry
_rclone_register_pair() {
    local prefix="$1" src="$2" dst="$3" log_base="$4" extra="${5:-}"
    local up_extra=""
    [ -n "$extra" ] && up_extra=" $extra"

    alias "${prefix}=_rclone_exec sync \"$src\" \"$dst\" \"${log_base}.log\"${up_extra}"
    alias "${prefix}-dry=_rclone_exec sync \"$src\" \"$dst\" \"${log_base}_dry.log\" --dry-run${up_extra}"
    alias "${prefix}-copy=_rclone_exec copy \"$src\" \"$dst\" \"${log_base}_copy.log\"${up_extra}"
    alias "${prefix}-copy-dry=_rclone_exec copy \"$src\" \"$dst\" \"${log_base}_copy_dry.log\" --dry-run${up_extra}"
}

_rclone_repos_base="${RCLONE_REPOS_BASE:-$HOME/Proyectos}"
_rclone_ext_base="${RCLONE_EXT_BASE:-/run/media/$USER/NVME_EXT}"

# -----------------------------------------------------------------------------
# 1. GOOGLE DRIVE (SUBIDA: sync / copy + variantes -dry)
# -----------------------------------------------------------------------------
_rclone_register_pair "gdrive-imagenes"           "$HOME/Imágenes"                       "GoogleDrive:Imágenes"                      "rclone_imagenes"
_rclone_register_pair "gdrive-documentos"         "$HOME/Documentos/"                    "GoogleDrive:Documentos"                    "rclone_documentos"
_rclone_register_pair "gdrive-videos"             "$HOME/Vídeos"                         "GoogleDrive:Vídeos"                        "rclone_videos"
_rclone_register_pair "gdrive-musica"             "$HOME/Música"                         "GoogleDrive:Música"                        "rclone_musica"
_rclone_register_pair "gdrive-software"           "$_rclone_ext_base/Software"           "GoogleDrive:Workspace/Software"            "rclone_software"
_rclone_register_pair "gdrive-kdenlive"           "$HOME/Workspace/Kdenlive/"            "GoogleDrive:Workspace/Kdenlive"            "rclone_kdenlive"
_rclone_register_pair "gdrive-repos"              "$_rclone_repos_base"                  "GoogleDrive:Proyectos"                     "rclone_repos" '--include "*.zip"'
_rclone_register_pair "gdrive-repos-debian"       "$_rclone_repos_base/Debian"           "GoogleDrive:Proyectos/Debian"              "rclone_repos_debian"
_rclone_register_pair "gdrive-repos-loladelacamara" "$_rclone_repos_base/loladelacamara.es" "GoogleDrive:Proyectos/loladelacamara.es" "rclone_repos_loladelacamara"

# -----------------------------------------------------------------------------
# 2. GOOGLE DRIVE (BAJADA: sync / copy + variantes -dry)
# -----------------------------------------------------------------------------
_rclone_register_pair "gdrive-imagenes-down"      "GoogleDrive:Imágenes"                 "$HOME/Imágenes"                            "rclone_imagenes_down"
_rclone_register_pair "gdrive-documentos-down"    "GoogleDrive:Documentos"               "$HOME/Documentos/"                         "rclone_documentos_down"
_rclone_register_pair "gdrive-videos-down"        "GoogleDrive:Vídeos"                   "$HOME/Vídeos"                              "rclone_videos_down"
_rclone_register_pair "gdrive-musica-down"        "GoogleDrive:Música"                   "$HOME/Música"                              "rclone_musica_down"
_rclone_register_pair "gdrive-kdenlive-down"      "GoogleDrive:Workspace/Kdenlive"       "$HOME/Workspace/Kdenlive"                  "rclone_kdenlive_down"

# -----------------------------------------------------------------------------
# 3. ONEDRIVE (BAJADA: sync / copy + variantes -dry)
# -----------------------------------------------------------------------------
_rclone_register_pair "lola-onedrive-documentos-down" "OneDrive:Documentos"              "$HOME/Workspace/loladelacamara/Documentos" "rclone_lola_onedrive_documentos_down"

unset _rclone_repos_base _rclone_ext_base
unset -f _rclone_register_pair

if [[ $- == *i* ]] && [ -z "${BASH_SETUP_QUIET:-}" ]; then
    echo "✅ Aliases de rclone cargados"
fi
