#!/bin/bash
# mount-workspace.sh - Configuración de automontaje permanente de la partición Workspace en /etc/fstab

set -euo pipefail

if [ "$EUID" -ne 0 ]; then
    SUDO="sudo"
else
    SUDO=""
fi

TARGET_USER="${SUDO_USER:-$USER}"
TARGET_HOME=$(getent passwd "$TARGET_USER" | cut -d: -f6)
TARGET_HOME="${TARGET_HOME:-$HOME}"
MOUNT_POINT="$TARGET_HOME/Workspace"
KNOWN_UUID="74A413DE-2268-4F03-998C-68A3ABA151CF"

show_help() {
    cat <<EOF
💾 Configurador de Partición Workspace - Debian Testing

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Detecta la partición Workspace, la añade a /etc/fstab y la monta.
  --status, -s      Muestra el estado de montaje y la entrada en /etc/fstab.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE PARTICIÓN WORKSPACE"
    echo "================================================================="
    echo "• Punto de montaje:  $MOUNT_POINT"
    echo "• Montada:           $(mountpoint -q "$MOUNT_POINT" 2>/dev/null && echo '✅ Sí' || echo '❌ No')"
    echo "• Entrada fstab:     $(grep -q "$MOUNT_POINT" /etc/fstab 2>/dev/null && echo '✅ Configurada' || echo '❌ No')"
    if mountpoint -q "$MOUNT_POINT" 2>/dev/null; then
        echo "• Uso de disco:      $(df -h "$MOUNT_POINT" | awk 'NR==2 {print $3 " / " $2 " (" $5 ")"}')"
    fi
    echo "================================================================="
}

case "${1:-}" in
    --status|-s|status) show_status; exit 0 ;;
    --help|-h|help) show_help; exit 0 ;;
esac

if [ "$EUID" -ne 0 ] && ! command -v sudo &>/dev/null; then
    echo "❌ Error: 'sudo' no está disponible."
    exit 1
fi

echo "🚀 Configurando montaje automático de la partición Workspace..."

# 1. Identificar la partición por Etiqueta "Workspace" o por el UUID conocido
PART_DEV=$(blkid -L "Workspace" 2>/dev/null || blkid -U "$KNOWN_UUID" 2>/dev/null || lsblk -no PATH,UUID 2>/dev/null | grep "$KNOWN_UUID" | awk '{print $1}' | head -n1 || true)

if [ -z "$PART_DEV" ]; then
    # Buscar una partición ext4/btrfs secundaria sin punto de montaje asignado
    PART_DEV=$(lsblk -lno PATH,FSTYPE,MOUNTPOINT 2>/dev/null | awk '$2 ~ /^(ext4|btrfs)$/ && $3 == "" {print $1}' | head -n1 || true)
fi

if [ -z "$PART_DEV" ]; then
    echo "⚠️ No se encontró la partición de Workspace en el sistema."
    exit 0
fi

# Obtener UUID y tipo de sistema de archivos
PART_UUID=$($SUDO blkid -s UUID -o value "$PART_DEV" || true)
FS_TYPE=$($SUDO blkid -s TYPE -o value "$PART_DEV" || echo "ext4")

# Asignar la etiqueta 'Workspace' si es ext2/ext3/ext4 y no la tiene
if [[ "$FS_TYPE" == ext* ]]; then
    CURRENT_LABEL=$($SUDO e2label "$PART_DEV" 2>/dev/null || true)
    if [ "$CURRENT_LABEL" != "Workspace" ]; then
        echo "ℹ️ Asignando etiqueta de disco 'Workspace' a $PART_DEV..."
        $SUDO e2label "$PART_DEV" "Workspace" 2>/dev/null || true
    fi
fi

if [ -z "$PART_UUID" ]; then
    PART_UUID="$KNOWN_UUID"
fi

echo "✅ Partición Workspace detectada: $PART_DEV (UUID: $PART_UUID, FS: $FS_TYPE)"

# 2. Crear punto de montaje si no existe
$SUDO mkdir -p "$MOUNT_POINT"

# 3. Configurar automontaje seguro en /etc/fstab
FSTAB_LINE="UUID=$PART_UUID $MOUNT_POINT $FS_TYPE defaults,noatime,nofail 0 2"

if ! grep -q "$PART_UUID" /etc/fstab && ! grep -q "$MOUNT_POINT" /etc/fstab; then
    echo "ℹ️ Añadiendo entrada de montaje automático en /etc/fstab..."
    echo "# Partición de Datos Workspace" | $SUDO tee -a /etc/fstab > /dev/null
    echo "$FSTAB_LINE" | $SUDO tee -a /etc/fstab > /dev/null
    echo "✅ Entrada añadida a /etc/fstab con opción nofail (Arranque seguro)."
else
    echo "✅ La entrada para Workspace ya existe en /etc/fstab."
fi

# 4. Montar partición y asegurar permisos al usuario (sin chown -R masivo si ya es del usuario)
echo "ℹ️ Montando partición y verificando permisos de usuario..."
if ! mountpoint -q "$MOUNT_POINT" 2>/dev/null; then
    $SUDO mount "$MOUNT_POINT" 2>/dev/null || $SUDO mount -a 2>/dev/null || true
fi

CURRENT_OWNER=$(stat -c '%U' "$MOUNT_POINT" 2>/dev/null || true)
if [ "$CURRENT_OWNER" != "$TARGET_USER" ]; then
    $SUDO chown "$TARGET_USER:$TARGET_USER" "$MOUNT_POINT"
fi

echo "================================================================="
echo "✅ Partición Workspace configurada para montarse automáticamente en:"
echo "👉 $MOUNT_POINT"
echo "================================================================="
