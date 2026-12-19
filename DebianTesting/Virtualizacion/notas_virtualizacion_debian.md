# Manual de Virtualización de Alto Rendimiento (KVM/QEMU) en Debian Testing (Forky)

Este manual detalla la configuración y optimización de **KVM / QEMU / Libvirt / virt-manager** para **Debian Testing (Forky)** en estación de trabajo AMD Ryzen 7 7730U (Wayland / GNOME Shell), con aceleración de hardware, soporte TPM 2.0, carpetas compartidas VirtIO-FS y backend `nftables` integrado con **Firewalld**.

---

## 0. Uso rápido mediante el script automatizado

```bash
# Ejecutar instalación y configuración idempotente
just virtualization
# o directamente:
./Virtualizacion/virtualization.sh

# Consultar estado actual (sin realizar cambios)
./Virtualizacion/virtualization.sh --status

# Ayuda de opciones
./Virtualizacion/virtualization.sh --help
```

---

## 1. Instalación de Paquetes
Instalamos QEMU, libvirt, virt-manager, firmware UEFI (`ovmf`), soporte TPM 2.0 (`swtpm`, `swtpm-tools`), carpetas compartidas VirtIO-FS (`virtiofsd`) y herramientas de diagnóstico:

```bash
sudo apt-get update
sudo apt-get install -y \
    qemu-system-x86 qemu-utils qemu-block-extra \
    libvirt-daemon-system libvirt-clients \
    virt-manager virt-viewer virtinst virtiofsd \
    dnsmasq-base dmidecode netcat-openbsd nftables \
    ovmf swtpm swtpm-tools libosinfo-bin guestfs-tools \
    tuned acl polkitd
```

> [!NOTE]
> Se utiliza `dnsmasq-base` en lugar de `dnsmasq` para evitar que el demonio del sistema capture el puerto 53 del host, permitiendo a `libvirt` gestionar su propia red NAT virtual (`virbr0`).
> En Debian Testing (Forky), `virtiofsd` se distribuye como paquete independiente en Rust y es necesario para compartir directorios entre el host y las máquinas virtuales mediante `virtiofs`.

---

## 2. Aceleración del Kernel y Virtualización Anidada (Nested KVM)

### Virtualización Anidada:
- **AMD (Ryzen / Zen 3)**: `/etc/modprobe.d/kvm_amd.conf` -> `options kvm_amd nested=1`
- **Intel**: `/etc/modprobe.d/kvm_intel.conf` -> `options kvm_intel nested=1`

### Aceleración de Red y Sockets del Kernel (`vhost_net` y `vhost_vsock`):
```bash
cat <<'EOF' | sudo tee /etc/modules-load.d/kvm-vhost.conf
vhost_net
vhost_vsock
EOF
sudo modprobe vhost_net
sudo modprobe vhost_vsock
```

---

## 3. Audio Nativo y Permisos QEMU
Debian gestiona QEMU bajo el usuario `libvirt-qemu` y grupo `kvm`. El audio de las máquinas virtuales se canaliza de forma transparente hacia tu sesión de **PipeWire / WirePlumber** en Wayland mediante el cliente SPICE de `virt-manager` / `virt-viewer`.

---

## 4. Backend de Firewall Nftables e Integración con Firewalld
En `/etc/libvirt/network.conf` se configura `nftables` nativo (sin dependencias heredadas de `iptables`):
```ini
firewall_backend = "nftables"
```

Si **Firewalld** está activo en el sistema, la interfaz puente virtual `virbr0` debe permanecer en la zona `trusted` para permitir DHCP, DNS y NAT sin bloqueos:
```bash
sudo firewall-cmd --permanent --zone=trusted --add-interface=virbr0
sudo firewall-cmd --reload
```

---

## 5. Controladores VirtIO para Windows (`virtio-win.iso`)
Descarga automática de la ISO estable más reciente del proyecto Fedora (en `~/Descargas/virtio-drivers/virtio-win.iso`):
```bash
curl -fsSL -o ~/Descargas/virtio-drivers/virtio-win.iso \
  https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/stable-virtio/virtio-win.iso
```

---

## 6. Sockets, Secretos, Red y Perfil Tuned (`virtual-host`)
```bash
sudo systemctl enable --now virtlogd.socket virtlockd.socket
sudo systemctl enable --now libvirtd.socket libvirtd-ro.socket libvirtd-admin.socket
sudo systemctl enable --now libvirtd.service
sudo systemctl start virt-secret-init-encryption.service
sudo virsh net-autostart default && sudo virsh net-start default
sudo virsh pool-autostart default && sudo virsh pool-start default
sudo systemctl enable --now tuned.service
sudo tuned-adm profile virtual-host
```

> [!TIP]
> Si el equipo está conectado por Ethernet cableada (`en*` / `eth*`) bajo NetworkManager, `virtualization.sh` crea automáticamente el puente `br0` (`host-bridge`) para acceso directo en LAN; en conexiones Wi-Fi utiliza la red NAT `default` (`virbr0`).
> También puedes gestionar las máquinas virtuales vía web habilitando Cockpit (`just cockpit`), que incluye el módulo `cockpit-machines`.

---

## 7. Permisos de Usuario, Polkit y Directorio de Imágenes (ACL)

```bash
sudo usermod -aG libvirt,kvm "$USER"
sudo setfacl -R -m u:"$USER":rwX /var/lib/libvirt/images
sudo setfacl -d -m u:"$USER":rwX /var/lib/libvirt/images
export LIBVIRT_DEFAULT_URI="qemu:///system"
```

Regla de Polkit (`/etc/polkit-1/rules.d/80-libvirt.rules`):
```javascript
polkit.addRule(function(action, subject) {
    if (action.id == "org.libvirt.unix.manage" && subject.isInGroup("libvirt")) {
        return polkit.Result.YES;
    }
});
```

---
> [!IMPORTANT]
> Recuerda reiniciar la sesión o el equipo tras la instalación para aplicar los grupos `libvirt` y `kvm` a tu usuario.
