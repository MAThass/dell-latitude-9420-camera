#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Install the libcamera packages built by build-libcamera-rpm.sh in place of
# Fedora's. Only libcamera subpackages that are already installed are
# replaced (libcamera and libcamera-ipa are always installed). PipeWire of
# the user who ran sudo is restarted, so applications see the new library.
#
# Undo: sudo bash uninstall-libcamera-rpm.sh
set -eu

REPO="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
RPMS="$REPO/build/rpmbuild/RPMS/x86_64"

die() { echo "ERROR: $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "run with sudo"
ls "$RPMS"/libcamera-[0-9]*.ov01a1s.*.rpm >/dev/null 2>&1 ||
	die "no packages in $RPMS, run scripts/build-libcamera-rpm.sh first (without sudo)"

PKGS=()
for f in "$RPMS"/*.ov01a1s.*.rpm; do
	name="$(rpm -qp --qf '%{NAME}' "$f")"
	case "$name" in *-debuginfo | *-debugsource) continue ;; esac
	if [ "$name" = libcamera ] || [ "$name" = libcamera-ipa ] || rpm -q "$name" >/dev/null 2>&1; then
		PKGS+=("$f")
	fi
done
echo "Installing:"
printf '  %s\n' "${PKGS[@]}"
dnf install -y "${PKGS[@]}"

if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
	uid="$(id -u "$SUDO_USER")"
	sudo -u "$SUDO_USER" XDG_RUNTIME_DIR="/run/user/$uid" \
		systemctl --user restart wireplumber pipewire pipewire-pulse &&
		echo "PipeWire restarted"
fi
echo "Done. Open a camera application (e.g. Snapshot) to test."
