#!/bin/bash
# fonts.sh - Instalación de Nerd Fonts de Desarrollo (Idempotente) para Debian Testing

set -euo pipefail

FONT_DIR="$HOME/.local/share/fonts"
FONTS=("JetBrainsMono" "FiraCode" "CascadiaCode" "Meslo" "Hack")

show_help() {
    cat <<EOF
🔤 Instalador de Nerd Fonts - Debian Testing

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Descarga e instala JetBrainsMono, FiraCode, CascadiaCode, Meslo y Hack Nerd Fonts.
  --status, -s      Muestra qué Nerd Fonts están instaladas en ~/.local/share/fonts.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE NERD FONTS ($FONT_DIR)"
    echo "================================================================="
    for font in "${FONTS[@]}"; do
        if [ -d "$FONT_DIR" ] && find "$FONT_DIR" -maxdepth 2 -iname "*${font}*" \( -iname "*.ttf" -o -iname "*.otf" \) -print -quit 2>/dev/null | grep -q .; then
            echo "  • $font: ✅ Instalada"
        else
            echo "  • $font: ❌ No instalada"
        fi
    done
    echo "================================================================="
}

case "${1:-}" in
    --status|-s|status) show_status; exit 0 ;;
    --help|-h|help) show_help; exit 0 ;;
esac

mkdir -p "$FONT_DIR"
TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

echo "ℹ️ Verificando e instalando Nerd Fonts..."
UPDATED=false

for font in "${FONTS[@]}"; do
    if find "$FONT_DIR" -maxdepth 2 -iname "*${font}*" \( -iname "*.ttf" -o -iname "*.otf" \) -print -quit 2>/dev/null | grep -q .; then
        echo "✅ $font ya está instalada. Saltando..."
    else
        echo "⬇️ Descargando $font..."
        URL="https://github.com/ryanoasis/nerd-fonts/releases/latest/download/$font.zip"
        curl -fsSL -o "$TMP_DIR/$font.zip" "$URL"

        echo "📦 Extrayendo $font..."
        unzip -q -o "$TMP_DIR/$font.zip" -d "$FONT_DIR"
        rm -f "$TMP_DIR/$font.zip"
        UPDATED=true
    fi
done

# Eliminar archivos innecesarios (txt, md) que a veces vienen en los zips
find "$FONT_DIR" -maxdepth 2 \( -name "*.txt" -o -name "*.md" \) -delete 2>/dev/null || true

if [ "$UPDATED" = true ]; then
    echo "ℹ️ Actualizando caché de fuentes..."
    fc-cache -f
fi

echo "✅ Fuentes instaladas y actualizadas correctamente."
