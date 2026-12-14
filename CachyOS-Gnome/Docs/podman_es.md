---
sidebar_position: 8
---

# Gestión de Contenedores con Podman y Quadlets en CachyOS Workstation

Esta guía detalla la arquitectura profesional de contenedores **Podman Rootless** y **Systemd Quadlets** gestionada en la carpeta `Podman`.

A diferencia de Docker tradicional, Podman funciona por defecto de manera segura **sin demonio permanente (daemonless)** y **sin privilegios de root (rootless)**, integrando los contenedores como servicios nativos de Systemd del usuario mediante la especificación **Quadlets**.

---

## 1. Arquitectura del Entorno

```
Podman/
├── install/                  # Scripts de aprovisionamiento
│   ├── podman-install.sh     # Instala y configura Podman rootless
│   └── quadlets-setup.sh     # Estructura de systemd para Quadlets
│
├── lib/
│   └── podman-utils.sh       # CLI principal de gestión de proyectos y servicios
│
├── templates/                # Plantillas listas para producción
│   ├── python-postgres/      # Python (FastAPI/Uvicorn Hot-Reload) + PostgreSQL
│   ├── python-postgres-redis/# Python + PostgreSQL + Redis (Celery / Caché)
│   └── fullstack/            # Traefik + Keycloak + PostgreSQL + Backend + Frontend
│
├── services-shared/          # Servicios globales compartidos
│   ├── traefik.container     # Proxy inverso global
│   ├── keycloak.container    # Autenticación centralizada OAuth2/OIDC
│   ├── postgres-global.container  # PostgreSQL multi-tenant
│   └── redis-global.container     # Redis compartido
│
└── projects/                 # Tus proyectos locales (gitignored)
```

---

## 2. Instalación y Puesta en Marcha (`podman-install.sh`)

Instala Podman, complementos de orquestación y configura el entorno rootless:

```bash
just podman
# o ./Podman/install/podman-install.sh
```

El script automatiza:
1. **Paquetes OCI Nativos**: `podman`, `crun`, `netavark`, `aardvark-dns`, `catatonit`, `passt` (pila de red `pasta` zero-copy), `podman-compose`, `podman-docker`, `buildah` y `skopeo` (usando `overlay` nativo del kernel sobre Btrfs sin sobrecarga FUSE).
2. **Motor Optimizado (`containers.conf`)**: `runtime = "crun"`, `default_rootless_network_cmd = "pasta"`, `log_driver = "journald"`, `tz = "local"` e `image_parallel_copies = 8` con compresión `zstd` para el Ryzen 7 7730U + NVMe.
3. **Persistencia y Auto-Update**: `loginctl enable-linger $USER` y `podman-auto-update.timer` activo en systemd de usuario.
4. **Socket de Usuario e IDEs**: Activa `podman.socket` y propaga `DOCKER_HOST="unix:///run/user/$UID/podman/podman.sock"` tanto en `~/.config/environment.d/10-podman.conf` como en caliente vía D-Bus para VS Code, JetBrains, DevContainers y Antigravity en GNOME Wayland.
5. **CLI Global**: Crea el enlace simbólico `~/.local/bin/podman-utils` con autocompletado para Zsh y Bash.

---

## 3. Diagnóstico del Sistema (`podman-utils doctor`)

Comprueba la salud del entorno de contenedores:

```bash
podman-utils doctor
# o
just podman-status
```

---

## 4. Gestión de Proyectos con `podman-utils`

### Crear un nuevo proyecto desde plantilla:
```bash
# Python + PostgreSQL:
podman-utils create python-postgres mi-api

# Python + PostgreSQL + Redis:
podman-utils create python-postgres-redis mi-api-celery

# Fullstack con autenticación y proxy:
podman-utils create fullstack mi-app
```

### Ciclo de vida del proyecto:
```bash
# Iniciar todos los contenedores del proyecto:
podman-utils start mi-api

# Ver estado y puertos asignados:
podman-utils status mi-api

# Visualizar logs en tiempo real:
podman-utils logs mi-api
# o de un servicio concreto:
podman-utils logs mi-api backend

# Habilitar o deshabilitar autoinicio al iniciar sesión:
podman-utils enable mi-api
podman-utils disable mi-api

# Reiniciar, detener o limpiar recursos sin uso:
podman-utils restart mi-api
podman-utils stop mi-api
podman-utils prune

# Eliminar proyecto y sus volúmenes asociados de forma aislada:
podman-utils destroy mi-api
```

---

## 5. Servicios Globales Compartidos

Servicios compartidos entre múltiples proyectos para ahorrar memoria y centralizar puertos:

```bash
# Instalar Traefik como proxy inverso global:
podman-utils install-global traefik

# Instalar base de datos PostgreSQL compartida:
podman-utils install-global postgres-global

# Instalar Redis compartido:
podman-utils install-global redis-global

# Instalar servidor de identidad Keycloak:
podman-utils install-global keycloak
```

Control con systemd de usuario:
```bash
systemctl --user start traefik.service
systemctl --user status postgres-global.service
```

---

## 6. Hot-Reload en Desarrollo

Las plantillas montan automáticamente el código fuente en caliente dentro del contenedor:
- `projects/mi-api/src/main.py`: Se recarga automáticamente con Uvicorn al guardar cambios en tu IDE.
- `projects/mi-app/frontend/`: Recarga en vivo para React/Vue/Node.

---

## Verificación

- **Estado Rootless**: Ejecuta `podman info` y verifica que `rootless: true`.
- **Socket**: Ejecuta `podman version` y comprueba la conexión tanto con el cliente como con el servidor.
- **Systemd Units**: Ejecuta `systemctl --user list-units "*container*"` para ver los servicios generados por Quadlets.
