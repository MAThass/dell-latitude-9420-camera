#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Remove the patched camera modules; after a reboot the kernel's own modules
# are used again. Optional argument: kernel version (default: running kernel).
set -eu
[ "$(id -u)" -eq 0 ] || { echo "ERROR: run with sudo" >&2; exit 1; }
KVER="${1:-$(uname -r)}"
rm -rf "/lib/modules/$KVER/updates/latitude9420-camera"
depmod -a "$KVER"
echo "Removed for $KVER. Reboot to go back to the kernel's own modules."
