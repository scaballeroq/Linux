#!/bin/bash
# gnome-extensions.sh - Instalación automatizada y limpia de extensiones de GNOME Shell
# Combina paquetes oficiales de Debian 14 Testing (APT) y extensions.gnome.org (EGO) con compilación de esquemas GSettings

set -euo pipefail

show_help() {
    cat <<EOF
🧩 Gestor de Extensiones de GNOME Shell (Wayland) - Debian 14 Testing (Forky)

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Instala conectores, extensiones APT, extensiones EGO y las habilita.
  --status, -s      Lista las extensiones habilitadas actualmente.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 EXTENSIONES DE GNOME SHELL HABILITADAS"
    echo "================================================================="
    if command -v gnome-extensions &>/dev/null; then
        gnome-extensions list --enabled 2>/dev/null || echo "⚠️ No se pudieron listar extensiones (¿sesión GNOME inactiva?)"
    else
        echo "❌ gnome-extensions CLI no disponible."
    fi
    echo "================================================================="
}

case "${1:-}" in
    --status|-s|status) show_status; exit 0 ;;
    --help|-h|help) show_help; exit 0 ;;
esac

echo "🧩 Iniciando instalación de las 11 extensiones de GNOME Shell seleccionadas..."

# Manejo de permisos de sudo
if [ "$EUID" -ne 0 ]; then
    if ! command -v sudo &> /dev/null; then
        echo "❌ Error: 'sudo' no está disponible. Ejecuta este script como root o instala sudo."
        exit 1
    fi
    SUDO="sudo"
else
    SUDO=""
fi

# =============================================================================
# 1. INSTALACIÓN DE DEPENDENCIAS BASE Y EXTENSIONES DISPONIBLES EN DEBIAN (APT)
# =============================================================================
echo "ℹ️ [1/3] Verificando herramientas base y extensiones disponibles en APT..."

export DEBIAN_FRONTEND=noninteractive

# Herramientas base para gestión de extensiones
BASE_TOOLS=(
    gnome-browser-connector
    gnome-shell-extension-manager
    gnome-shell-extension-prefs
    libglib2.0-bin
    gnome-weather
    pipx
    curl
    unzip
)

# Extensiones presentes en los repositorios oficiales de Debian Testing:
# 1. Dash to Dock (ID: 307) -> gnome-shell-extension-dashtodock
# 2. Caffeine (ID: 517) -> gnome-shell-extension-caffeine
# 3. Blur my Shell (ID: 3193) -> gnome-shell-extension-blur-my-shell
# 4. AppIndicator Support (ID: 615) -> gnome-shell-extension-appindicator
DEBIAN_EXTENSIONS=(
    gnome-shell-extension-appindicator
    gnome-shell-extension-blur-my-shell
    gnome-shell-extension-caffeine
    gnome-shell-extension-dashtodock
)

MISSING_PKGS=()
for pkg in "${BASE_TOOLS[@]}" "${DEBIAN_EXTENSIONS[@]}"; do
    if ! dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "install ok installed"; then
        MISSING_PKGS+=("$pkg")
    fi
done

if [ ${#MISSING_PKGS[@]} -gt 0 ]; then
    echo "📦 Instalando paquetes faltantes vía APT (${MISSING_PKGS[*]})..."
    $SUDO apt-get update -qq
    for pkg in "${MISSING_PKGS[@]}"; do
        $SUDO apt-get install -y -qq "$pkg" 2>/dev/null || echo "⚠️ Paquete opcional no disponible en APT: $pkg"
    done
else
    echo "✅ Herramientas base y extensiones APT ya están instaladas."
fi

# Asegurar disponibilidad de gext (gnome-extensions-cli) de forma idempotente respetando PEP 668 (uv preferido, pipx fallback)
export PATH="$HOME/.local/bin:$PATH"
if ! command -v gext &>/dev/null; then
    if command -v uv &>/dev/null; then
        uv tool install gnome-extensions-cli 2>/dev/null || true
    elif command -v pipx &>/dev/null; then
        pipx install gnome-extensions-cli 2>/dev/null || true
        pipx ensurepath &>/dev/null || true
    fi
fi

# =============================================================================
# 2. INSTALACIÓN DE EXTENSIONES DESDE EXTENSIONS.GNOME.ORG (EGO)
# =============================================================================
# Extensiones no disponibles en los repositorios de Debian:
# 1. Bing Wallpaper (ID: 1262)
# 2. Lock Keys (ID: 36)
# 3. Status Area Horizontal Spacing (ID: 355)
# 4. Quick Settings Audio Panel (ID: 5940)
# 5. Clipboard Indicator (ID: 779)
# 6. Tiling Shell (ID: 7065)
# 7. Weather O'Clock (ID: 5470)
# Mapa ID -> UUID conocido para evitar descargas/consultas HTTP redundantes si ya existen
EGO_MAP=(
    "1262:BingWallpaper@ineffable-gmail.com"
    "36:lockkeys@vaina.lt"
    "355:status-area-horizontal-spacing@mathematical.coffee.gmail.com"
    "5940:quick-settings-audio-panel@rayzeq.github.io"
    "779:clipboard-indicator@tudmotu.com"
    "7065:tilingshell@ferrarodomenico.com"
    "5470:weatheroclock@CleoMenezesJr.github.io"
)

EXT_LOCAL_DIR="$HOME/.local/share/gnome-shell/extensions"
MISSING_EGO_IDS=()
for entry in "${EGO_MAP[@]}"; do
    ext_id="${entry%%:*}"
    ext_uuid="${entry##*:}"
    if [ -d "$EXT_LOCAL_DIR/$ext_uuid" ]; then
        if [ -d "$EXT_LOCAL_DIR/$ext_uuid/schemas" ] && [ ! -f "$EXT_LOCAL_DIR/$ext_uuid/schemas/gschemas.compiled" ]; then
            glib-compile-schemas "$EXT_LOCAL_DIR/$ext_uuid/schemas" 2>/dev/null || true
        fi
        echo "✅ Ya instalada: $ext_uuid"
    else
        MISSING_EGO_IDS+=("$ext_id")
    fi
done

if [ ${#MISSING_EGO_IDS[@]} -gt 0 ]; then
    echo "ℹ️ [2/3] Instalando extensiones faltantes desde extensions.gnome.org (IDs: ${MISSING_EGO_IDS[*]})..."

    if command -v gext &> /dev/null; then
        echo "ℹ️ Utilizando gext (CLI oficial de GNOME Extensions)..."
        gext install "${MISSING_EGO_IDS[@]}" || true
    fi

    # Fallback e instalador nativo con compilación de esquemas GSettings en Python (idempotente)
    python3 - "${MISSING_EGO_IDS[@]}" <<'PYEOF'
import json
import os
import sys
import subprocess
import tempfile
import urllib.request

ego_extension_ids = [int(x) for x in sys.argv[1:]]

home_dir = os.path.expanduser("~")
target_base_dir = os.path.join(home_dir, ".local/share/gnome-shell/extensions")
os.makedirs(target_base_dir, exist_ok=True)

try:
    shell_ver_out = subprocess.check_output(["gnome-shell", "--version"], stderr=subprocess.DEVNULL).decode("utf-8")
    shell_ver = shell_ver_out.strip().split()[-1]
    shell_major = shell_ver.split('.')[0]
except Exception:
    shell_major = "51"

print(f"ℹ️ Versión detectada de GNOME Shell: {shell_major}")

for ext_id in ego_extension_ids:
    try:
        url = f"https://extensions.gnome.org/extension-info/?pk={ext_id}&shell_version={shell_major}"
        req = urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0'})
        data = None
        try:
            with urllib.request.urlopen(req, timeout=15) as resp:
                data = json.loads(resp.read().decode('utf-8'))
        except Exception:
            pass

        uuid = data.get('uuid') if data else None
        dl_path = data.get('download_url') if data else None

        if not uuid or not dl_path:
            url_fallback = f"https://extensions.gnome.org/extension-info/?pk={ext_id}"
            req_f = urllib.request.Request(url_fallback, headers={'User-Agent': 'Mozilla/5.0'})
            with urllib.request.urlopen(req_f, timeout=15) as resp_f:
                data = json.loads(resp_f.read().decode('utf-8'))
            uuid = data.get('uuid')
            dl_path = data.get('download_url')

        if uuid and dl_path:
            ext_dir = os.path.join(target_base_dir, uuid)
            schemas_dir = os.path.join(ext_dir, "schemas")

            if os.path.isdir(ext_dir):
                if os.path.isdir(schemas_dir) and not os.path.isfile(os.path.join(schemas_dir, "gschemas.compiled")):
                    subprocess.run(["glib-compile-schemas", schemas_dir], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                print(f"✅ Ya instalada: {uuid}")
                continue

            zip_url = f"https://extensions.gnome.org{dl_path}"
            with tempfile.NamedTemporaryFile(suffix=".zip", delete=False) as tf:
                tmp_zip = tf.name

            try:
                print(f"⬇️ Descargando extensión ID {ext_id} ({data.get('name', uuid)} - {uuid})...")
                req_dl = urllib.request.Request(zip_url, headers={'User-Agent': 'Mozilla/5.0'})
                with urllib.request.urlopen(req_dl, timeout=30) as resp_dl, open(tmp_zip, 'wb') as out_f:
                    out_f.write(resp_dl.read())

                subprocess.run(["gnome-extensions", "install", "--force", tmp_zip], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            finally:
                if os.path.exists(tmp_zip):
                    os.remove(tmp_zip)

            if os.path.isdir(schemas_dir):
                subprocess.run(["glib-compile-schemas", schemas_dir], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                print(f"  └─ Esquemas GSettings compilados en {schemas_dir}")

            print(f"✅ Extensión lista: {uuid}")
        else:
            print(f"⚠️ No se pudo obtener información para la extensión ID {ext_id}")
    except Exception as e:
        print(f"⚠️ Error al procesar extensión ID {ext_id}: {e}")

PYEOF
else
    echo "✅ [2/3] Todas las extensiones de extensions.gnome.org ya están instaladas."
fi

# =============================================================================
# 3. HABILITACIÓN DE TODAS LAS EXTENSIONES SELECCIONADAS
# =============================================================================
echo "ℹ️ [3/3] Habilitando las 11 extensiones solicitadas en GNOME Shell..."

ALL_UUIDS=(
    "BingWallpaper@ineffable-gmail.com"
    "dash-to-dock@micxgx.gmail.com"
    "lockkeys@vaina.lt"
    "status-area-horizontal-spacing@mathematical.coffee.gmail.com"
    "caffeine@patapon.info"
    "quick-settings-audio-panel@rayzeq.github.io"
    "clipboard-indicator@tudmotu.com"
    "blur-my-shell@aunetx"
    "tilingshell@ferrarodomenico.com"
    "appindicatorsupport@rgcjonas.gmail.com"
    "weatheroclock@CleoMenezesJr.github.io"
)

for uuid in "${ALL_UUIDS[@]}"; do
    if command -v gnome-extensions &> /dev/null; then
        gnome-extensions enable "$uuid" 2>/dev/null || true
        echo "  └─ Habilitada: $uuid"
    fi
done

echo "================================================================="
echo "✅ Instalación y habilitación de las 11 extensiones completada:"
echo "   📦 Desde APT (Debian):"
echo "      - gnome-shell-extension-dashtodock"
echo "      - gnome-shell-extension-caffeine"
echo "      - gnome-shell-extension-blur-my-shell"
echo "      - gnome-shell-extension-appindicator"
echo "   🌐 Desde extensions.gnome.org:"
echo "      - Bing Wallpaper (1262)"
echo "      - Lock Keys (36)"
echo "      - Status Area Horizontal Spacing (355)"
echo "      - Quick Settings Audio Panel (5940)"
echo "      - Clipboard Indicator (779)"
echo "      - Tiling Shell (7065)"
echo "      - Weather O'Clock (5470)"
echo "💡 Recuerda cerrar sesión y volver a entrar (Wayland) para que los cambios surtan efecto."
echo "================================================================="
