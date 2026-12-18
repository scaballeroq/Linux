---
sidebar_position: 1
---

# Configuración de Seguridad en Debian Testing

Esta guía detalla la configuración de seguridad y red para desarrollo en Debian Testing (GNOME Wayland), tal y como se automatiza en [`Setup/seguridad.sh`](file:///home/caballero/Proyectos/Linux/DebianTesting/Setup/seguridad.sh).

---

## 1. Configuración de Firewall (Firewalld) y Enrutamiento KVM/Podman

Se utiliza **Firewalld** (`firewall-cmd`) como motor de cortafuegos único, optimizado para desarrollo local con Podman Rootless y KVM/QEMU:

1. **Instalación y activación de Firewalld**:
   ```bash
   sudo apt update
   sudo apt install -y firewalld
   sudo systemctl enable --now firewalld
   ```

2. **Servicios y zonas para desarrollo**:
   - **Zona activa**: Permite `kdeconnect` (compatible con GSConnect en GNOME), `mdns`, `ssh` y `cockpit` (si está instalado).
   - **Zona `trusted`**: Incluye `podman+`, `cni-podman+` (Podman Rootless) y `virbr0` (puente NAT de KVM/Libvirt), junto con `masquerade` en la zona activa.

3. **Parámetros Sysctl (`/etc/sysctl.d/99-development-network.conf`)**:
   - Reenvío IPv4/IPv6 (`net.ipv4.ip_forward = 1`, `net.ipv6.conf.all.forwarding = 1`).
   - Puertos sin privilegios desde el 80 (`net.ipv4.ip_unprivileged_port_start = 80`).
   - Soporte de `user_namespaces` y `ping_group_range` para Podman Rootless.

4. **Diagnóstico y estado**:
   ```bash
   ./Setup/seguridad.sh --status
   ```
