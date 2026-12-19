# 🚀 Bash.Setup (DebianTesting - Forky)

Colección de scripts de configuración y funciones avanzadas para potenciar tu terminal Bash en Linux (optimizado para **Debian Testing Forky** con **GNOME Wayland**).

Este repositorio organiza de forma modular tus alias, variables de entorno, utilidades multimedia, accesos directos de escritorio y gestores de contenedores (Podman).

---

## 📁 Estructura del Proyecto

| Archivo | Descripción |
| :--- | :--- |
| `aliases.sh` | Atajos generales de navegación, seguridad (`rm -i`), gestión de paquetes (`apt`) e integración con `eza`, `batcat`, `duf`, `dust`, `procs` y `btm`. |
| `functions.sh` | Utilidades de navegación (`mkcd`, `up`, `extract`), sistema (`psgrep`, `duh`, `hg`), discos (`iso2sd`, `format-drive`) y multimedia (`ffmpeg`, ImageMagick). |
| `podman-functions.sh` | Funciones y aliases específicos para **Podman** (`pexec`/`psh`, `plogs`, `pstats`, `pclean`, `pps`). |
| `rclone_aliases.sh` | Sincronización avanzada con la nube (Google Drive y OneDrive) mediante **Rclone** (`sync`/`copy` y variantes `-dry`). |
| `yt-dlp_aliases.sh` | Funciones optimizadas de descarga de vídeo (1080p) y audio (MP3) con **yt-dlp** y resolución diferida de Deno. |
| `history.sh` | Configuración optimizada del historial de Bash (10k/20k líneas, sin duplicados, marcas de tiempo). |
| `environment.sh` | Variables globales (`EDITOR`, `PATH` sin duplicados, `DOCKER_HOST`, `MANPAGER`, `mise`, `GPG_TTY`). |
| `options.sh` | Comportamiento interactivo de Bash (`autocd`, `cdspell`, `dirspell`, `globstar`, autocompletado `bind`). |
| `gnome_settings.sh` | Accesos rápidos para GNOME Shell Wayland (se activa solo en sesiones GNOME). |
| `kde_settings.sh` | Accesos rápidos para KDE Plasma (se activa condicionalmente solo en sesiones KDE). |

---

## 🛠️ Instalación

Para activar todas estas funcionalidades, crea una carpeta `~/.bashrc.d` y añade el siguiente bloque a tu `~/.bashrc`:

```bash
# Carga modular de scripts
if [ -d "$HOME/.bashrc.d" ]; then
    for script in "$HOME/.bashrc.d"/*.sh; do
        [ -r "$script" ] && source "$script"
    done
    unset script
fi
```

Luego, crea enlaces simbólicos de los scripts de este repositorio a esa carpeta:

```bash
mkdir -p ~/.bashrc.d
ln -sf ~/Proyectos/Linux/DebianTesting/Bash.Setup/*.sh ~/.bashrc.d/
```

> **Tip:** Si prefieres un arranque de terminal silencioso sin mensajes `✅ ...`, exporta `export BASH_SETUP_QUIET=1` en `~/.bashrc` antes de cargar `~/.bashrc.d/*.sh`.

---

## ✨ Características Destacadas

### 🐳 Contenedores (Podman)
- `psh` / `pexec`: Entra en una shell interactiva de un contenedor con un solo comando.
- `plogs`: Sigue los logs en tiempo real.
- `pstats`: Monitoriza recursos de forma limpia.
- `pps`: Lista contenedores con formato tabular (sin sobrescribir `ps` del sistema).
- `pclean` / `pclean-total`: Limpieza rápida o profunda del sistema de contenedores.

### 🎬 Multimedia (FFMPEG & ImageMagick)
- `webm2mp4`: Convierte grabaciones de pantalla de GNOME a MP4 compatible.
- `img2jpg` / `img2jpg-small` / `img2png`: Optimiza imágenes para web o almacenamiento.
- `transcode-video-1080p` / `transcode-video-4K`: Optimización rápida de video preservando relación de aspecto.

### 📂 Navegación y Archivos
- `mkcd`: Crea un directorio y entra en él al instante.
- `extract`: Descomprime casi cualquier formato (`.tar.gz`, `.tar.xz`, `.tar.zst`, `.zip`, `.7z`, `.rar`, etc.).
- `up`: Sube varios niveles de directorio fácilmente (`up 3`).
- `duh`: Visualiza el tamaño de carpetas ordenado por peso.

### ☁️ Sincronización (Rclone)
- `gdrive-documentos` / `gdrive-documentos-dry`: Sincroniza tu carpeta de documentos con Google Drive (o simula con `-dry`).
- `gdrive-videos-down` / `gdrive-videos-down-copy`: Descarga tus vídeos de la nube al equipo local.

### 📥 Descargas (YT-DLP)
- `ytvideo` / `ytaudio`: Descarga directa en MP4 (1080p) o MP3 (alta calidad).
- `ytlista` / `ytlista-audio`: Descarga listas completas de reproducción en MP4 o MP3.

---

## 🛡️ Seguridad
El archivo `aliases.sh` incluye medidas de protección como:
- `rm`, `cp`, `mv`, `ln` interactivos (`-i`) para evitar borrados o sobrescrituras accidentales.
- Protección del directorio raíz (`--preserve-root`).
- `upgrade` (`sudo apt full-upgrade`) sin `-y` para supervisar transiciones en Debian Testing.
- Verificación de archivo ISO, dispositivo de bloque (`-b`) y confirmación explícita en `iso2sd` y `format-drive`.
