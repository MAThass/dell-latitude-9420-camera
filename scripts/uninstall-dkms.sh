#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Remove the DKMS camera modules from all kernels. After a reboot the
# kernel's own modules are used again.
set -eu
NAME="latitude9420-camera"
[ "$(id -u)" -eq 0 ] || { echo "ERROR: run with sudo" >&2; exit 1; }
if command -v dkms >/dev/null; then
	for v in $(dkms status -m "$NAME" 2>/dev/null | sed -En "s#^$NAME[/,] ?([^,: ]+).*#\1#p" | sort -u); do
		dkms remove -m "$NAME" -v "$v" --all || true
	done
fi
rm -rf /usr/src/"$NAME"-*
rm -f "/etc/depmod.d/$NAME.conf"
# Leftovers of a manual install that DKMS may have saved and put back
rm -rf /lib/modules/*/updates/latitude9420-camera
for k in /lib/modules/*; do [ -d "$k/kernel" ] && depmod -a "$(basename "$k")"; done
echo "Removed. Reboot to go back to the kernel's own modules."
