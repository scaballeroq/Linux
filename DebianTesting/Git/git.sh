#!/bin/bash
# git.sh - Instalación y configuración unificada de Git, Git-Delta, Lazygit y GitHub CLI (gh)
# Optimizado para Debian Testing (Forky)

set -euo pipefail

KEYRING_PATH="/etc/apt/keyrings/githubcli-archive-keyring.gpg"
GH_SOURCES_PATH="/etc/apt/sources.list.d/github-cli.sources"
GH_LEGACY_LIST_PATH="/etc/apt/sources.list.d/github-cli.list"

show_help() {
    cat <<EOF
🔧 Configurador Unificado de Git & GitHub CLI - Debian Testing (Forky)

Uso:
  $0 [OPCIÓN]

Opciones:
  (sin argumentos)  Instala Git, git-delta, lazygit y gh (GitHub CLI) vía APT
                    y aplica configuración global moderna de Git.
  --status, -s      Muestra el estado de las herramientas, repo APT y configuración Git.
  --help, -h        Muestra este mensaje de ayuda.

Variables de entorno opcionales:
  GIT_USER_NAME     Nombre para git config --global user.name
  GIT_USER_EMAIL    Correo para git config --global user.email
EOF
}

show_status() {
    echo "================================================================="
    echo "🔍 ESTADO DE GIT Y HERRAMIENTAS - DEBIAN TESTING (FORKY)"
    echo "================================================================="

    for cmd in git delta lazygit gh; do
        if command -v "$cmd" &>/dev/null; then
            local ver
            case "$cmd" in
                git)     ver=$(git --version 2>/dev/null | awk '{print $3}') ;;
                delta)   ver=$(delta --version 2>/dev/null | awk '{print $2}') ;;
                lazygit) ver=$(lazygit --version 2>/dev/null | grep -oP 'version=\K[^,]+' || echo "instalado") ;;
                gh)      ver=$(gh --version 2>/dev/null | head -n1 | awk '{print $3}') ;;
            esac
            printf "  • %-10s ✅ Instalado (%s)\n" "$cmd:" "$ver"
        else
            printf "  • %-10s ❌ No instalado\n" "$cmd:"
        fi
    done

    echo "-----------------------------------------------------------------"
    if [ -f "$GH_SOURCES_PATH" ] || [ -f "$GH_LEGACY_LIST_PATH" ]; then
        echo "  • Repo GH CLI:       ✅ Configurado"
    else
        echo "  • Repo GH CLI:       ❌ No configurado"
    fi

    if command -v gh &>/dev/null; then
        if gh auth status &>/dev/null; then
            echo "  • Sesión GH CLI:     ✅ Autenticado"
        else
            echo "  • Sesión GH CLI:     ⚠️  Sin autenticar (ejecuta: gh auth login)"
        fi
    fi

    echo "-----------------------------------------------------------------"
    echo "  • user.name:         $(git config --global --get user.name 2>/dev/null || echo '❌ Sin configurar')"
    echo "  • user.email:        $(git config --global --get user.email 2>/dev/null || echo '❌ Sin configurar')"
    echo "  • core.editor:       $(git config --global --get core.editor 2>/dev/null || echo 'por defecto')"
    echo "  • core.pager:        $(git config --global --get core.pager 2>/dev/null || echo 'por defecto')"
    echo "  • init.defaultBranch:$(git config --global --get init.defaultBranch 2>/dev/null || echo 'por defecto')"
    echo "  • pull.rebase:       $(git config --global --get pull.rebase 2>/dev/null || echo 'por defecto')"
    echo "  • merge.conflictstyle: $(git config --global --get merge.conflictstyle 2>/dev/null || echo 'por defecto')"
    echo "================================================================="
}

setup_github_cli_repo() {
    if [ -f "$GH_SOURCES_PATH" ] || [ -f "$GH_LEGACY_LIST_PATH" ]; then
        echo "ℹ️ Repositorio de GitHub CLI ya configurado."
        return 0
    fi

    echo "ℹ️ Configurando repositorio oficial de GitHub CLI (DEB822)..."
    if ! command -v curl &>/dev/null || ! command -v gpg &>/dev/null; then
        sudo apt-get update
        sudo apt-get install -y curl gpg ca-certificates
    fi

    sudo mkdir -p -m 755 /etc/apt/keyrings
    if [ ! -f "$KEYRING_PATH" ]; then
        curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo tee "$KEYRING_PATH" >/dev/null
        sudo chmod go+r "$KEYRING_PATH"
    fi

    local arch
    arch=$(dpkg --print-architecture)
    sudo tee "$GH_SOURCES_PATH" >/dev/null <<EOF
Types: deb
URIs: https://cli.github.com/packages
Suites: stable
Components: main
Architectures: ${arch}
Signed-By: ${KEYRING_PATH}
EOF
}

install_packages() {
    setup_github_cli_repo

    echo "ℹ️ Actualizando índices APT e instalando git, git-delta, lazygit y gh..."
    sudo apt-get update
    sudo apt-get install -y git git-delta lazygit gh
}

detect_editor() {
    if [ -n "${GIT_EDITOR:-}" ]; then
        echo "$GIT_EDITOR"
    elif command -v nvim &>/dev/null; then
        echo "nvim"
    elif command -v vim &>/dev/null; then
        echo "vim"
    elif command -v nano &>/dev/null; then
        echo "nano"
    else
        echo "vi"
    fi
}

configure_git() {
    echo "ℹ️ Aplicando configuración global moderna de Git..."

    local current_name current_email
    current_name=$(git config --global --get user.name 2>/dev/null || true)
    current_email=$(git config --global --get user.email 2>/dev/null || true)

    if [ -n "${GIT_USER_NAME:-}" ]; then
        git config --global user.name "$GIT_USER_NAME"
    elif [ -z "$current_name" ]; then
        echo "⚠️  git user.name no configurado. Define GIT_USER_NAME o ejecuta: git config --global user.name \"Tu Nombre\""
    fi

    if [ -n "${GIT_USER_EMAIL:-}" ]; then
        git config --global user.email "$GIT_USER_EMAIL"
    elif [ -z "$current_email" ]; then
        echo "⚠️  git user.email no configurado. Define GIT_USER_EMAIL o ejecuta: git config --global user.email \"tu@email.com\""
    fi

    # Flujo de trabajo moderno (Git 2.53+)
    git config --global init.defaultBranch main
    git config --global pull.rebase true
    git config --global rebase.autoStash true
    git config --global fetch.prune true
    git config --global push.autoSetupRemote true
    git config --global rerere.enabled true
    git config --global core.editor "$(detect_editor)"

    # Diffs y resolución de conflictos con Git-Delta
    git config --global core.pager "delta"
    git config --global interactive.diffFilter "delta --color-only"
    git config --global delta.navigate true
    git config --global delta.light false
    git config --global delta.line-numbers true
    git config --global diff.algorithm histogram
    git config --global diff.colorMoved default
    git config --global merge.conflictstyle zdiff3
}

main() {
    case "${1:-}" in
        --help|-h)
            show_help
            exit 0
            ;;
        --status|-s)
            show_status
            exit 0
            ;;
        "")
            install_packages
            configure_git
            echo "✅ Git, git-delta, lazygit y GitHub CLI configurados correctamente."
            ;;
        *)
            echo "❌ Opción desconocida: $1"
            show_help
            exit 1
            ;;
    esac
}

main "$@"
