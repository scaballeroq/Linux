#!/bin/bash
# =============================================================================
# ALIASES PARA GNOME SHELL (gnome_settings.sh) - Debian 14 (Forky) Wayland
# =============================================================================
# Nota: La aplicación inicial de GSettings se realiza en Setup/gnome-settings.sh
# para evitar ralentizar la apertura de cada nueva terminal.

# Solo cargar si la sesión activa es GNOME
[[ "${XDG_CURRENT_DESKTOP:-}" == *GNOME* ]] || return 0 2>/dev/null || exit 0

_gnome_settings_self="$(readlink -f "${BASH_SOURCE[0]}" 2>/dev/null || printf '%s' "${BASH_SOURCE[0]}")"
_debian_testing_root="$(cd "$(dirname "$_gnome_settings_self")/.." 2>/dev/null && pwd)"
alias gnome-extensions-list='gnome-extensions list --enabled'
alias gnome-apply-settings='"$_debian_testing_root/Setup/gnome-settings.sh"'
unset _gnome_settings_self _debian_testing_root

alias gnome-night-light-on='gsettings set org.gnome.settings-daemon.plugins.color night-light-enabled true'
alias gnome-night-light-off='gsettings set org.gnome.settings-daemon.plugins.color night-light-enabled false'

alias gnome-theme-dark='gsettings set org.gnome.desktop.interface color-scheme "prefer-dark"'
alias gnome-theme-light='gsettings set org.gnome.desktop.interface color-scheme "default"'

alias gnome-conf-display='gnome-control-center display'
alias gnome-conf-network='gnome-control-center network'
alias gnome-conf-keyboard='gnome-control-center keyboard'
alias gnome-conf-power='gnome-control-center power'
