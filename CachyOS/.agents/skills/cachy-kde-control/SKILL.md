---
name: cachy-kde-control
description: >-
  Use this skill when managing KDE Plasma 6, KWin Wayland compositor, kscreen-doctor display topology (DP-3, DP-4, eDP-1), kwriteconfig6/kreadconfig6 settings, Dolphin, Spectacle, or Plasma themes on CachyOS Linux.
---

# KDE Plasma 6 & KWin Control Skill (CachyOS Linux)

Esta skill proporciona los comandos y directrices para inspeccionar, configurar y gestionar el entorno de escritorio **KDE Plasma 6** y el compositor **KWin** sobre **Wayland** en CachyOS (HP ProBook 455 G10).

---

## 1. Gestión de Pantallas y Topología Multi-Monitor (`kscreen-doctor`)

El equipo cuenta con 3 salidas Full HD (`1920x1080`):
- `DP-3` (Principal): `1920x1080@60` en posición `0,0`
- `DP-4` (Secundaria): `1920x1080@60` en posición `1920,0`
- `eDP-1` (Integrada 15.6"): `1920x1080@60` en posición `0,1080`

```bash
# Listar salidas, resoluciones, tasas de refresco y posiciones actuales
kscreen-doctor -o

# Abrir módulo de configuración de pantallas
kcmshell6 kcm_kscreen &

# Ejemplo de reconfiguración de salida (VRR / Adaptive Sync si el monitor lo soporta)
kscreen-doctor output.DP-3.vrrpolicy.automatic
```

---

## 2. Configuración Declarativa (`kwriteconfig6` / `kreadconfig6`)

```bash
# Leer estado de tema global, colores, iconos y botones de ventana
kreadconfig6 --file kdeglobals --group KDE --key LookAndFeelPackage
kreadconfig6 --file kdeglobals --group General --key ColorScheme
kreadconfig6 --file kdeglobals --group Icons --key Theme
kreadconfig6 --file kwinrc --group org.kde.kdecoration2 --key ButtonsOnRight

# Aplicar tema oscuro / claro oficial de Plasma 6
plasma-apply-lookandfeel -a org.kde.breezedark.desktop
plasma-apply-lookandfeel -a org.kde.breeze.desktop

# Configurar Luz Nocturna (Night Color) a 4000K
kwriteconfig6 --file kwinrc --group NightColor --key Active true
kwriteconfig6 --file kwinrc --group NightColor --key NightTemperature 4000
qdbus6 org.kde.KWin /ColorCorrect org.kde.kwin.ColorCorrect.setNightColorActive true || true
qdbus6 org.kde.KWin /KWin reconfigure || true
```

---

## 3. Atajos, Terminal Kitty y Dolphin

- **Script automatizado del repositorio:** `./Setup/kde-settings.sh` (`--status`, `--breeze-dark`, `--kvantum`, `--list`)
- **Terminal predeterminada:** `kitty` (`Ctrl+Alt+T` en `kglobalshortcutsrc`)
- **Servicemenus KIO de Dolphin:** `~/.local/share/kio/servicemenus/` (`open-in-kitty.desktop`, `open-in-antigravity.desktop`)

```bash
# Capturas de pantalla y grabación en Wayland con Spectacle
spectacle -r   # Captura de región rectangular
spectacle -R   # Grabación de pantalla en Wayland

# Listar plasmoids y scripts de KWin instalados
kpackagetool6 --type Plasma/Applet --list
kpackagetool6 --type KWin/Script --list
```

---

## 4. Diagnóstico de Sesión y Servicios de Plasma 6

```bash
# Comprobar versiones de Plasma y KWin
plasmashell --version
kwin_wayland --version

# Reiniciar plasmashell o reconfigurar KWin sin cerrar sesión
systemctl --user restart plasma-plasmashell.service
qdbus6 org.kde.KWin /KWin reconfigure

# Logs recientes de Plasma y KWin
journalctl --user -u plasma-plasmashell.service -n 50 --no-pager
journalctl --user -u plasma-kwin_wayland.service -n 50 --no-pager
```
