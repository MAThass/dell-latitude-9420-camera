#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Go back to Fedora's libcamera packages (distro-sync of every libcamera
# package with an ".ov01a1s" release).
set -eu
[ "$(id -u)" -eq 0 ] || { echo "ERROR: run with sudo" >&2; exit 1; }
mapfile -t PKGS < <(rpm -qa --qf '%{NAME} %{RELEASE}\n' | awk '$2 ~ /\.(ov01a1s|rgbir)/ {print $1}')
if [ "${#PKGS[@]}" -eq 0 ]; then
	echo "No patched libcamera packages installed."
	exit 0
fi
dnf distro-sync -y "${PKGS[@]}"
if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
	uid="$(id -u "$SUDO_USER")"
	sudo -u "$SUDO_USER" XDG_RUNTIME_DIR="/run/user/$uid" \
		systemctl --user restart wireplumber pipewire pipewire-pulse || true
fi
echo "Fedora's libcamera is back."
