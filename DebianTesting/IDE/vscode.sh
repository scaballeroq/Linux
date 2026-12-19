#!/usr/bin/env bash
# vscode.sh - Instalación de Visual Studio Code para Debian Testing (Forky) + Wayland

set -euo pipefail

SUDO=""
if [ "${EUID:-$(id -u)}" -ne 0 ]; then
    if command -v sudo >/dev/null 2>&1; then
        SUDO="sudo"
    fi
fi

KEYRING_PATH="/etc/apt/keyrings/packages.microsoft.gpg"
SOURCES_DEB822="/etc/apt/sources.list.d/vscode.sources"
LEGACY_LIST="/etc/apt/sources.list.d/vscode.list"
FLAGS_FILE="$HOME/.config/code-flags.conf"

show_help() {
    cat <<EOF
Uso: $0 [OPCIÓN]

Instala Visual Studio Code desde el repositorio oficial de Microsoft usando
formato DEB822 (.sources) y configura el soporte Wayland nativo (Ozone).

Opciones:
  (sin argumentos)    Configura el repositorio DEB822, instala VS Code y flags Wayland.
  --status, -s        Muestra el estado del paquete, repositorio DEB822 y flags Wayland.
  --help, -h          Muestra esta ayuda.
EOF
}

show_status() {
    echo "=== Estado de Visual Studio Code (Debian Testing) ==="
    if command -v code >/dev/null 2>&1; then
        echo "• VS Code:      $(code --version 2>/dev/null | head -n1 || echo 'instalado')"
    else
        echo "• VS Code:      no instalado"
    fi
    if [ -f "$SOURCES_DEB822" ]; then
        echo "• Repo DEB822:  activo ($SOURCES_DEB822)"
    elif [ -f "$LEGACY_LIST" ]; then
        echo "• Repo legacy:  activo ($LEGACY_LIST - se recomienda migrar a DEB822)"
    else
        echo "• Repositorio:  no configurado"
    fi
    if [ -f "$KEYRING_PATH" ]; then
        echo "• Clave GPG:    presente ($KEYRING_PATH)"
    else
        echo "• Clave GPG:    ausente"
    fi
    if [ -f "$FLAGS_FILE" ] && grep -q -- "--ozone-platform" "$FLAGS_FILE"; then
        echo "• Wayland flag: configurado ($FLAGS_FILE)"
    else
        echo "• Wayland flag: no configurado"
    fi
}

case "${1:-}" in
    --help|-h)
        show_help
        exit 0
        ;;
    --status|-s)
        show_status
        exit 0
        ;;
    "") ;;
    *)
        echo "Opción desconocida: $1" >&2
        show_help >&2
        exit 1
        ;;
esac

if [ "${EUID:-$(id -u)}" -ne 0 ] && [ -z "$SUDO" ]; then
    echo "❌ Error: 'sudo' no está disponible para configurar repositorios APT." >&2
    exit 1
fi

echo "ℹ️ Configurando Visual Studio Code (Repositorio Oficial DEB822)..."

# 1. Instalar dependencias mínimas solo si faltan
DEPS=(curl gpg ca-certificates)
missing_deps=()
for pkg in "${DEPS[@]}"; do
    if ! dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "install ok installed"; then
        missing_deps+=("$pkg")
    fi
done

if [ "${#missing_deps[@]}" -gt 0 ]; then
    $SUDO apt-get update -qq
    $SUDO apt-get install -y "${missing_deps[@]}"
fi

# 2. Añadir clave GPG en /etc/apt/keyrings usando archivo temporal seguro
if [ ! -f "$KEYRING_PATH" ]; then
    echo "ℹ️ Descargando clave GPG de Microsoft..."
    tmp_gpg=$(mktemp "${TMPDIR:-/tmp}/microsoft-gpg.XXXXXX")
    trap 'rm -f -- "$tmp_gpg"' EXIT
    curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor >"$tmp_gpg"
    $SUDO install -D -o root -g root -m 0644 "$tmp_gpg" "$KEYRING_PATH"
    rm -f -- "$tmp_gpg"
    trap - EXIT
fi

# 3. Configurar repositorio en formato moderno DEB822 (.sources) y limpiar .list legado
ARCH=$(dpkg --print-architecture)
if [ ! -f "$SOURCES_DEB822" ]; then
    echo "ℹ️ Añadiendo repositorio DEB822 en $SOURCES_DEB822..."
    $SUDO tee "$SOURCES_DEB822" >/dev/null <<EOF
Types: deb
URIs: https://packages.microsoft.com/repos/code
Suites: stable
Components: main
Architectures: $ARCH
Signed-By: $KEYRING_PATH
EOF
fi

if [ -f "$LEGACY_LIST" ]; then
    echo "ℹ️ Eliminando archivo .list heredado ($LEGACY_LIST)..."
    $SUDO rm -f "$LEGACY_LIST"
fi

# 4. Instalar o actualizar paquete code
$SUDO apt-get update -qq
$SUDO apt-get install -y code

# 5. Habilitar Wayland nativo en GNOME (Electron Ozone) si no está configurado
mkdir -p "$HOME/.config"
if [ ! -f "$FLAGS_FILE" ]; then
    printf '%s\n' "--ozone-platform-hint=auto" >"$FLAGS_FILE"
    echo "ℹ️ Soporte Wayland nativo activado en $FLAGS_FILE"
elif ! grep -q -- "--ozone-platform" "$FLAGS_FILE"; then
    printf '%s\n' "--ozone-platform-hint=auto" >>"$FLAGS_FILE"
    echo "ℹ️ Añadido --ozone-platform-hint=auto a $FLAGS_FILE"
fi

echo "✅ Visual Studio Code instalado correctamente ($(code --version | head -n1))."
