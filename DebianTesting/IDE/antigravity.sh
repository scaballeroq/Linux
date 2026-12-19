#!/usr/bin/env bash
# ==============================================================================
# antigravity.sh - Instalador y gestor optimizado de Google Antigravity Desktop 2.0
# ==============================================================================
# Optimizado para estación de trabajo Debian 14 Testing (Forky) + GNOME Wayland:
# • Wrapper nativo Wayland (Ozone Wayland, IME v3 para acentos/ñ, decoraciones).
# • Aceleración GPU AMD Radeon (Mesa RADV/RadeonSI, VA-API, rasterización GPU).
# • Integración con GNOME Shell (Keyring libsecret, buscador, acción Modo Seguro).
# • Despliegue atómico con rollback, bloqueo flock y mínima escritura en SSD NVMe
#   (descarga en tmpfs/RAM cuando hay espacio y extracción directa en /opt).
# • Compatible con instalaciones previas (LinuxCapable v1) y flags de usuario en
#   ~/.config/antigravity-flags.conf.
# ==============================================================================

set -euo pipefail

readonly HELPER_PATH='/usr/local/bin/update-antigravity'
readonly HELPER_MARKER_V2='# DebianTesting-Managed: google-antigravity-desktop-helper-v2'
readonly HELPER_MARKER_V1='# LinuxCapable-Managed: google-antigravity-desktop-helper-v1'
readonly INSTALL_ROOT='/opt/antigravity'
readonly COMMAND_PATH='/usr/local/bin/antigravity'
readonly DESKTOP_FILE='/usr/share/applications/antigravity.desktop'
readonly ICON_FILE='/usr/share/icons/hicolor/512x512/apps/antigravity.png'
readonly DOWNLOAD_PAGE='https://antigravity.google/download'

if [ "${EUID:-$(id -u)}" -ne 0 ]; then
    SUDO='sudo'
else
    SUDO=''
fi

require_sudo() {
    if [ -n "$SUDO" ] && ! command -v sudo >/dev/null 2>&1; then
        echo "❌ Error: 'sudo' no está disponible y se requieren privilegios de administrador." >&2
        exit 1
    fi
}

show_help() {
    cat <<EOF
🚀 Instalador Optimizado de Google Antigravity Desktop 2.0
   Debian Testing (Forky) · GNOME Wayland · AMD Ryzen / Radeon Vega

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Instala dependencias faltantes, despliega el helper de actualización
                    y realiza la instalación/actualización optimizada de Antigravity.
  --status, -s      Muestra el estado completo de la instalación y optimizaciones (sin sudo).
  --check, -c       Comprueba si hay una versión más reciente disponible en Google (sin sudo).
  --force, -f       Fuerza la reinstalación/reparación aunque ya esté en la última versión.
  --only-helper     Solo actualiza el helper /usr/local/bin/update-antigravity y la
                    integración Wayland/GNOME si Antigravity ya está instalado.
  --uninstall       Desinstala de forma limpia Antigravity y su helper (conserva ~/.config).
  --help, -h        Muestra este mensaje de ayuda.

Personalización por usuario:
  Añade flags adicionales de Electron/Chromium (uno por línea) en:
    ~/.config/antigravity-flags.conf

Variables de entorno de diagnóstico en tiempo de ejecución:
  ANTIGRAVITY_NO_CUSTOM_FLAGS=1  Arranca sin flags automáticos (modo seguro).
  ANTIGRAVITY_FORCE_X11=1        Fuerza X11/XWayland en lugar de Wayland nativo.
  ANTIGRAVITY_DISABLE_GPU=1      Desactiva flags de aceleración GPU/VA-API.
EOF
}

detect_platform() {
    case "$(uname -m)" in
        x86_64 | amd64) printf '%s\n' 'linux-x64' ;;
        aarch64 | arm64) printf '%s\n' 'linux-arm' ;;
        *)
            echo "❌ Arquitectura no soportada: $(uname -m)" >&2
            exit 1
            ;;
    esac
}

detect_expected_top_dir() {
    case "$1" in
        linux-x64) printf '%s\n' 'Antigravity-x64' ;;
        linux-arm) printf '%s\n' 'Antigravity-arm64' ;;
    esac
}

detect_amd_gpu() {
    if [ -d /sys/module/amdgpu ]; then
        return 0
    fi
    local vendor_file
    for vendor_file in /sys/class/drm/card*/device/vendor; do
        [ -r "$vendor_file" ] || continue
        if [ "$(cat "$vendor_file" 2>/dev/null || true)" = '0x1002' ]; then
            return 0
        fi
    done
    return 1
}

read_installed_version() {
    if [ -r "$INSTALL_ROOT/.antigravity-version" ]; then
        cat "$INSTALL_ROOT/.antigravity-version" 2>/dev/null || true
    elif [ -r "$INSTALL_ROOT/.linuxcapable-version" ]; then
        cat "$INSTALL_ROOT/.linuxcapable-version" 2>/dev/null || true
    fi
}

resolve_target_bin() {
    local base_dir="$INSTALL_ROOT/$1"
    local candidate
    for candidate in \
        "$base_dir/antigravity" \
        "$base_dir/antigravity-app" \
        "$base_dir/Antigravity" \
        "$base_dir/bin/antigravity" \
        "$base_dir/antigravity-desktop"; do
        if [ -x "$candidate" ]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    printf '%s\n' "$base_dir/antigravity"
}

show_status() {
    local platform expected_top target_bin sandbox_path installed_version
    local user_flags_file wrapper_status helper_status session_info gpu_info userns_val

    platform=$(detect_platform)
    expected_top=$(detect_expected_top_dir "$platform")
    target_bin=$(resolve_target_bin "$expected_top")
    sandbox_path="$INSTALL_ROOT/$expected_top/chrome-sandbox"
    installed_version=$(read_installed_version)
    user_flags_file="${XDG_CONFIG_HOME:-$HOME/.config}/antigravity-flags.conf"

    if [ -f "$HELPER_PATH" ]; then
        if grep -Fqx "$HELPER_MARKER_V2" "$HELPER_PATH" 2>/dev/null; then
            helper_status="✅ Instalado v2 optimizado ($HELPER_PATH)"
        elif grep -Fqx "$HELPER_MARKER_V1" "$HELPER_PATH" 2>/dev/null; then
            helper_status="⚠️ Instalado v1 legado ($HELPER_PATH — ejecuta $0 para actualizar)"
        else
            helper_status="⚠️ Presente pero no gestionado ($HELPER_PATH)"
        fi
    else
        helper_status="❌ No instalado"
    fi

    if [ -f "$COMMAND_PATH" ] && [ ! -L "$COMMAND_PATH" ] &&
        grep -Fq '# Antigravity-Managed-Wrapper:' "$COMMAND_PATH" 2>/dev/null; then
        wrapper_status="✅ Wrapper nativo Wayland/AMD ($COMMAND_PATH)"
    elif [ -L "$COMMAND_PATH" ]; then
        wrapper_status="⚠️ Symlink v1 ($(readlink -f "$COMMAND_PATH" 2>/dev/null || echo 'roto'))"
    elif [ -e "$COMMAND_PATH" ]; then
        wrapper_status="⚠️ Archivo no gestionado ($COMMAND_PATH)"
    else
        wrapper_status="❌ No instalado"
    fi

    if [ -n "${WAYLAND_DISPLAY:-}" ] || [ "${XDG_SESSION_TYPE:-}" = 'wayland' ]; then
        session_info="Wayland nativo (${WAYLAND_DISPLAY:-wayland})"
    else
        session_info="${XDG_SESSION_TYPE:-sin sesión gráfica}"
    fi

    if detect_amd_gpu; then
        gpu_info="AMD Radeon (amdgpu / Mesa VA-API)"
    elif ls /dev/dri/renderD* >/dev/null 2>&1; then
        gpu_info="GPU DRM estándar"
    else
        gpu_info="Sin nodo DRI detectado"
    fi

    userns_val=$(cat /proc/sys/kernel/unprivileged_userns_clone 2>/dev/null || echo 'n/a')

    echo "================================================================="
    echo "🔍 ESTADO DE GOOGLE ANTIGRAVITY DESKTOP 2.0 (DEBIAN TESTING)"
    echo "================================================================="
    echo "• Versión instalada:    ${installed_version:-❌ No instalado}"
    echo "• Binario real:         $([ -x "$target_bin" ] && echo "✅ $target_bin" || echo "❌ No encontrado")"
    echo "• Lanzador CLI:         $wrapper_status"
    echo "• Helper actualización: $helper_status"
    echo "• Entrada .desktop:     $([ -f "$DESKTOP_FILE" ] && echo "✅ $DESKTOP_FILE" || echo "❌ No instalada")"
    echo "• Icono 512x512:        $([ -f "$ICON_FILE" ] && echo "✅ $ICON_FILE" || echo "❌ No instalado")"
    if [ -f "$sandbox_path" ] && [ ! -L "$sandbox_path" ]; then
        echo "• Chrome sandbox:       $(stat -c '%U:%G %a' "$sandbox_path" 2>/dev/null || echo 'n/a') (Esperado: root:root 4755)"
    else
        echo "• Chrome sandbox:       ❌ No encontrado"
    fi
    echo "-----------------------------------------------------------------"
    echo "⚙️ Entorno y optimizaciones de este equipo:"
    echo "• Sesión gráfica:       $session_info"
    echo "• Escritorio:           ${XDG_CURRENT_DESKTOP:-desconocido}"
    echo "• GPU detectada:        $gpu_info"
    echo "• CPU / Hilos:          $(nproc 2>/dev/null || echo 'n/a') hilos"
    echo "• Descompresor gzip:    $(command -v pigz >/dev/null 2>&1 && echo '✅ pigz (paralelo)' || echo 'ℹ️ gzip estándar')"
    echo "• User namespaces:      kernel.unprivileged_userns_clone=$userns_val"
    echo "• Flags de usuario:     $([ -f "$user_flags_file" ] && echo "✅ $user_flags_file" || echo "ℹ️ Opcional ($user_flags_file)")"
    echo "================================================================="
}

check_remote_version() {
    if [ -x "$HELPER_PATH" ] && grep -Fqx "$HELPER_MARKER_V2" "$HELPER_PATH" 2>/dev/null; then
        "$HELPER_PATH" --check
        return $?
    fi

    for cmd in curl python3; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            echo "❌ Se requiere '$cmd' para consultar la última versión." >&2
            exit 1
        fi
    done

    local platform installed_version remote_info remote_version
    platform=$(detect_platform)
    installed_version=$(read_installed_version)

    remote_info=$(
        curl -fsSL --proto '=https' --proto-redir '=https' --compressed \
            --connect-timeout 15 --max-time 45 --retry 3 --retry-delay 2 \
            -A 'Mozilla/5.0 (X11; Linux x86_64)' "$DOWNLOAD_PAGE" |
        python3 - "$DOWNLOAD_PAGE" "$platform" <<'PY'
import re
import sys
from html.parser import HTMLParser
from urllib.parse import urljoin

class LinkParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.hrefs = []

    def handle_starttag(self, tag, attrs):
        if tag == "a":
            href = dict(attrs).get("href")
            if href:
                self.hrefs.append(href)

html = sys.stdin.read()
page_url, platform = sys.argv[1], sys.argv[2]
parser = LinkParser()
parser.feed(html)

pattern = re.compile(
    r"https://storage\.googleapis\.com/antigravity-public/antigravity-hub/"
    r"([0-9]+\.[0-9]+\.[0-9]+)-[0-9]+/"
    + re.escape(platform)
    + r"/Antigravity\.tar\.gz"
)

candidates = [urljoin(page_url, href) for href in parser.hrefs]
candidates.extend(re.findall(r'https://[^\s"\'<>]+', html))

matches = []
seen = set()
for url in candidates:
    match = pattern.search(url)
    if match:
        clean = match.group(0)
        if clean not in seen:
            seen.add(clean)
            matches.append((match.group(1), clean))

if not matches:
    raise SystemExit(f"No se encontró descarga de Antigravity para {platform}")

print(*matches[0], sep="\t")
PY
    )

    IFS=$'\t' read -r remote_version _ <<<"$remote_info"
    echo "================================================================="
    echo "🔎 COMPROBACIÓN DE ACTUALIZACIONES - ANTIGRAVITY ($platform)"
    echo "================================================================="
    echo "• Versión instalada:   ${installed_version:-no instalada}"
    echo "• Última disponible:   $remote_version"
    echo "================================================================="
    if [ -z "$installed_version" ]; then
        echo "💡 Antigravity no está instalado. Ejecuta: $0"
    elif [ "$installed_version" = "$remote_version" ]; then
        echo "✅ Antigravity está actualizado a la última versión ($remote_version)."
    else
        echo "⬆️ Nueva versión disponible ($installed_version -> $remote_version)."
        echo "   Ejecuta: update-antigravity"
    fi
}

install_missing_dependencies() {
    local base_pkgs=(
        ca-certificates
        curl
        tar
        desktop-file-utils
        python3
        libnss3
        libdrm2
        libxkbcommon0
        libgbm1
        libsecret-1-0
        libnotify4
        xdg-utils
    )

    # Paquetes afectados por la transición t64 en Debian Testing (Forky) con fallback seguro
    local t64_pairs=(
        "libatk1.0-0t64:libatk1.0-0"
        "libatk-bridge2.0-0t64:libatk-bridge2.0-0"
        "libcups2t64:libcups2"
        "libasound2t64:libasound2"
        "libgtk-3-0t64:libgtk-3-0"
    )

    local optional_pkgs=(
        pigz
    )

    local missing_pkgs=()
    local pkg pair primary fallback

    is_pkg_installed() {
        [ "$(dpkg-query -W -f='${Status}\n' "$1" 2>/dev/null || true)" = 'install ok installed' ]
    }

    for pkg in "${base_pkgs[@]}"; do
        if ! is_pkg_installed "$pkg"; then
            missing_pkgs+=("$pkg")
        fi
    done

    for pair in "${t64_pairs[@]}"; do
        primary="${pair%%:*}"
        fallback="${pair#*:}"
        if is_pkg_installed "$primary" || is_pkg_installed "$fallback"; then
            continue
        fi
        if apt-cache show "$primary" >/dev/null 2>&1; then
            missing_pkgs+=("$primary")
        elif apt-cache show "$fallback" >/dev/null 2>&1; then
            missing_pkgs+=("$fallback")
        fi
    done

    for pkg in "${optional_pkgs[@]}"; do
        if ! is_pkg_installed "$pkg" && apt-cache show "$pkg" >/dev/null 2>&1; then
            missing_pkgs+=("$pkg")
        fi
    done

    if [ "${#missing_pkgs[@]}" -eq 0 ]; then
        echo "  ✅ Todas las dependencias del sistema y runtime Electron/Wayland ya están instaladas."
        return 0
    fi

    echo "  ℹ️ Instalando paquetes faltantes: ${missing_pkgs[*]}"
    require_sudo
    $SUDO env DEBIAN_FRONTEND=noninteractive apt-get update -qq
    $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${missing_pkgs[@]}"
}

install_helper() {
    require_sudo

    if [ -L "$HELPER_PATH" ] || { [ -e "$HELPER_PATH" ] && [ ! -f "$HELPER_PATH" ]; }; then
        printf '❌ %s no es un archivo regular; muévelo antes de continuar.\n' "$HELPER_PATH" >&2
        exit 1
    fi

    local recognized_old_helper=no
    if [ -f "$HELPER_PATH" ]; then
        if grep -Fqx "$HELPER_MARKER_V2" "$HELPER_PATH" 2>/dev/null ||
           grep -Fqx "$HELPER_MARKER_V1" "$HELPER_PATH" 2>/dev/null; then
            recognized_old_helper=yes
        elif grep -Fqx 'download_page="https://antigravity.google/download"' "$HELPER_PATH" 2>/dev/null &&
             grep -Fqx 'install_root="/opt/antigravity"' "$HELPER_PATH" 2>/dev/null &&
             grep -Fqx 'command_link="/usr/local/bin/antigravity"' "$HELPER_PATH" 2>/dev/null; then
            recognized_old_helper=yes
        elif grep -Fq 'antigravity-auto-updater-974169037036' "$HELPER_PATH" 2>/dev/null; then
            recognized_old_helper=yes
        fi

        if [ "$recognized_old_helper" != yes ]; then
            printf '❌ %s no es un helper reconocido; muévelo antes de continuar.\n' "$HELPER_PATH" >&2
            exit 1
        fi
    fi

    local helper_tmp
    helper_tmp=$(mktemp "${TMPDIR:-/tmp}/update-antigravity.XXXXXX")
    trap 'rm -f -- "${helper_tmp:-}"' RETURN

    cat >"$helper_tmp" <<'EOF'
#!/usr/bin/env bash
# DebianTesting-Managed: google-antigravity-desktop-helper-v2
set -euo pipefail

readonly DOWNLOAD_PAGE="https://antigravity.google/download"
readonly INSTALL_ROOT="/opt/antigravity"
readonly COMMAND_LINK="/usr/local/bin/antigravity"
readonly DESKTOP_FILE="/usr/share/applications/antigravity.desktop"
readonly ICON_FILE="/usr/share/icons/hicolor/512x512/apps/antigravity.png"
readonly MANAGED_ID_V2="debiantesting-antigravity-desktop-v2"
readonly MANAGED_ID_V1="linuxcapable-antigravity-desktop-v1"
readonly WRAPPER_MARKER="# Antigravity-Managed-Wrapper: debiantesting-v2"
readonly ROOT_MARKER_V2="$INSTALL_ROOT/.antigravity-managed"
readonly ROOT_MARKER_V1="$INSTALL_ROOT/.linuxcapable-managed"
readonly VERSION_FILE_V2="$INSTALL_ROOT/.antigravity-version"
readonly VERSION_FILE_V1="$INSTALL_ROOT/.linuxcapable-version"
readonly LOCK_FILE="/run/lock/update-antigravity.lock"

MODE="install"
FORCE_REINSTALL="no"

show_helper_help() {
	cat <<HELP
🚀 Gestor de actualización de Google Antigravity Desktop 2.0 (Debian Testing)

Uso:
  update-antigravity [OPCIÓN]

Opciones:
  (sin argumentos)       Instala o actualiza Antigravity si hay una nueva versión
                         (requiere sudo).
  --force, -f            Fuerza descarga y reinstalación aunque sea la misma versión
                         (requiere sudo).
  --refresh-integration  Regenera solo el wrapper Wayland/AMD y el archivo .desktop
                         si Antigravity ya está instalado (requiere sudo).
  --check, -c            Comprueba la última versión disponible sin modificar el sistema.
  --status, -s           Muestra el estado de la instalación actual sin requerir sudo.
  --uninstall            Elimina de forma segura los archivos gestionados (requiere sudo).
  --help, -h             Muestra esta ayuda.
HELP
}

while [ "$#" -gt 0 ]; do
	case "$1" in
	--help | -h | help)
		show_helper_help
		exit 0
		;;
	--status | -s | status)
		MODE="status"
		;;
	--check | -c | check)
		MODE="check"
		;;
	--force | -f)
		FORCE_REINSTALL="yes"
		;;
	--refresh-integration)
		MODE="refresh"
		;;
	--uninstall)
		MODE="uninstall"
		;;
	*)
		echo "❌ Opción no reconocida: $1 (usa --help para ver las opciones)" >&2
		exit 1
		;;
	esac
	shift
done

case "$(uname -m)" in
x86_64 | amd64)
	platform="linux-x64"
	expected_top_dir="Antigravity-x64"
	;;
aarch64 | arm64)
	platform="linux-arm"
	expected_top_dir="Antigravity-arm64"
	;;
*)
	echo "❌ Arquitectura no soportada: $(uname -m)" >&2
	exit 1
	;;
esac

expected_target="$INSTALL_ROOT/$expected_top_dir/antigravity"
sandbox_path="$INSTALL_ROOT/$expected_top_dir/chrome-sandbox"

resolve_installed_target() {
	local base_dir="$INSTALL_ROOT/$expected_top_dir"
	local candidate
	for candidate in \
		"$base_dir/antigravity" \
		"$base_dir/antigravity-app" \
		"$base_dir/Antigravity" \
		"$base_dir/bin/antigravity" \
		"$base_dir/antigravity-desktop"; do
		if [ -x "$candidate" ]; then
			printf '%s\n' "$candidate"
			return 0
		fi
	done
	printf '%s\n' "$base_dir/antigravity"
}

find_staged_launcher() {
	local base_dir="$1"
	local candidate
	for candidate in \
		"$base_dir/antigravity" \
		"$base_dir/antigravity-app" \
		"$base_dir/Antigravity" \
		"$base_dir/bin/antigravity" \
		"$base_dir/antigravity-desktop"; do
		if [ -f "$candidate" ] && [ ! -L "$candidate" ]; then
			printf '%s\n' "$candidate"
			return 0
		fi
	done
	return 1
}

expected_target=$(resolve_installed_target)

read_installed_version() {
	if [ -r "$VERSION_FILE_V2" ]; then
		cat "$VERSION_FILE_V2" 2>/dev/null || true
	elif [ -r "$VERSION_FILE_V1" ]; then
		cat "$VERSION_FILE_V1" 2>/dev/null || true
	fi
}

is_managed_root() {
	local marker
	if [ -f "$ROOT_MARKER_V2" ]; then
		marker=$(cat "$ROOT_MARKER_V2" 2>/dev/null || true)
		[ "$marker" = "$MANAGED_ID_V2" ] && return 0
	fi
	if [ -f "$ROOT_MARKER_V1" ]; then
		marker=$(cat "$ROOT_MARKER_V1" 2>/dev/null || true)
		[ "$marker" = "$MANAGED_ID_V1" ] && return 0
	fi
	if [ -f "$VERSION_FILE_V1" ] && [ -x "$expected_target" ]; then
		return 0
	fi
	return 1
}

is_managed_desktop() {
	[ -f "$DESKTOP_FILE" ] || return 1
	if grep -Fqx "X-Antigravity-Managed=$MANAGED_ID_V2" "$DESKTOP_FILE" 2>/dev/null ||
		grep -Fqx "X-LinuxCapable-Managed=$MANAGED_ID_V1" "$DESKTOP_FILE" 2>/dev/null; then
		return 0
	fi
	if grep -Fqx "Exec=$COMMAND_LINK %U" "$DESKTOP_FILE" 2>/dev/null &&
		grep -Fqx 'Icon=antigravity' "$DESKTOP_FILE" 2>/dev/null &&
		{ grep -Fqx 'StartupWMClass=antigravity-app' "$DESKTOP_FILE" 2>/dev/null ||
			grep -Fqx 'StartupWMClass=Antigravity' "$DESKTOP_FILE" 2>/dev/null; }; then
		return 0
	fi
	return 1
}

is_managed_wrapper() {
	[ -f "$COMMAND_LINK" ] && [ ! -L "$COMMAND_LINK" ] &&
		grep -Fqx "$WRAPPER_MARKER" "$COMMAND_LINK" 2>/dev/null
}

fetch_download_info() {
	local html_file="$1"
	curl -fsSL --proto '=https' --proto-redir '=https' --compressed \
		--connect-timeout 15 --max-time 45 --retry 3 --retry-delay 2 --retry-all-errors \
		-A 'Mozilla/5.0 (X11; Linux x86_64)' \
		-o "$html_file" "$DOWNLOAD_PAGE"

	python3 - "$html_file" "$DOWNLOAD_PAGE" "$platform" <<'PY'
import re
import sys
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urljoin

class LinkParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.hrefs = []

    def handle_starttag(self, tag, attrs):
        if tag != "a":
            return
        href = dict(attrs).get("href")
        if href:
            self.hrefs.append(href)

html = Path(sys.argv[1]).read_text(errors="replace")
page_url = sys.argv[2]
platform = sys.argv[3]

parser = LinkParser()
parser.feed(html)

pattern = re.compile(
    r"https://storage\.googleapis\.com/antigravity-public/antigravity-hub/"
    r"([0-9]+\.[0-9]+\.[0-9]+)-[0-9]+/"
    + re.escape(platform)
    + r"/Antigravity\.tar\.gz"
)

def collect(urls):
    found = []
    seen = set()
    for url in urls:
        match = pattern.search(url)
        if match:
            clean = match.group(0)
            if clean not in seen:
                seen.add(clean)
                found.append((match.group(1), clean))
    return found

matches = collect([urljoin(page_url, href) for href in parser.hrefs])
if not matches:
    matches = collect(re.findall(r'https://[^\s"\'<>]+', html))

if len(matches) != 1:
    raise SystemExit(f"Could not uniquely determine Antigravity download for {platform} (found {len(matches)})")

print(*matches[0], sep="\t")
PY
}

generate_wrapper() {
	local dest="$1"
	local target_bin="$2"
	{
		printf '#!/usr/bin/env bash\n'
		printf '%s\n' "$WRAPPER_MARKER"
		printf '# Lanzador optimizado para Debian Testing (GNOME Wayland + AMD Radeon Mesa)\n'
		printf 'set -eu\n\n'
		printf 'TARGET_BIN=%q\n' "$target_bin"
		cat <<'WRAPPER'

if [ ! -x "$TARGET_BIN" ]; then
	echo "❌ No se encontró el binario de Antigravity en $TARGET_BIN" >&2
	exit 1
fi

# Paso directo en consultas rápidas de CLI (--version / --help) o modo seguro
case "${1:-}" in
--version | -v | --help | -h)
	exec "$TARGET_BIN" "$@"
	;;
esac

if [ "${ANTIGRAVITY_NO_CUSTOM_FLAGS:-0}" = "1" ]; then
	exec "$TARGET_BIN" "$@"
fi

# Leer flags personalizados del usuario (~/.config/antigravity-flags.conf)
user_flags=()
flags_file="${XDG_CONFIG_HOME:-$HOME/.config}/antigravity-flags.conf"
if [ -r "$flags_file" ]; then
	while IFS= read -r line || [ -n "$line" ]; do
		line="${line#"${line%%[![:space:]]*}"}"
		line="${line%"${line##*[![:space:]]}"}"
		case "$line" in
		'' | '#'*) continue ;;
		*) user_flags+=("$line") ;;
		esac
	done <"$flags_file"
fi

user_has_flag() {
	local prefix="$1"
	shift
	local arg
	for arg in "$@"; do
		case "$arg" in
		"$prefix" | "$prefix"=*) return 0 ;;
		esac
	done
	return 1
}

all_explicit_args=()
if [ "${#user_flags[@]}" -gt 0 ]; then
	all_explicit_args+=("${user_flags[@]}")
fi
if [ "$#" -gt 0 ]; then
	all_explicit_args+=("$@")
fi

auto_flags=()
enable_features=()

# 1. Wayland nativo (GNOME Mutter / IME v3 para teclado español)
if [ "${ANTIGRAVITY_FORCE_X11:-0}" = "1" ]; then
	if ! user_has_flag "--ozone-platform" ${all_explicit_args[@]+"${all_explicit_args[@]}"}; then
		auto_flags+=("--ozone-platform=x11")
	fi
	if ! user_has_flag "--class" ${all_explicit_args[@]+"${all_explicit_args[@]}"}; then
		auto_flags+=("--class=antigravity-app")
	fi
elif [ -n "${WAYLAND_DISPLAY:-}" ] || [ "${XDG_SESSION_TYPE:-}" = "wayland" ]; then
	if ! user_has_flag "--ozone-platform" ${all_explicit_args[@]+"${all_explicit_args[@]}"} &&
		! user_has_flag "--ozone-platform-hint" ${all_explicit_args[@]+"${all_explicit_args[@]}"}; then
		auto_flags+=("--ozone-platform=wayland")
	fi
	if ! user_has_flag "--enable-wayland-ime" ${all_explicit_args[@]+"${all_explicit_args[@]}"}; then
		auto_flags+=("--enable-wayland-ime")
	fi
	if ! user_has_flag "--wayland-text-input-version" ${all_explicit_args[@]+"${all_explicit_args[@]}"}; then
		auto_flags+=("--wayland-text-input-version=3")
	fi
	enable_features+=("WaylandWindowDecorations")
fi

# 2. Aceleración GPU AMD Radeon (Mesa RadeonSI/RADV + VA-API)
if [ "${ANTIGRAVITY_DISABLE_GPU:-0}" != "1" ] && ls /dev/dri/renderD* >/dev/null 2>&1; then
	is_amd_gpu=no
	if [ -d /sys/module/amdgpu ]; then
		is_amd_gpu=yes
	else
		for vf in /sys/class/drm/card*/device/vendor; do
			[ -r "$vf" ] || continue
			if [ "$(cat "$vf" 2>/dev/null || true)" = "0x1002" ]; then
				is_amd_gpu=yes
				break
			fi
		done
	fi

	if [ "$is_amd_gpu" = "yes" ]; then
		if ! user_has_flag "--enable-gpu-rasterization" ${all_explicit_args[@]+"${all_explicit_args[@]}"}; then
			auto_flags+=("--enable-gpu-rasterization")
		fi
		enable_features+=("VaapiVideoDecodeLinuxGL" "CanvasOopRasterization")
	fi
fi

# 3. Integración GNOME Keyring (libsecret)
case "${XDG_CURRENT_DESKTOP:-}" in
*GNOME*)
	if ! user_has_flag "--password-store" ${all_explicit_args[@]+"${all_explicit_args[@]}"}; then
		if [ -e /usr/lib/x86_64-linux-gnu/libsecret-1.so.0 ] || [ -e /usr/lib/aarch64-linux-gnu/libsecret-1.so.0 ]; then
			auto_flags+=("--password-store=gnome-libsecret")
		fi
	fi
	;;
esac

# Consolidar --enable-features en un único parámetro (respetando si el usuario definió uno propio)
if [ "${#enable_features[@]}" -gt 0 ] &&
	! user_has_flag "--enable-features" ${all_explicit_args[@]+"${all_explicit_args[@]}"}; then
	IFS=','
	auto_flags+=("--enable-features=${enable_features[*]}")
	unset IFS
fi

exec "$TARGET_BIN" \
	${auto_flags[@]+"${auto_flags[@]}"} \
	${user_flags[@]+"${user_flags[@]}"} \
	"$@"
WRAPPER
	} >"$dest"
}

generate_desktop_file() {
	local dest="$1"
	cat >"$dest" <<DESKTOP
[Desktop Entry]
Name=Antigravity
GenericName=AI Agent Platform
Comment=Google Antigravity 2.0 - Plataforma de agentes de IA
Exec=$COMMAND_LINK %U
Icon=antigravity
Terminal=false
Type=Application
Categories=Development;IDE;
Keywords=AI;Agent;IDE;Google;Code;Development;Antigravity;
StartupNotify=true
StartupWMClass=antigravity-app
Actions=safe-mode;
X-Antigravity-Managed=$MANAGED_ID_V2
X-LinuxCapable-Managed=$MANAGED_ID_V1

[Desktop Action safe-mode]
Name=Abrir en modo seguro (sin flags GPU/Wayland)
Exec=env ANTIGRAVITY_NO_CUSTOM_FLAGS=1 $COMMAND_LINK %U
DESKTOP
	desktop-file-validate "$dest"
}

refresh_desktop_caches() {
	if command -v update-desktop-database >/dev/null 2>&1; then
		update-desktop-database /usr/share/applications >/dev/null 2>&1 || true
	fi
	if command -v gtk-update-icon-cache >/dev/null 2>&1; then
		gtk-update-icon-cache -q /usr/share/icons/hicolor 2>/dev/null || true
	fi
}

if [ "$MODE" = "status" ]; then
	installed_version=$(read_installed_version)
	echo "Antigravity Desktop ($platform)"
	echo "  Versión:  ${installed_version:-no instalado}"
	echo "  Binario:  $([ -x "$expected_target" ] && echo "$expected_target (OK)" || echo "no encontrado")"
	echo "  Wrapper:  $(is_managed_wrapper && echo "$COMMAND_LINK (v2 Wayland/AMD)" || ([ -L "$COMMAND_LINK" ] && echo "$COMMAND_LINK (symlink v1)" || echo "no configurado"))"
	echo "  Desktop:  $([ -f "$DESKTOP_FILE" ] && echo "$DESKTOP_FILE (OK)" || echo "no encontrado")"
	echo "  Icono:    $([ -f "$ICON_FILE" ] && echo "$ICON_FILE (OK)" || echo "no encontrado")"
	echo "  Sandbox:  $([ -f "$sandbox_path" ] && stat -c '%U:%G %a' "$sandbox_path" || echo "no encontrado")"
	exit 0
fi

if [ "$MODE" = "check" ]; then
	for required_command in curl python3; do
		if ! command -v "$required_command" >/dev/null 2>&1; then
			echo "❌ Se requiere $required_command para comprobar actualizaciones." >&2
			exit 1
		fi
	done
	check_tmp=$(mktemp "${TMPDIR:-/tmp}/antigravity-check.XXXXXX")
	trap 'rm -f -- "$check_tmp"' EXIT
	download_fields=$(fetch_download_info "$check_tmp")
	IFS=$'\t' read -r version _ <<<"$download_fields"
	installed_version=$(read_installed_version)
	echo "================================================================="
	echo "🔎 COMPROBACIÓN DE ACTUALIZACIONES - ANTIGRAVITY ($platform)"
	echo "================================================================="
	echo "• Versión instalada:   ${installed_version:-no instalada}"
	echo "• Última disponible:   $version"
	echo "================================================================="
	if [ -z "$installed_version" ]; then
		echo "💡 Antigravity no está instalado. Ejecuta: sudo update-antigravity"
	elif [ "$installed_version" = "$version" ]; then
		echo "✅ Antigravity ya está actualizado a la última versión ($version)."
	else
		echo "⬆️ Nueva versión disponible ($installed_version -> $version)."
		echo "   Ejecuta: sudo update-antigravity"
	fi
	exit 0
fi

if [ "$(id -u)" -ne 0 ]; then
	echo "❌ Ejecuta con privilegios de administrador: sudo update-antigravity" >&2
	exit 1
fi

# Bloqueo para evitar ejecuciones simultáneas
mkdir -p /run/lock
exec 9>"$LOCK_FILE"
if ! flock -n 9; then
	echo "❌ Ya hay otra instancia de update-antigravity en ejecución." >&2
	exit 1
fi

if [ "$MODE" = "uninstall" ]; then
	echo "🧹 Desinstalando archivos gestionados de Google Antigravity..."
	if [ -L "$COMMAND_LINK" ]; then
		case "$(readlink -f "$COMMAND_LINK" || true)" in
		"$INSTALL_ROOT"/*) rm -f -- "$COMMAND_LINK" ;;
		esac
	elif is_managed_wrapper; then
		rm -f -- "$COMMAND_LINK"
	fi
	if is_managed_desktop; then
		rm -f -- "$DESKTOP_FILE"
		[ -f "$ICON_FILE" ] && [ ! -L "$ICON_FILE" ] && rm -f -- "$ICON_FILE"
	fi
	if [ -d "$INSTALL_ROOT" ] && is_managed_root; then
		rm -rf -- "$INSTALL_ROOT"
	fi
	refresh_desktop_caches
	echo "✅ Antigravity desinstalado correctamente (datos de usuario en ~/.config conservados)."
	exit 0
fi

for required_command in curl tar python3 desktop-file-validate; do
	if ! command -v "$required_command" >/dev/null 2>&1; then
		echo "❌ Se requiere '$required_command' para instalar Antigravity." >&2
		exit 1
	fi
done

legacy_package_state=$(dpkg-query -W -f='${db:Status-Abbrev}' antigravity 2>/dev/null || true)
case "$legacy_package_state" in
'' | ?n* | ?c*) ;;
*)
	printf '❌ Desinstala el paquete APT legado "antigravity" antes de continuar (estado: %s).\n' "$legacy_package_state" >&2
	exit 1
	;;
esac

# Verificar propiedad del comando /usr/local/bin/antigravity (symlink v1 o wrapper v2)
command_preexisting=no
command_was_symlink=no
command_target_before=''
if [ -L "$COMMAND_LINK" ]; then
	command_preexisting=yes
	command_was_symlink=yes
	command_target_before=$(readlink -- "$COMMAND_LINK")
	command_target=$(readlink -f "$COMMAND_LINK" || true)
	case "$command_target" in
	"$INSTALL_ROOT"/*) ;;
	*)
		echo "❌ $COMMAND_LINK apunta a $command_target (no gestionado). Muévelo antes de reintentar." >&2
		exit 1
		;;
	esac
elif [ -f "$COMMAND_LINK" ]; then
	if is_managed_wrapper; then
		command_preexisting=yes
	else
		echo "❌ $COMMAND_LINK existe y no es un lanzador gestionado. Muévelo antes de reintentar." >&2
		exit 1
	fi
elif [ -e "$COMMAND_LINK" ]; then
	echo "❌ $COMMAND_LINK existe y no es un archivo regular ni enlace simbólico." >&2
	exit 1
fi

# Verificar propiedad del archivo .desktop
desktop_preexisting=no
if [ -L "$DESKTOP_FILE" ] || { [ -e "$DESKTOP_FILE" ] && [ ! -f "$DESKTOP_FILE" ]; }; then
	echo "❌ $DESKTOP_FILE no es un archivo regular. Muévelo antes de reintentar." >&2
	exit 1
elif [ -f "$DESKTOP_FILE" ]; then
	desktop_preexisting=yes
	if ! is_managed_desktop; then
		echo "❌ $DESKTOP_FILE no es un lanzador reconocido. Muévelo antes de reintentar." >&2
		exit 1
	fi
fi

# Verificar propiedad del icono
icon_preexisting=no
if [ -L "$ICON_FILE" ] || { [ -e "$ICON_FILE" ] && [ ! -f "$ICON_FILE" ]; }; then
	echo "❌ $ICON_FILE no es un archivo regular. Muévelo antes de reintentar." >&2
	exit 1
elif [ -f "$ICON_FILE" ]; then
	icon_preexisting=yes
	if [ "$desktop_preexisting" != yes ]; then
		echo "❌ $ICON_FILE existe sin un lanzador reconocido. Muévelo antes de reintentar." >&2
		exit 1
	fi
fi

# Verificar propiedad del directorio /opt/antigravity
if [ -L "$INSTALL_ROOT" ] || { [ -e "$INSTALL_ROOT" ] && [ ! -d "$INSTALL_ROOT" ]; }; then
	echo "❌ $INSTALL_ROOT no es un directorio regular. Muévelo antes de reintentar." >&2
	exit 1
elif [ -d "$INSTALL_ROOT" ] && ! is_managed_root; then
	echo "❌ $INSTALL_ROOT no es una instalación reconocida de Antigravity. Muévelo antes de reintentar." >&2
	exit 1
fi

if [ "$MODE" = "refresh" ]; then
	if [ ! -x "$expected_target" ]; then
		echo "ℹ️ Antigravity aún no está instalado en $INSTALL_ROOT; nada que refrescar."
		exit 0
	fi
	refresh_tmp=$(mktemp -d "${TMPDIR:-/tmp}/antigravity-refresh.XXXXXX")
	trap 'rm -rf -- "$refresh_tmp"' EXIT
	generate_wrapper "$refresh_tmp/antigravity.wrapper" "$expected_target"
	bash -n "$refresh_tmp/antigravity.wrapper"
	generate_desktop_file "$refresh_tmp/antigravity.desktop"
	install -m 0755 "$refresh_tmp/antigravity.wrapper" "$COMMAND_LINK"
	install -m 0644 "$refresh_tmp/antigravity.desktop" "$DESKTOP_FILE"
	printf '%s\n' "$MANAGED_ID_V2" >"$ROOT_MARKER_V2"
	if [ -f "$VERSION_FILE_V1" ] && [ ! -f "$VERSION_FILE_V2" ]; then
		cp -a -- "$VERSION_FILE_V1" "$VERSION_FILE_V2"
	fi
	refresh_desktop_caches
	echo "✅ Integración Wayland/AMD/GNOME actualizada sin redescargar."
	exit 0
fi

tmpdir=''
stage_root=''
backup_root=''
command_backup=''
desktop_backup=''
icon_backup=''
new_root_installed=no
committed=no

cleanup() {
	status=$?
	trap - EXIT
	if [ "$committed" != yes ] && [ "$new_root_installed" = yes ]; then
		if [ "$command_preexisting" = yes ]; then
			if [ "$command_was_symlink" = yes ]; then
				ln -sfn -- "$command_target_before" "$COMMAND_LINK"
			elif [ -f "$command_backup" ]; then
				cp -a -- "$command_backup" "$COMMAND_LINK"
			fi
		elif is_managed_wrapper || [ -L "$COMMAND_LINK" ]; then
			rm -f -- "$COMMAND_LINK"
		fi
		if [ "$desktop_preexisting" = yes ] && [ -f "$desktop_backup" ]; then
			cp -a -- "$desktop_backup" "$DESKTOP_FILE"
		elif [ "$desktop_preexisting" = no ] && is_managed_desktop; then
			rm -f -- "$DESKTOP_FILE"
		fi
		if [ "$icon_preexisting" = yes ] && [ -f "$icon_backup" ]; then
			cp -a -- "$icon_backup" "$ICON_FILE"
		elif [ "$icon_preexisting" = no ] && [ -f "$ICON_FILE" ]; then
			rm -f -- "$ICON_FILE"
		fi
		if [ -d "$INSTALL_ROOT" ] && is_managed_root; then
			rm -rf -- "$INSTALL_ROOT"
		fi
		refresh_desktop_caches
	fi
	if [ "$committed" != yes ] && [ -n "$backup_root" ] && [ -d "$backup_root" ]; then
		if [ ! -e "$INSTALL_ROOT" ] && [ ! -L "$INSTALL_ROOT" ]; then
			if mv -- "$backup_root" "$INSTALL_ROOT"; then
				backup_root=''
			else
				printf '⚠️ La instalación previa permanece en %s; restáurala antes de reintentar.\n' "$backup_root" >&2
			fi
		else
			printf '⚠️ La instalación previa permanece en %s porque %s está ocupado.\n' "$backup_root" "$INSTALL_ROOT" >&2
		fi
	fi
	if [ -n "$stage_root" ] && [ -d "$stage_root" ]; then
		rm -rf -- "$stage_root"
	fi
	if [ -n "$tmpdir" ] && [ -d "$tmpdir" ]; then
		rm -rf -- "$tmpdir"
	fi
	if [ "$committed" = yes ] && [ -n "$backup_root" ] && [ -d "$backup_root" ]; then
		rm -rf -- "$backup_root"
	fi
	exit "$status"
}
trap cleanup EXIT

# Preferir /tmp (tmpfs/RAM en esta estación de 32 GB) si dispone de >= 1.5 GB libres
# para reducir escrituras innecesarias en el SSD NVMe; fallback a /var/tmp.
tmp_base="/var/tmp"
if [ -d /tmp ]; then
	tmp_avail_kb=$(df -Pk /tmp 2>/dev/null | awk 'NR==2 {print $4}' || echo 0)
	if [ "${tmp_avail_kb:-0}" -ge 1572864 ]; then
		tmp_base="/tmp"
	fi
fi

tmpdir=$(mktemp -d "$tmp_base/antigravity.XXXXXX")
download_html="$tmpdir/download.html"
archive="$tmpdir/Antigravity.tar.gz"
icon_staged="$tmpdir/antigravity.png"
wrapper_staged="$tmpdir/antigravity.wrapper"
desktop_staged="$tmpdir/antigravity-staged.desktop"
command_backup="$tmpdir/antigravity.cmd.before"
desktop_backup="$tmpdir/antigravity.desktop.before"
icon_backup="$tmpdir/antigravity.png.before"

if [ "$command_preexisting" = yes ] && [ "$command_was_symlink" = no ]; then
	cp -a -- "$COMMAND_LINK" "$command_backup"
fi
if [ "$desktop_preexisting" = yes ]; then
	cp -a -- "$DESKTOP_FILE" "$desktop_backup"
fi
if [ "$icon_preexisting" = yes ]; then
	cp -a -- "$ICON_FILE" "$icon_backup"
fi

echo "🔎 Consultando la última versión en $DOWNLOAD_PAGE..."
download_fields=$(fetch_download_info "$download_html")
IFS=$'\t' read -r version download_url <<<"$download_fields"

if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
	[[ ! "$download_url" =~ ^https://storage\.googleapis\.com/antigravity-public/antigravity-hub/[0-9]+\.[0-9]+\.[0-9]+-[0-9]+/${platform}/Antigravity\.tar\.gz$ ]]; then
	echo "❌ No se pudo validar la URL de descarga obtenida." >&2
	exit 1
fi

installed_version=$(read_installed_version)

payload_ok=no
if [ "$FORCE_REINSTALL" != yes ] &&
	[ "$installed_version" = "$version" ] &&
	[ -x "$expected_target" ] &&
	[ "$(stat -c '%U:%G:%a' "$INSTALL_ROOT/$expected_top_dir" 2>/dev/null || true)" = "root:root:755" ] &&
	[ -f "$ICON_FILE" ] &&
	[ -f "$sandbox_path" ] && [ ! -L "$sandbox_path" ] &&
	[ "$(stat -c '%U:%G:%a' "$sandbox_path" 2>/dev/null || true)" = "root:root:4755" ] &&
	! find "$INSTALL_ROOT/$expected_top_dir" -xdev \
		\( -type d ! -perm -0005 -o -type f ! -perm -0004 \) \
		-print -quit | grep -q . &&
	find "$expected_target" -maxdepth 0 -type f -perm -0001 -print -quit | grep -q .; then
	payload_ok=yes
fi

if [ "$payload_ok" = yes ]; then
	# Si el binario ya está al día pero falta migrar de v1 a v2 (wrapper Wayland/AMD o .desktop),
	# actualizamos la integración en caliente sin redescargar el tarball.
	generate_wrapper "$wrapper_staged" "$expected_target"
	bash -n "$wrapper_staged"
	generate_desktop_file "$desktop_staged"

	integration_updated=no
	if ! is_managed_wrapper || ! cmp -s "$wrapper_staged" "$COMMAND_LINK"; then
		install -m 0755 "$wrapper_staged" "$COMMAND_LINK"
		integration_updated=yes
	fi
	if [ ! -f "$DESKTOP_FILE" ] || ! cmp -s "$desktop_staged" "$DESKTOP_FILE"; then
		install -m 0644 "$desktop_staged" "$DESKTOP_FILE"
		integration_updated=yes
	fi
	printf '%s\n' "$MANAGED_ID_V2" >"$ROOT_MARKER_V2"
	printf '%s\n' "$MANAGED_ID_V1" >"$ROOT_MARKER_V1"
	printf '%s\n' "$version" >"$VERSION_FILE_V2"
	printf '%s\n' "$version" >"$VERSION_FILE_V1"

	if [ "$integration_updated" = yes ]; then
		refresh_desktop_caches
		printf '✅ Antigravity %s ya estaba instalado; integración Wayland/AMD/GNOME actualizada.\n' "$version"
	else
		printf '✅ Antigravity %s ya está actualizado en %s\n' "$version" "$INSTALL_ROOT/$expected_top_dir"
	fi
	committed=yes
	exit 0
fi

printf '⬇️ Descargando Antigravity %s (%s)...\n' "$version" "$platform"
curl_progress=(-sS)
if [ -t 1 ]; then
	curl_progress=(--progress-bar)
fi
curl -fL "${curl_progress[@]}" --proto '=https' --proto-redir '=https' \
	--connect-timeout 15 --max-time 600 --retry 3 --retry-delay 2 --retry-all-errors \
	-o "$archive" "$download_url"

echo "🛡️ Validando integridad y seguridad del archivo comprimido..."
python3 - "$archive" "$expected_top_dir" <<'PY'
import sys
import tarfile
from pathlib import PurePosixPath

archive_path, expected_top = sys.argv[1:]
top_dirs = set()
with tarfile.open(archive_path, "r:gz") as archive:
    for member in archive.getmembers():
        path = PurePosixPath(member.name)
        if path.is_absolute() or ".." in path.parts or not path.parts:
            raise SystemExit(f"Unsafe archive member: {member.name}")
        top_dirs.add(path.parts[0])
        if not (member.isfile() or member.isdir() or member.issym() or member.islnk()):
            raise SystemExit(f"Unsupported archive member type: {member.name}")
        if member.issym() or member.islnk():
            target = PurePosixPath(member.linkname)
            if target.is_absolute() or ".." in target.parts:
                raise SystemExit(f"Unsafe archive link: {member.name} -> {member.linkname}")

if top_dirs != {expected_top}:
    raise SystemExit(f"Unexpected archive roots: {sorted(top_dirs)}")
PY

# Extracción directa en staging dentro de /opt (evita doble copia NVMe y permite mv atómico)
mkdir -p "$(dirname "$INSTALL_ROOT")"
stage_root=$(mktemp -d "${INSTALL_ROOT}.new.XXXXXX")
chmod 0755 "$stage_root"

echo "📦 Extrayendo directamente en $stage_root..."
if command -v pigz >/dev/null 2>&1; then
	tar --use-compress-program=pigz --no-same-owner --no-same-permissions -xf "$archive" -C "$stage_root"
else
	tar --no-same-owner --no-same-permissions -xzf "$archive" -C "$stage_root"
fi

# Borrar archivo descargado inmediatamente para liberar RAM/disco
rm -f -- "$archive"

chmod -R a-s -- "$stage_root/$expected_top_dir"
if find "$stage_root/$expected_top_dir" -xdev -perm /6000 -print -quit | grep -q .; then
	echo '❌ El archivo extraído aún contiene bits SUID/SGID inesperados.' >&2
	exit 1
fi

chmod -R a+rX -- "$stage_root/$expected_top_dir"

staged_launcher=$(find_staged_launcher "$stage_root/$expected_top_dir" || true)
if [ -z "$staged_launcher" ]; then
	echo '❌ No se encontró el ejecutable antigravity tras la extracción.' >&2
	echo "📂 Contenido de $stage_root/$expected_top_dir:" >&2
	ls -la "$stage_root/$expected_top_dir" >&2 || true
	exit 1
fi
chmod 0755 "$staged_launcher"
launcher_rel="${staged_launcher#"$stage_root/$expected_top_dir/"}"
expected_target="$INSTALL_ROOT/$expected_top_dir/$launcher_rel"

# Extraer icono de alta resolución desde app.asar (con búsqueda recursiva y fallback en disco)
python3 - "$stage_root/$expected_top_dir" "$icon_staged" <<'PY'
import json
import shutil
import struct
import sys
from pathlib import Path

app_dir = Path(sys.argv[1])
output = Path(sys.argv[2])
asar = app_dir / "resources" / "app.asar"

def find_icon_entry(files_dict):
    if "icon.png" in files_dict and "offset" in files_dict["icon.png"]:
        return files_dict["icon.png"]
    preferred_names = ("icon.png", "antigravity.png", "app-icon.png")
    queue = [files_dict]
    while queue:
        current = queue.pop(0)
        for name in preferred_names:
            entry = current.get(name)
            if isinstance(entry, dict) and "offset" in entry and "size" in entry:
                return entry
        for entry in current.values():
            if isinstance(entry, dict) and isinstance(entry.get("files"), dict):
                queue.append(entry["files"])
    return None

extracted = False
if asar.is_file():
    with asar.open("rb") as archive:
        archive.read(4)
        header_size = struct.unpack("<I", archive.read(4))[0]
        archive.read(4)
        json_size = struct.unpack("<I", archive.read(4))[0]
        header = json.loads(archive.read(json_size).decode("utf-8"))
        icon = find_icon_entry(header.get("files", {}))
        if icon is not None:
            archive.seek(8 + header_size + int(icon["offset"]))
            output.write_bytes(archive.read(int(icon["size"])))
            extracted = True

if not extracted:
    for candidate in (
        app_dir / "resources" / "icon.png",
        app_dir / "icon.png",
        app_dir / "antigravity.png",
    ):
        if candidate.is_file():
            shutil.copyfile(candidate, output)
            extracted = True
            break

if not extracted:
    raise SystemExit("No se pudo extraer el icono de Antigravity desde app.asar ni desde el directorio.")
PY

generate_wrapper "$wrapper_staged" "$expected_target"
bash -n "$wrapper_staged"
generate_desktop_file "$desktop_staged"

printf '%s\n' "$MANAGED_ID_V2" >"$stage_root/.antigravity-managed"
printf '%s\n' "$MANAGED_ID_V1" >"$stage_root/.linuxcapable-managed"
printf '%s\n' "$version" >"$stage_root/.antigravity-version"
printf '%s\n' "$version" >"$stage_root/.linuxcapable-version"

chmod -R a+rX -- "$stage_root/$expected_top_dir"
chown -R root:root "$stage_root"
chmod 0755 "$stage_root" "$stage_root/$expected_top_dir"

if [ ! -f "$stage_root/$expected_top_dir/chrome-sandbox" ] || [ -L "$stage_root/$expected_top_dir/chrome-sandbox" ]; then
	echo '❌ Falta el binario chrome-sandbox o es inválido.' >&2
	exit 1
fi
chown root:root "$stage_root/$expected_top_dir/chrome-sandbox"
chmod 4755 "$stage_root/$expected_top_dir/chrome-sandbox"

if [ ! -x "$staged_launcher" ]; then
	echo '❌ El lanzador en staging no tiene permisos de ejecución.' >&2
	exit 1
fi

# Intercambio atómico en /opt
if [ -d "$INSTALL_ROOT" ]; then
	backup_root=$(mktemp -d "${INSTALL_ROOT}.previous.XXXXXX")
	rmdir -- "$backup_root"
	mv -- "$INSTALL_ROOT" "$backup_root"
fi
mv -- "$stage_root" "$INSTALL_ROOT"
stage_root=''
new_root_installed=yes

install -m 0755 "$wrapper_staged" "$COMMAND_LINK"
mkdir -p "$(dirname "$ICON_FILE")"
install -m 0644 "$icon_staged" "$ICON_FILE"
install -m 0644 "$desktop_staged" "$DESKTOP_FILE"
refresh_desktop_caches

# Verificaciones finales antes de confirmar commit
payload_permissions_ok=no
if ! find "$INSTALL_ROOT/$expected_top_dir" -xdev \
	\( -type d ! -perm -0005 -o -type f ! -perm -0004 \) \
	-print -quit | grep -q . &&
	find "$expected_target" -maxdepth 0 \
		-type f -perm -0001 -print -quit | grep -q .; then
	payload_permissions_ok=yes
fi

if [ ! -x "$expected_target" ] ||
	[ "$(stat -c '%U:%G:%a' "$INSTALL_ROOT/$expected_top_dir")" != "root:root:755" ] ||
	[ "$payload_permissions_ok" != yes ] ||
	! is_managed_wrapper ||
	[ ! -x "$COMMAND_LINK" ] ||
	! grep -Fqx "X-Antigravity-Managed=$MANAGED_ID_V2" "$DESKTOP_FILE" ||
	[ ! -f "$ICON_FILE" ]; then
	echo '❌ Fallaron las verificaciones finales de integración de Antigravity.' >&2
	exit 1
fi

if [ ! -f "$sandbox_path" ] || [ -L "$sandbox_path" ] ||
	[ "$(stat -c '%U:%G:%a' "$sandbox_path")" != 'root:root:4755' ]; then
	echo '❌ Falló la verificación final de permisos de chrome-sandbox.' >&2
	exit 1
fi

committed=yes
printf '✅ Antigravity %s instalado correctamente en %s\n' "$version" "$INSTALL_ROOT/$expected_top_dir"

if pgrep -f "$INSTALL_ROOT/Antigravity-" >/dev/null 2>&1; then
	echo "ℹ️ Antigravity está en ejecución; reinicia la aplicación para cargar la nueva versión."
fi
EOF

    bash -n "$helper_tmp"
    $SUDO install -m 0755 "$helper_tmp" "$HELPER_PATH"
    echo "  ✅ Helper instalado en $HELPER_PATH"
}

verify_installation() {
    local platform expected_top target_bin sandbox_path
    platform=$(detect_platform)
    expected_top=$(detect_expected_top_dir "$platform")
    target_bin=$(resolve_target_bin "$expected_top")
    sandbox_path="$INSTALL_ROOT/$expected_top/chrome-sandbox"

    if [ -x "$COMMAND_PATH" ] && grep -Fq '# Antigravity-Managed-Wrapper:' "$COMMAND_PATH" 2>/dev/null; then
        echo "  ✅ Wrapper CLI (Wayland/AMD): $COMMAND_PATH"
    else
        echo "  ❌ Wrapper CLI no válido en $COMMAND_PATH" >&2
        exit 1
    fi

    if [ -x "$target_bin" ]; then
        echo "  ✅ Binario Electron: $target_bin"
    else
        echo "  ❌ Binario no encontrado en $target_bin" >&2
        exit 1
    fi

    if [ -f "$ICON_FILE" ]; then
        echo "  ✅ Icono 512x512: $ICON_FILE"
    else
        echo "  ❌ Icono no encontrado en $ICON_FILE" >&2
        exit 1
    fi

    if desktop-file-validate "$DESKTOP_FILE" >/dev/null 2>&1; then
        echo "  ✅ Archivo .desktop validado: $DESKTOP_FILE"
    else
        echo "  ❌ Archivo .desktop inválido: $DESKTOP_FILE" >&2
        exit 1
    fi

    echo ""
    echo "📋 Entradas clave del lanzador .desktop:"
    grep -E '^(Name|Exec|Icon|Categories|StartupWMClass|Keywords|Actions)=' "$DESKTOP_FILE"

    echo ""
    echo "🔒 Permisos de chrome-sandbox:"
    stat -c '  %U:%G %a %n' "$sandbox_path"
}

# --- Parseo de argumentos ---
ACTION="install"
HELPER_ARGS=()

while [ "$#" -gt 0 ]; do
    case "$1" in
        --help | -h | help)
            show_help
            exit 0
            ;;
        --status | -s | status)
            show_status
            exit 0
            ;;
        --check | -c | check)
            check_remote_version
            exit 0
            ;;
        --force | -f)
            HELPER_ARGS+=("--force")
            ;;
        --only-helper)
            ACTION="only-helper"
            ;;
        --uninstall)
            ACTION="uninstall"
            ;;
        *)
            echo "❌ Opción desconocida: $1 (usa --help para ver las opciones)" >&2
            exit 1
            ;;
    esac
    shift
done

if [ "$ACTION" = "uninstall" ]; then
    require_sudo
    echo "================================================================="
    echo "🧹 DESINSTALANDO GOOGLE ANTIGRAVITY DESKTOP 2.0"
    echo "================================================================="
    if [ -x "$HELPER_PATH" ] && grep -Fqx "$HELPER_MARKER_V2" "$HELPER_PATH" 2>/dev/null; then
        $SUDO "$HELPER_PATH" --uninstall
    else
        echo "ℹ️ Helper v2 no presente; eliminando únicamente rutas gestionadas..."
        if [ -f "$HELPER_PATH" ] && grep -Fqx "$HELPER_MARKER_V1" "$HELPER_PATH" 2>/dev/null; then
            :
        fi
        if [ -L "$COMMAND_PATH" ] && [[ "$(readlink -f "$COMMAND_PATH" || true)" == "$INSTALL_ROOT"/* ]]; then
            $SUDO rm -f -- "$COMMAND_PATH"
        elif [ -f "$COMMAND_PATH" ] && grep -Fq '# Antigravity-Managed-Wrapper:' "$COMMAND_PATH" 2>/dev/null; then
            $SUDO rm -f -- "$COMMAND_PATH"
        fi
        if [ -f "$DESKTOP_FILE" ] && { grep -Fq "X-Antigravity-Managed=" "$DESKTOP_FILE" 2>/dev/null || grep -Fq "X-LinuxCapable-Managed=" "$DESKTOP_FILE" 2>/dev/null; }; then
            $SUDO rm -f -- "$DESKTOP_FILE"
            [ -f "$ICON_FILE" ] && $SUDO rm -f -- "$ICON_FILE"
        fi
        if [ -d "$INSTALL_ROOT" ] && { [ -f "$INSTALL_ROOT/.antigravity-managed" ] || [ -f "$INSTALL_ROOT/.linuxcapable-managed" ]; }; then
            $SUDO rm -rf -- "$INSTALL_ROOT"
        fi
        command -v update-desktop-database >/dev/null 2>&1 && $SUDO update-desktop-database /usr/share/applications >/dev/null 2>&1 || true
        command -v gtk-update-icon-cache >/dev/null 2>&1 && $SUDO gtk-update-icon-cache -q /usr/share/icons/hicolor 2>/dev/null || true
    fi
    if [ -f "$HELPER_PATH" ] && { grep -Fqx "$HELPER_MARKER_V2" "$HELPER_PATH" 2>/dev/null || grep -Fqx "$HELPER_MARKER_V1" "$HELPER_PATH" 2>/dev/null; }; then
        $SUDO rm -f -- "$HELPER_PATH"
        echo "  ✅ Helper eliminado: $HELPER_PATH"
    fi
    echo "================================================================="
    echo "✅ Desinstalación finalizada."
    echo "================================================================="
    exit 0
fi

echo "================================================================="
echo "🚀 INSTALADOR OPTIMIZADO DE GOOGLE ANTIGRAVITY DESKTOP 2.0"
echo "   Debian Testing (Forky) · GNOME Wayland · AMD Radeon"
echo "================================================================="

echo "[1/4] Comprobando dependencias del sistema y runtime..."
install_missing_dependencies

echo "[2/4] Desplegando helper de actualización ($HELPER_PATH)..."
install_helper

if [ "$ACTION" = "only-helper" ]; then
    echo "[3/4] Refrescando integración Wayland/AMD/GNOME (sin redescarga)..."
    $SUDO "$HELPER_PATH" --refresh-integration
    echo "[4/4] Estado final:"
    show_status
    exit 0
fi

echo "[3/4] Instalando / actualizando Antigravity Desktop..."
$SUDO "$HELPER_PATH" ${HELPER_ARGS[@]+"${HELPER_ARGS[@]}"}

echo "[4/4] Verificando instalación..."
verify_installation

echo ""
echo "================================================================="
echo "✅ Google Antigravity Desktop 2.0 instalado y optimizado."
echo "💡 Comandos útiles:"
echo "   • antigravity               (arranca con Wayland nativo + AMD GPU)"
echo "   • update-antigravity        (actualiza si hay nueva versión)"
echo "   • update-antigravity --check (comprueba actualizaciones sin sudo)"
echo "   • $0 --status"
echo "================================================================="
