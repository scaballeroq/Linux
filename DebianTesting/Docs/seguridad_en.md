---
sidebar_position: 1
---

# Security Configuration on Debian Testing

This guide details the security and development network configuration on Debian Testing (GNOME Wayland), as automated in [`Setup/seguridad.sh`](file:///home/caballero/Proyectos/Linux/DebianTesting/Setup/seguridad.sh).

---

## 1. Firewall (Firewalld) & KVM/Podman Routing

**Firewalld** (`firewall-cmd`) is used as the sole firewall engine, tailored for local development with Podman Rootless and KVM/QEMU:

1. **Install and enable Firewalld**:
   ```bash
   sudo apt update
   sudo apt install -y firewalld
   sudo systemctl enable --now firewalld
   ```

2. **Development Services & Zones**:
   - **Active zone**: Allows `kdeconnect` (compatible with GSConnect on GNOME), `mdns`, `ssh`, and `cockpit` (if installed).
   - **`trusted` zone**: Includes `podman+`, `cni-podman+` (Podman Rootless), and `virbr0` (KVM/Libvirt NAT bridge), with `masquerade` enabled on the active zone.

3. **Sysctl Parameters (`/etc/sysctl.d/99-development-network.conf`)**:
   - IPv4/IPv6 packet forwarding (`net.ipv4.ip_forward = 1`, `net.ipv6.conf.all.forwarding = 1`).
   - Unprivileged ports starting at 80 (`net.ipv4.ip_unprivileged_port_start = 80`).
   - `user_namespaces` and `ping_group_range` support for Podman Rootless.

4. **Status & Diagnostics**:
   ```bash
   ./Setup/seguridad.sh --status
   ```
