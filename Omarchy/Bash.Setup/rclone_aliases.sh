# =============================================================================
# ARCHIVO DE ALIASES PARA RCLONE (rclone_aliases.sh) - Omarchy Workstation
# =============================================================================
# Este archivo contiene atajos para comandos de rclone, facilitando la
# sincronización con servicios en la nube como Google Drive.

# Evitar ejecución en subshells y sesiones no interactivas (o si rclone no está instalado)
[[ $- != *i* ]] && return 0 2>/dev/null || true
command -v rclone &>/dev/null || return 0 2>/dev/null || true

# 1. Asegurar que el directorio de logs existe
RCLONE_LOG_DIR="$HOME/Workspace/rclone_logs"
mkdir -p "$RCLONE_LOG_DIR"

# 2. Opciones comunes optimizadas para Google Drive
# - tpslimit 10: Evita errores de límite de tasa (Rate Limit / User Rate Limit Exceeded) de la API de Google.
# - fast-list: Reduce drásticamente el número de llamadas a la API de Google, acelerando el escaneo.
RCLONE_OPTS="--fast-list --transfers 8 --checkers 16 --tpslimit 10 --verbose -P"

# -----------------------------------------------------------------------------
# 3. GOOGLE DRIVE (UPLOAD) - SUBIR A LA NUBE
# -----------------------------------------------------------------------------
alias gdrive-proyectos="rclone sync \"\$HOME/Proyectos\" \"GoogleDrive:Proyectos\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_proyectos.log\""
alias gdrive-descargas="rclone sync \"\$HOME/Descargas\" \"GoogleDrive:Descargas\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_descargas.log\""
alias gdrive-documentos="rclone sync \"\$HOME/Documentos\" \"GoogleDrive:Documentos\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_documentos.log\""
alias gdrive-imagenes="rclone sync \"\$HOME/Imágenes\" \"GoogleDrive:Imágenes\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_imagenes.log\""
alias gdrive-musica="rclone sync \"\$HOME/Música\" \"GoogleDrive:Música\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_musica.log\""
alias gdrive-plantillas="rclone sync \"\$HOME/Plantillas\" \"GoogleDrive:Plantillas\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_plantillas.log\""
alias gdrive-publico="rclone sync \"\$HOME/Público\" \"GoogleDrive:Público\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_publico.log\""
alias gdrive-videos="rclone sync \"\$HOME/Vídeos\" \"GoogleDrive:Vídeos\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_videos.log\""
alias gdrive-kdenlive="rclone sync \"\$HOME/Workspace/Kdenlive/\" \"GoogleDrive:Workspace/Kdenlive\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_kdenlive.log\""
alias gdrive-repos="rclone sync \"\$HOME/Proyectos\" \"GoogleDrive:Proyectos\" $RCLONE_OPTS --include \"*.zip\" --log-file \"$RCLONE_LOG_DIR/rclone_repos.log\""
alias gdrive-repos-debian="rclone sync \"\$HOME/Proyectos/Debian\" \"GoogleDrive:Proyectos/Debian\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_repos_debian.log\""
alias gdrive-repos-omarchy="rclone sync \"\$HOME/Work/Linux/Omarchy\" \"GoogleDrive:Proyectos/Omarchy\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_repos_omarchy.log\""
alias gdrive-repos-loladelacamara="rclone sync \"\$HOME/Proyectos/loladelacamara.es\" \"GoogleDrive:Proyectos/loladelacamara.es\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_repos_loladelacamara.log\""

# -----------------------------------------------------------------------------
# 3.1. GOOGLE DRIVE (UPLOAD - DRY RUN) - SIMULACIONES DE SUBIDA
# -----------------------------------------------------------------------------
alias dry-gdrive-proyectos="rclone sync \"\$HOME/Proyectos\" \"GoogleDrive:Proyectos\" $RCLONE_OPTS --dry-run"
alias dry-gdrive-descargas="rclone sync \"\$HOME/Descargas\" \"GoogleDrive:Descargas\" $RCLONE_OPTS --dry-run"
alias dry-gdrive-documentos="rclone sync \"\$HOME/Documentos\" \"GoogleDrive:Documentos\" $RCLONE_OPTS --dry-run"
alias dry-gdrive-imagenes="rclone sync \"\$HOME/Imágenes\" \"GoogleDrive:Imágenes\" $RCLONE_OPTS --dry-run"
alias dry-gdrive-musica="rclone sync \"\$HOME/Música\" \"GoogleDrive:Música\" $RCLONE_OPTS --dry-run"
alias dry-gdrive-plantillas="rclone sync \"\$HOME/Plantillas\" \"GoogleDrive:Plantillas\" $RCLONE_OPTS --dry-run"
alias dry-gdrive-publico="rclone sync \"\$HOME/Público\" \"GoogleDrive:Público\" $RCLONE_OPTS --dry-run"
alias dry-gdrive-videos="rclone sync \"\$HOME/Vídeos\" \"GoogleDrive:Vídeos\" $RCLONE_OPTS --dry-run"
alias dry-gdrive-kdenlive="rclone sync \"\$HOME/Workspace/Kdenlive/\" \"GoogleDrive:Workspace/Kdenlive\" $RCLONE_OPTS --dry-run"
alias dry-gdrive-repos="rclone sync \"\$HOME/Proyectos\" \"GoogleDrive:Proyectos\" $RCLONE_OPTS --include \"*.zip\" --dry-run"
alias dry-gdrive-repos-debian="rclone sync \"\$HOME/Proyectos/Debian\" \"GoogleDrive:Proyectos/Debian\" $RCLONE_OPTS --dry-run"
alias dry-gdrive-repos-omarchy="rclone sync \"\$HOME/Work/Linux/Omarchy\" \"GoogleDrive:Proyectos/Omarchy\" $RCLONE_OPTS --dry-run"

# -----------------------------------------------------------------------------
# 4. GOOGLE DRIVE (DOWNLOAD) - BAJAR DE LA NUBE
# -----------------------------------------------------------------------------
alias gdrive-proyectos-down="rclone sync \"GoogleDrive:Proyectos\" \"\$HOME/Proyectos\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_proyectos_down.log\""
alias gdrive-descargas-down="rclone sync \"GoogleDrive:Descargas\" \"\$HOME/Descargas\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_descargas_down.log\""
alias gdrive-documentos-down="rclone sync \"GoogleDrive:Documentos\" \"\$HOME/Documentos\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_documentos_down.log\""
alias gdrive-imagenes-down="rclone sync \"GoogleDrive:Imágenes\" \"\$HOME/Imágenes\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_imagenes_down.log\""
alias gdrive-musica-down="rclone sync \"GoogleDrive:Música\" \"\$HOME/Música\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_musica_down.log\""
alias gdrive-plantillas-down="rclone sync \"GoogleDrive:Plantillas\" \"\$HOME/Plantillas\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_plantillas_down.log\""
alias gdrive-publico-down="rclone sync \"GoogleDrive:Público\" \"\$HOME/Público\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_publico_down.log\""
alias gdrive-videos-down="rclone sync \"GoogleDrive:Vídeos\" \"\$HOME/Vídeos\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_videos_down.log\""
alias gdrive-kdenlive-down="rclone sync \"GoogleDrive:Workspace/Kdenlive/\" \"\$HOME/Workspace/Kdenlive/\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_kdenlive_down.log\""
alias gdrive-repos-down="rclone sync \"GoogleDrive:Proyectos\" \"\$HOME/Proyectos\" $RCLONE_OPTS --include \"*.zip\" --log-file \"$RCLONE_LOG_DIR/rclone_repos_down.log\""
alias gdrive-repos-debian-down="rclone sync \"GoogleDrive:Proyectos/Debian\" \"\$HOME/Proyectos/Debian\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_repos_debian_down.log\""
alias gdrive-repos-omarchy-down="rclone sync \"GoogleDrive:Proyectos/Omarchy\" \"\$HOME/Work/Linux/Omarchy\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_repos_omarchy_down.log\""

# -----------------------------------------------------------------------------
# 5. ONEDRIVE (DOWNLOAD) - BAJAR DE LA NUBE
# -----------------------------------------------------------------------------
alias lola-onedrive-documentos-down="rclone sync \"OneDrive:Documentos\" \"\$HOME/Workspace/loladelacamara/Documentos\" $RCLONE_OPTS --log-file \"$RCLONE_LOG_DIR/rclone_lola_onedrive_documentos_down.log\""

# 6. Limpieza de variables temporales para evitar contaminar la shell
unset RCLONE_LOG_DIR
unset RCLONE_OPTS
