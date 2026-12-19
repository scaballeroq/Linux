#!/usr/bin/env bash
# opencode.sh - Instalación de OpenCode AI CLI/Editor para Debian Testing (Forky)

set -euo pipefail

DEFAULT_VERSION="1.18.13"
OPENCODE_VERSION="$DEFAULT_VERSION"

SUDO=""
if [ "${EUID:-$(id -u)}" -ne 0 ]; then
    if command -v sudo >/dev/null 2>&1; then
        SUDO="sudo"
    fi
fi

show_help() {
    cat <<EOF
Uso: $0 [VERSIÓN | OPCIÓN]

Instala OpenCode AI CLI en ~/.local/bin o ~/.opencode/bin para Debian Testing (Forky).

Opciones:
  [VERSIÓN]             Versión a instalar (por defecto: $DEFAULT_VERSION, o 'latest').
  --version, -v VER     Especifica la versión a instalar.
  --status, -s          Muestra si OpenCode está instalado y su versión actual.
  --help, -h            Muestra esta ayuda.
EOF
}

find_opencode_bin() {
    if command -v opencode >/dev/null 2>&1; then
        command -v opencode
    elif [ -x "$HOME/.local/bin/opencode" ]; then
        printf '%s\n' "$HOME/.local/bin/opencode"
    elif [ -x "$HOME/.opencode/bin/opencode" ]; then
        printf '%s\n' "$HOME/.opencode/bin/opencode"
    fi
}

show_status() {
    echo "=== Estado de OpenCode (Debian Testing) ==="
    local bin
    bin=$(find_opencode_bin || true)
    if [ -n "$bin" ]; then
        echo "• Binario:      $bin"
        echo "• Versión:      $("$bin" --version 2>/dev/null || echo 'desconocida')"
    else
        echo "• OpenCode:     no instalado"
    fi
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --help|-h)
            show_help
            exit 0
            ;;
        --status|-s)
            show_status
            exit 0
            ;;
        --version|-v)
            if [ "$#" -lt 2 ]; then
                echo "❌ Falta el valor para $1" >&2
                exit 1
            fi
            OPENCODE_VERSION="$2"
            shift 2
            ;;
        -*)
            echo "Opción desconocida: $1" >&2
            show_help >&2
            exit 1
            ;;
        *)
            OPENCODE_VERSION="$1"
            shift
            ;;
    esac
done

export PATH="$HOME/.local/bin:$HOME/.opencode/bin:$PATH"

# Comprobar idempotencia si se pidió una versión concreta
existing_bin=$(find_opencode_bin || true)
if [ -n "$existing_bin" ] && [ "$OPENCODE_VERSION" != "latest" ]; then
    current_ver=$("$existing_bin" --version 2>/dev/null || true)
    if [[ "$current_ver" == *"$OPENCODE_VERSION"* ]]; then
        echo "✅ OpenCode $OPENCODE_VERSION ya está instalado en $existing_bin."
        exit 0
    fi
fi

echo "🤖 Instalando OpenCode (Versión: $OPENCODE_VERSION)..."

# 1. Asegurar dependencias mínimas en Debian (curl, ca-certificates)
missing_deps=()
for pkg in curl ca-certificates; do
    if ! dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "install ok installed"; then
        missing_deps+=("$pkg")
    fi
done

if [ "${#missing_deps[@]}" -gt 0 ]; then
    if [ "${EUID:-$(id -u)}" -ne 0 ] && [ -z "$SUDO" ]; then
        echo "❌ Error: 'sudo' no está disponible para instalar: ${missing_deps[*]}" >&2
        exit 1
    fi
    echo "ℹ️ Instalando dependencias (${missing_deps[*]})..."
    $SUDO apt-get update -qq
    $SUDO apt-get install -y "${missing_deps[@]}"
fi

# 2. Descargar e instalar OpenCode con limpieza garantizada
TMP_INSTALLER=$(mktemp "${TMPDIR:-/tmp}/opencode-install.XXXXXX.sh")
trap 'rm -f -- "$TMP_INSTALLER"' EXIT

echo "⬇️ Descargando instalador oficial de OpenCode..."
curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 https://opencode.ai/install -o "$TMP_INSTALLER"
bash -n "$TMP_INSTALLER"

echo "⚙️ Ejecutando instalador (versión: $OPENCODE_VERSION)..."
if [ "$OPENCODE_VERSION" = "latest" ]; then
    bash "$TMP_INSTALLER"
else
    VERSION="$OPENCODE_VERSION" bash "$TMP_INSTALLER"
fi

# 3. Verificación
echo "================================================================="
installed_bin=$(find_opencode_bin || true)
if [ -n "$installed_bin" ]; then
    echo "✅ OpenCode instalado con éxito en $installed_bin:"
    "$installed_bin" --version 2>/dev/null || true
else
    echo "✅ Instalación finalizada. Reinicia la terminal para disponer del comando 'opencode'."
fi
echo "================================================================="
