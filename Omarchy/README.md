# Omarchy 4.6.1 - Arch Linux & Hyprland Workstation

Perfil de aprovisionamiento, dotfiles y optimización de **Omarchy 4.6.1** para el portátil **HP ProBook 455 G10** dentro del monorepo Linux.

---

## 💻 Especificaciones de la Estación de Trabajo

- **Dispositivo:** Portátil HP ProBook 455 G10
- **Procesador (CPU):** AMD Ryzen 7 7730U (8 núcleos / 16 hilos, Zen 3 / Barcelo-R, boost hasta 4.5 GHz)
- **Gráficos (GPU):** AMD Radeon Graphics integrada (Vega 8, driver `amdgpu`, Mesa RADV Vulkan, VA-API hardware decoding)
- **Memoria RAM:** 32 GB DDR4 (3200 MHz) con ZRAM swap dinámico (8 GB, compresión `zstd`)
- **Almacenamiento:** SSD NVMe 512 GB Kioxia KBG50ZNV512G con `fstrim.timer` activo
- **Audio:** PipeWire + WirePlumber (`wpctl`)
- **Cortafuegos:** **UFW** (`ufw.service`) nativo de Omarchy (política `deny incoming`, `allow outgoing`, `DEFAULT_FORWARD_POLICY="ACCEPT"` para contenedores y Libvirt)
- **Entorno Gráfico:** Wayland Nativo (Hyprland + Omarchy Shell / Quickshell)

---

## 🖥️ Topología Multi-Monitor Triple Pantalla (Full HD 1080p @ 60Hz)

```text
               +---------------------------+  +---------------------------+
               |      LG 32" (DP-3)        |  |      SONY 32" (DP-4)      |
               |        (Principal)        |  |        (Secundaria)       |
               |      1920x1080 @ 60Hz     |  |      1920x1080 @ 60Hz     |
               |      Posición: 0,0        |  |      Posición: 1920,0     |
               |   [ Workspaces: 1..4 ]    |  |   [ Workspaces: 5..7 ]    |
               +---------------------------+  +---------------------------+
               |    PORTÁTIL 15.6" (eDP-1) |
               |      1920x1080 @ 60Hz     |
               |      Posición: 0,1080     |
               |   [ Workspaces: 8 y 9 ]   |
               +---------------------------+
```

---

## 🚀 Despliegue y Orquestación con `just`

El archivo [`justfile`](justfile) automatiza la configuración completa del sistema de forma modular e idempotente:

```bash
# Ver todas las recetas disponibles
just

# Aprovisionamiento completo del sistema
just setup-all

# Diagnóstico de telemetría del equipo (CPU, GPU, Wayland, UFW, ZRAM, Audio)
just status

# Ver estado de pantallas en Hyprland
just monitors
```

### Recetas Principales

| Comando | Descripción |
| :--- | :--- |
| `just fstrim` / `just fstrim-status` | Mantenimiento semanal SSD NVMe (`fstrim.timer` y diagnóstico) |
| `just chaotic-aur` / `just chaotic-status` | Repositorio Chaotic-AUR, firmas digitales y optimización Pacman |
| `just security` / `just security-status` | Cortafuegos UFW nativo, DNS-over-TLS y endurecimiento `sysctl` |
| `just fonts` / `just fonts-status` | Instalación y estado de Nerd Fonts (`JetBrainsMono`, `FiraCode`, etc.) |
| `just bash-setup` / `just bash-status` | Integración modular de `Bash.Setup/` en `~/.bashrc` |
| `just virtualization` / `just virtualization-status` | KVM/QEMU, Libvirt, `virt-manager`, VirtioFS y VirGL 3D |
| `just cockpit` / `just cockpit-status` | Panel web de administración Cockpit (puerto 9090 con UFW) |
| `just mise` | Verificación y optimización de Mise (`jobs = 16`, autocompletados) |
| `just languages` / `just lang-status` | Node.js LTS (`mise`), Python/`uv` y Rust (`rustup` + `mold`) |
| `just ides` / `just ide-status` | Google Antigravity Desktop y Google Antigravity IDE Engine |
| `just yt-dlp` / `just yt-dlp-status` | Complementos multimedia (`aria2`, `curl_cffi`, `mutagen`) y VA-API |
| `just docker-setup` / `just docker-status` | `docker.socket`, `daemon.json`, red `proxy-net` y Lazydocker |
| `just docker-sudoless` | Habilita Docker sin `sudo` mediante el script de seguridad de Omarchy |

---

## 🔒 Arquitectura de Seguridad (UFW por Defecto)

Omarchy 4.6.1 integra **UFW (Uncomplicated Firewall)** como cortafuegos predeterminado del sistema:
- **Motor:** `ufw` (`ufw.service`) con políticas base `deny incoming`, `allow outgoing` y reenvío `DEFAULT_FORWARD_POLICY="ACCEPT"` para contenedores y máquinas virtuales.
- **Servicios expuestos en LAN:** LocalSend (`53317` TCP/UDP), GSConnect / KDE Connect (`1714-1764` TCP/UDP), mDNS (`5353` UDP), SSH (`22` TCP).
- **Contenedores y Virtualización:** Enrutamiento DNS de Docker/Podman hacia host `172.17.0.1:53` y reenvío para `podman+` / `virbr0`.
- **Desarrollo Modular (`--dev-ports`):** Apertura bajo demanda de puertos Next.js (`3000`), Vite (`5173`), FastAPI (`8000`) y Web (`8080`).
- **Privacidad:** DNS-over-TLS oportunista mediante `systemd-resolved` con Quad9 y Cloudflare.
- **Script de Gestión:** [`Setup/seguridad.sh`](Setup/seguridad.sh) permite auditar el estado (`--status`), abrir/cerrar puertos (`--allow-port`, `--deny-port`, `--delete-port`, `--dev-ports`) y aplicar endurecimiento de Kernel `sysctl`.

---

## 📚 Documentación Adicional

- [Reglas y Perfil del Agente Omarchy](.agents/AGENTS.md)
- [Módulos de Shell Bash.Setup](Bash.Setup/README.md)
- [Entornos Docker y Servicios Compartidos](Docker/README.md)
- [Notas de Virtualización KVM/QEMU](Virtualizacion/Notas_Virtualizacion.md)
