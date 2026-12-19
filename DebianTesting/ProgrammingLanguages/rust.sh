#!/bin/bash
# rust.sh - Instalación y configuración de Rust (rustup + cargo-binstall) para Debian 14 Testing (Forky)

set -euo pipefail

export PATH="$HOME/.cargo/bin:$HOME/.local/bin:$PATH"

if [ "$EUID" -ne 0 ]; then
    SUDO="sudo"
else
    SUDO=""
fi
export DEBIAN_FRONTEND=noninteractive

show_help() {
    cat <<EOF
🦀 Instalador de Rust (rustup + cargo-binstall) - Debian Testing (Forky)

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Instala dependencias, rustup, clippy, rustfmt, rust-analyzer y cargo-binstall.
  --status, -s      Muestra las versiones de rustc, cargo, rustup y cargo-binstall.
  --help, -h        Muestra este mensaje de ayuda.
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE RUST - DEBIAN TESTING (FORKY)"
    echo "================================================================="
    echo "• rustup:          $(command -v rustup &>/dev/null && rustup --version 2>/dev/null | head -n1 || echo '❌ No instalado')"
    echo "• rustc:           $(command -v rustc &>/dev/null && rustc --version 2>/dev/null || echo '❌ No instalado')"
    echo "• cargo:           $(command -v cargo &>/dev/null && cargo --version 2>/dev/null || echo '❌ No instalado')"
    echo "• cargo-binstall:  $(command -v cargo-binstall &>/dev/null && cargo-binstall -V 2>/dev/null || echo '❌ No instalado')"
    echo "================================================================="
}

case "${1:-}" in
    --status|-s|status) show_status; exit 0 ;;
    --help|-h|help) show_help; exit 0 ;;
esac

echo "ℹ️ Instalando dependencias de compilación para Rust..."
$SUDO apt-get update -qq
$SUDO apt-get install -y build-essential cmake libssl-dev pkg-config curl

if ! command -v rustup &> /dev/null; then
    echo "ℹ️ Instalando Rust vía rustup..."
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --no-modify-path
else
    echo "✅ Rust ya está instalado. Actualizando toolchain..."
    rustup update
fi

# Configuración Modular
if [ -d "/etc/bashrc.d" ] || [ -d "$HOME/.bashrc.d" ]; then
    mkdir -p "$HOME/.bashrc.d"
    cat <<'EOF' > "$HOME/.bashrc.d/rust.sh"
# Rust Environment
if [ -f "$HOME/.cargo/env" ]; then
    . "$HOME/.cargo/env"
fi
EOF
    echo "✅ Configuración modular de Rust creada en ~/.bashrc.d/rust.sh"
else
    if ! grep -q ".cargo/env" "$HOME/.bashrc" 2>/dev/null; then
        printf '\n# Rust Environment\nif [ -f "$HOME/.cargo/env" ]; then . "$HOME/.cargo/env"; fi\n' >> "$HOME/.bashrc"
    fi
fi

# Cargar entorno para el resto del script
if [ -f "$HOME/.cargo/env" ]; then
    # shellcheck source=/dev/null
    . "$HOME/.cargo/env"
fi

echo "ℹ️ Asegurando componentes esenciales (clippy, rustfmt, rust-analyzer)..."
rustup component add clippy rustfmt rust-analyzer 2>/dev/null || true

if ! command -v cargo-binstall &> /dev/null; then
    echo "ℹ️ Instalando cargo-binstall (permite instalar binarios de Rust sin compilar)..."
    curl -L --proto '=https' --tlsv1.2 -sSf https://raw.githubusercontent.com/cargo-bins/cargo-binstall/main/install-from-binstall-release.sh | bash
else
    echo "✅ cargo-binstall ya está instalado."
fi

echo "✅ Rust configurado correctamente."
