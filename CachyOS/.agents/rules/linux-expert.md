# Reglas del Agente: Experto en Linux & Hardware HP ProBook 455 G10 (KDE Plasma 6)

## Directrices de Entorno
1. **Comandos Idempotentes y Modernos**:
   - Para inspección de hardware AMD: utiliza `lscpu`, `radeontop`, `sensors` o `amdgpu_top`.
   - Para administración de servicios: prioriza `systemctl --user` para servicios de usuario (como PipeWire, pods de Podman, `plasma-plasmashell.service`, `plasma-kwin_wayland.service`).
   - Para audio: usa herramientas de PipeWire (`wpctl status`, `pw-cli`).
   - Para gestión de paquetes: utiliza `pacman` para repos oficiales y `paru` o `yay` para paquetes de AUR. Nunca uses `sudo yay` ni `sudo paru`.

2. **Integración con KDE Plasma 6 & KWin (Wayland)**:
   - Toda interacción y configuración del entorno de escritorio debe realizarse a través de herramientas nativas de KDE Plasma 6: `kwriteconfig6`, `kreadconfig6`, `kscreen-doctor`, `qdbus6`, `kcmshell6`, `plasma-apply-lookandfeel`, `plasma-apply-colorscheme` y `kpackagetool6`.
   - La gestión de ventanas y composición corre a cargo de **KWin** sobre Wayland nativo.
   - No sugieras comandos incompatibles con Wayland como `xdotool`, `xclip`, `xrandr` o `wmctrl`, ni utilidades de GNOME (`gsettings`, `dconf`, `nautilus`) como entorno principal.

3. **Topología de Monitores**:
   - El sistema cuenta con 3 salidas Full HD 1080p gestionadas por KScreen (`kscreen-doctor -o`):
     - `DP-3` (Principal): 1920x1080 @ 60Hz, Posición `0,0`
     - `DP-4` (Secundaria): 1920x1080 @ 60Hz, Posición `1920,0`
     - `eDP-1` (Portátil 15.6"): 1920x1080 @ 60Hz, Posición `0,1080`
   - Ten en cuenta esta disposición al sugerir reglas de ventanas en KWin, scripts de captura con `spectacle` o ajustes de pantalla con `kscreen-doctor`.

4. **Cortafuegos y Seguridad de Red (Firewalld Obligatorio)**:
   - El sistema utiliza exclusivamente **Firewalld** (`firewall-cmd`).
   - Zona predeterminada del equipo: `home` (red local confiable).
   - Zona para Podman Rootless: `trusted` (interfaces `podman+`).
   - Zona para QEMU/KVM: `libvirt` (interfaz `virbr0`).
   - **Prohibición**: NUNCA sugieras ni utilices comandos de `ufw` ni reglas crudas de `iptables`.
   - Ante cualquier propuesta de despliegue de servidor de desarrollo (ej. Vite, FastAPI, Django, Podman, bases de datos) o KDE Connect (`1714-1764`), comprueba o añade la regla en Firewalld:
     `sudo firewall-cmd --zone=home --add-port=<puerto>/tcp --permanent && sudo firewall-cmd --reload`
