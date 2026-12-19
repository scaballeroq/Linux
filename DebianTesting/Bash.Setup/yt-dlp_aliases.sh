#!/bin/bash
# =============================================================================
# FUNCIONES PARA YT-DLP (yt-dlp_aliases.sh) - Debian Testing (Forky)
# =============================================================================
# Resolución diferida de Deno/yt-dlp para no ralentizar el arranque de la shell.

YT_BROWSER="${YT_BROWSER:-firefox}"

_ytdlp_js_runtime_arg() {
    if command -v deno &> /dev/null; then
        echo "--js-runtimes deno"
    elif [ -x "$HOME/.local/share/mise/installs/deno/latest/bin/deno" ]; then
        echo "--js-runtimes deno:$HOME/.local/share/mise/installs/deno/latest/bin/deno"
    fi
}

_ytdlp_run() {
    if ! command -v yt-dlp &> /dev/null; then
        echo "❌ yt-dlp no está instalado."
        return 1
    fi
    local js_arg
    js_arg=$(_ytdlp_js_runtime_arg)
    # shellcheck disable=SC2086
    yt-dlp $js_arg --rm-cache-dir "$@"
}

# 1. DESCARGA DE VÍDEO (hasta 1080p en MP4)
ytvideo() {
    _ytdlp_run -f 'bestvideo[height<=1080]+bestaudio/best[height<=1080]' \
        --merge-output-format mp4 "$@"
}

# 2. DESCARGA DE AUDIO (MP3 máxima calidad)
ytaudio() {
    _ytdlp_run -f 'ba' -x --audio-format mp3 --audio-quality 0 "$@"
}

# 3. LISTAS DE REPRODUCCIÓN (MP4 con cookies de navegador)
ytlista() {
    _ytdlp_run -f 'bestvideo[height<=1080]+bestaudio/best[height<=1080]' \
        --merge-output-format mp4 --cookies-from-browser "$YT_BROWSER" \
        -o '%(playlist_index)s - %(title)s.%(ext)s' --yes-playlist "$@"
}

# Lista de reproducción en MP3
ytlista-audio() {
    _ytdlp_run -f 'ba' -x --audio-format mp3 --audio-quality 0 \
        --cookies-from-browser "$YT_BROWSER" \
        -o '%(playlist_index)s - %(title)s.%(ext)s' --yes-playlist "$@"
}

# 4. SUBTÍTULOS Y AVANZADO (Optimizado para español)
ytdl-subs() {
    _ytdlp_run -f 'bestvideo[height<=1080]+bestaudio/best[height<=1080]' \
        --merge-output-format mp4 --impersonate chrome \
        --write-auto-subs --embed-subs --sub-langs 'es.*' --convert-subs srt \
        --cookies-from-browser "$YT_BROWSER" --sleep-subtitles 15 "$@"
}

if [[ $- == *i* ]] && [ -z "${BASH_SETUP_QUIET:-}" ]; then
    echo "✅ Funciones de yt-dlp cargadas ($YT_BROWSER)"
fi
