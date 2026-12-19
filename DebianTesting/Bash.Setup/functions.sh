#!/bin/bash
# =============================================================================
# FUNCIONES BASH (functions.sh) - Debian Testing (Forky)
# =============================================================================
# Colección de funciones y utilidades para potenciar la terminal.
#
# ÍNDICE:
#   1. Navegación y Gestión de Archivos
#   2. Sistema e Información
#   3. Discos e Imágenes ISO
#   4. Multimedia (Audio, Video, Imágenes)
# =============================================================================

# =============================================================================
# 1. NAVEGACIÓN Y GESTIÓN DE ARCHIVOS
# =============================================================================

# Crea un directorio (incluyendo padres) y entra en él inmediatamente.
mkcd() {
    if [ $# -ne 1 ] || [ -z "$1" ]; then
        echo "Uso: mkcd <nombre_directorio>"
        return 1
    fi
    mkdir -p "$1" && cd "$1"
}

# Sube 'n' niveles en el árbol de directorios (por defecto 1).
up() {
    local limit="${1:-1}"
    if ! [[ "$limit" =~ ^[0-9]+$ ]] || [ "$limit" -lt 1 ]; then
        echo "Uso: up [numero_positivo]"
        return 1
    fi

    local d=""
    local i
    for ((i = 1; i <= limit; i++)); do
        d="${d:+$d/}.."
    done
    cd "$d"
}

# Crea una copia de seguridad con marca temporal.
backup() {
    if [ $# -ne 1 ] || [ ! -e "$1" ]; then
        echo "Uso: backup <archivo_o_directorio>"
        return 1
    fi
    cp -a "${1%/}" "${1%/}.bak-$(date +%Y%m%d-%H%M%S)"
}

# Extractor universal para los formatos comprimidos más comunes.
extract() {
    if [ $# -ne 1 ] || [ ! -f "$1" ]; then
        echo "Uso: extract <archivo_comprimido>"
        return 1
    fi

    case "$1" in
        *.tar.bz2|*.tbz2) tar xjf "$1" ;;
        *.tar.gz|*.tgz)   tar xzf "$1" ;;
        *.tar.xz|*.txz)   tar xJf "$1" ;;
        *.tar.zst)        tar --zstd -xf "$1" ;;
        *.tar.lzma)       tar --lzma -xf "$1" ;;
        *.tar)            tar xf "$1" ;;
        *.bz2)            bunzip2 "$1" ;;
        *.gz)             gunzip "$1" ;;
        *.xz)             unxz "$1" ;;
        *.zst)            unzstd "$1" ;;
        *.lzma)           unlzma "$1" ;;
        *.rar)            unrar x "$1" ;;
        *.zip)            unzip "$1" ;;
        *.Z)              uncompress "$1" ;;
        *.7z)             7z x "$1" ;;
        *)
            echo "❌ '$1' no se puede extraer con esta función"
            return 1
            ;;
    esac
}

# Comprime un archivo o directorio en formato .tar.gz.
compress() {
    if [ $# -ne 1 ] || [ ! -e "$1" ]; then
        echo "Uso: compress <archivo_o_directorio>"
        return 1
    fi
    tar -czf "${1%/}.tar.gz" "${1%/}"
}

alias decompress="tar -xzf"

# =============================================================================
# 2. SISTEMA E INFORMACIÓN
# =============================================================================

# Busca procesos ignorando alias de 'ps' y excluyendo el propio grep.
psgrep() {
    if [ $# -ne 1 ] || [ -z "$1" ]; then
        echo "Uso: psgrep <nombre_proceso>"
        return 1
    fi
    command ps aux | grep -v grep | grep -i -e VSZ -e "$1"
}

# Tamaño legible de archivos/carpetas en el nivel actual, ordenado de mayor a menor.
duh() {
    du -h --max-depth=1 "$@" | sort -hr
}

# Busca en el historial de comandos.
hg() {
    if [ $# -lt 1 ]; then
        echo "Uso: hg <texto_a_buscar>"
        return 1
    fi
    history | grep -i -- "$*"
}

# =============================================================================
# 3. DISCOS E IMÁGENES ISO
# =============================================================================

# Graba una imagen ISO a un dispositivo USB/SD con verificación y confirmación.
iso2sd() {
    if [ $# -ne 2 ]; then
        echo "Uso: iso2sd <archivo_iso> <dispositivo_salida>"
        echo "Ejemplo: iso2sd ~/Debian.iso /dev/sda"
        echo -e "\nDispositivos disponibles:"
        lsblk -d -o NAME,SIZE,MODEL | grep -E '^(sd[a-z]|mmcblk[0-9]+)' || true
        return 1
    fi

    local iso="$1"
    local dev="$2"

    if [ ! -f "$iso" ]; then
        echo "❌ No existe el archivo ISO: $iso"
        return 1
    fi
    if [ ! -b "$dev" ]; then
        echo "❌ No es un dispositivo de bloque válido: $dev"
        return 1
    fi

    echo "📀 Imagen: $iso"
    lsblk -d -o NAME,SIZE,MODEL "$dev"
    echo "⚠️  ADVERTENCIA: Se borrarán TODOS los datos en $dev"
    read -rp "¿Continuar? (s/N): " confirm
    if [[ ! "$confirm" =~ ^[Ss]$ ]]; then
        echo "❌ Cancelado"
        return 0
    fi

    sudo umount "${dev}"* 2>/dev/null || true
    sudo dd bs=4M status=progress oflag=sync if="$iso" of="$dev"
    sync
    sudo eject "$dev" 2>/dev/null || true
    echo "✅ Imagen grabada en $dev"
}

# Formatea un disco completo con GPT + exFAT (compatible Win/Mac/Linux).
format-drive() {
    if [ $# -ne 2 ]; then
        echo "Uso: format-drive <dispositivo> <nombre_etiqueta>"
        echo "Ejemplo: format-drive /dev/sda 'Mi USB'"
        lsblk -d -o NAME,SIZE,MODEL -n
        return 1
    fi

    local dev="$1"
    local label="$2"

    if [ ! -b "$dev" ]; then
        echo "❌ No es un dispositivo de bloque válido: $dev"
        return 1
    fi
    if ! command -v parted &> /dev/null || ! command -v mkfs.exfat &> /dev/null; then
        echo "❌ Faltan dependencias: parted y/o exfatprogs (mkfs.exfat)"
        return 1
    fi

    lsblk -d -o NAME,SIZE,MODEL "$dev"
    echo "⚠️  ADVERTENCIA: Se borrarán TODOS los datos en $dev y se formateará como exFAT ('$label')"
    read -rp "¿Continuar? (s/N): " confirm

    if [[ "$confirm" =~ ^[Ss]$ ]]; then
        echo "🗑️  Desmontando, limpiando y creando partición GPT..."
        sudo umount "${dev}"* 2>/dev/null || true
        sudo wipefs -a "$dev"
        sudo dd if=/dev/zero of="$dev" bs=1M count=10 status=progress
        sudo parted -s "$dev" mklabel gpt
        sudo parted -s "$dev" mkpart primary 1MiB 100%

        local partition
        if [[ "$dev" == *"nvme"* || "$dev" == *"mmcblk"* ]]; then
            partition="${dev}p1"
        else
            partition="${dev}1"
        fi

        sudo partprobe "$dev" || true
        sudo udevadm settle || true

        echo "💾 Formateando $partition como exFAT..."
        sudo mkfs.exfat -n "$label" "$partition"
        echo "✅ Listo: $dev ($label)"
    else
        echo "❌ Cancelado"
    fi
}

# =============================================================================
# 4. MULTIMEDIA (AUDIO, VIDEO, IMÁGENES)
# =============================================================================

# Convierte grabaciones WebM (GNOME Screencast) a MP4 compatible (H.264 + AAC).
webm2mp4() {
    if [ $# -ne 1 ] || [ ! -f "$1" ]; then
        echo "Uso: webm2mp4 <archivo.webm>"
        return 1
    fi
    if ! command -v ffmpeg &> /dev/null; then
        echo "❌ Faltan dependencias: ffmpeg"
        return 1
    fi

    local input="$1"
    local output="${input%.webm}.mp4"
    ffmpeg -i "$input" -c:v libx264 -preset slow -crf 22 -c:a aac -b:a 192k "$output"
}

# Re-codifica video a 1080p preservando relación de aspecto (H.264).
transcode-video-1080p() {
    if [ $# -ne 1 ] || [ ! -f "$1" ]; then
        echo "Uso: transcode-video-1080p <video>"
        return 1
    fi
    if ! command -v ffmpeg &> /dev/null; then
        echo "❌ Falta ffmpeg"
        return 1
    fi

    echo "🎬 Transcodificando a 1080p..."
    ffmpeg -i "$1" -vf "scale=-2:1080" -c:v libx264 -preset fast -crf 23 -c:a copy "${1%.*}-1080p.mp4"
    echo "✅ Terminado: ${1%.*}-1080p.mp4"
}

# Re-codifica video a 4K/alta compresión (H.265 / HEVC).
transcode-video-4K() {
    if [ $# -ne 1 ] || [ ! -f "$1" ]; then
        echo "Uso: transcode-video-4K <video>"
        return 1
    fi
    if ! command -v ffmpeg &> /dev/null; then
        echo "❌ Falta ffmpeg"
        return 1
    fi

    echo "🎬 Transcodificando a H.265..."
    ffmpeg -i "$1" -c:v libx265 -preset slow -crf 24 -c:a aac -b:a 192k "${1%.*}-optimized.mp4"
    echo "✅ Terminado: ${1%.*}-optimized.mp4"
}

# Helper interno para detectar ImageMagick 7 (magick) o 6 (convert)
_bash_setup_img_cmd() {
    if command -v magick &> /dev/null; then
        echo "magick"
    elif command -v convert &> /dev/null; then
        echo "convert"
    else
        return 1
    fi
}

# Optimizar imagen a JPG (Calidad Alta)
img2jpg() {
    if [ $# -lt 1 ] || [ ! -f "$1" ]; then
        echo "Uso: img2jpg <imagen> [opciones_imagemagick]"
        return 1
    fi
    local im_cmd
    im_cmd=$(_bash_setup_img_cmd) || { echo "❌ Falta ImageMagick (magick/convert)"; return 1; }

    local img="$1"; shift
    echo "🖼️  Optimizando a JPG (Alta Calidad)..."
    "$im_cmd" "$img" "$@" -quality 95 -strip "${img%.*}-optimized.jpg"
    echo "✅ ${img%.*}-optimized.jpg"
}

# Optimizar imagen a JPG (Pequeño/Web, máx 1080px de ancho)
img2jpg-small() {
    if [ $# -lt 1 ] || [ ! -f "$1" ]; then
        echo "Uso: img2jpg-small <imagen> [opciones_imagemagick]"
        return 1
    fi
    local im_cmd
    im_cmd=$(_bash_setup_img_cmd) || { echo "❌ Falta ImageMagick (magick/convert)"; return 1; }

    local img="$1"; shift
    echo "🖼️  Optimizando a JPG (Web/Small)..."
    "$im_cmd" "$img" "$@" -resize '1080x>' -quality 95 -strip "${img%.*}-optimized.jpg"
    echo "✅ ${img%.*}-optimized.jpg"
}

# Optimizar PNG (Compresión máxima sin pérdida)
img2png() {
    if [ $# -lt 1 ] || [ ! -f "$1" ]; then
        echo "Uso: img2png <imagen> [opciones_imagemagick]"
        return 1
    fi
    local im_cmd
    im_cmd=$(_bash_setup_img_cmd) || { echo "❌ Falta ImageMagick (magick/convert)"; return 1; }

    local img="$1"; shift
    echo "🖼️  Optimizando PNG..."
    "$im_cmd" "$img" "$@" -strip -define png:compression-filter=5 \
        -define png:compression-level=9 \
        -define png:compression-strategy=1 \
        -define png:exclude-chunk=all \
        "${img%.*}-optimized.png"
    echo "✅ ${img%.*}-optimized.png"
}

# =============================================================================
# MENSAJE DE CARGA (Solo en shells interactivas)
# =============================================================================
if [[ $- == *i* ]] && [ -z "${BASH_SETUP_QUIET:-}" ]; then
    echo "✅ Funciones cargadas: 📂 Navegación, 💻 Sistema, 💾 Disco, 🎬 Multimedia"
fi
