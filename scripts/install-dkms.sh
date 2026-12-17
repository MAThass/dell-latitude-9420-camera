#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Install the camera kernel modules with DKMS, so they are rebuilt
# automatically for every new kernel. Replaces an install done with
# install-modules.sh. Reboot afterwards.
#
# Needs: dkms, and kernel-devel for the running kernel
#   Fedora:        sudo dnf install dkms kernel-devel-$(uname -r)
#   Debian/Ubuntu: sudo apt install dkms linux-headers-$(uname -r)
#
# Secure Boot: DKMS signs the modules with its own key
# (/var/lib/dkms/mok.pub). This script tells you how to enroll it if needed.
#
# Undo: sudo bash uninstall-dkms.sh
set -eu

REPO="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
NAME="latitude9420-camera"
VER="$(sed -n 's/^PACKAGE_VERSION="\(.*\)"/\1/p' "$REPO/kernel/dkms.conf")"
SRC="/usr/src/$NAME-$VER"
KVER="$(uname -r)"
DEPMOD_CONF="/etc/depmod.d/$NAME.conf"

die() { echo "ERROR: $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "run with sudo"
command -v dkms >/dev/null || die "dkms not found. Fedora: sudo dnf install dkms"
[ -n "$VER" ] || die "cannot read PACKAGE_VERSION from kernel/dkms.conf"
[ -d "/lib/modules/$KVER/build" ] || [ -d "/usr/src/kernels/$KVER" ] ||
	die "kernel headers for $KVER missing. Fedora: sudo dnf install kernel-devel-$KVER"

# Remove earlier DKMS versions of this package
for old in $(dkms status -m "$NAME" 2>/dev/null | sed -En "s#^$NAME[/,] ?([^,: ]+).*#\1#p" | sort -u); do
	echo "Removing $NAME/$old"
	dkms remove -m "$NAME" -v "$old" --all || true
	rm -rf "/usr/src/$NAME-$old"
done

# Source tree for DKMS: dkms.conf, Kbuild and the three module folders
rm -rf "$SRC"
mkdir -p "$SRC"
cp "$REPO/kernel/dkms.conf" "$REPO/kernel/Kbuild" "$SRC/"
cp -r "$REPO/kernel/ipu-bridge" "$REPO/kernel/mei-vsc-hw" "$REPO/kernel/ov01a10" "$SRC/"
find "$SRC" \( -name '*.o' -o -name '*.ko' -o -name '*.mod*' -o -name '.*.cmd' \
	-o -name 'Module.symvers' -o -name 'modules.order' \) -delete

# A manual install (install-modules.sh) must go first: DKMS saves every
# module of the same name it finds and restores them all on "dkms remove"
for d in /lib/modules/*/updates/latitude9420-camera; do
	[ -d "$d" ] || continue
	echo "Removing the manual install $d"
	rm -rf "$d"
	depmod -a "$(basename "$(dirname "$(dirname "$d")")")"
done

dkms add -m "$NAME" -v "$VER"
dkms build -m "$NAME" -v "$VER" -k "$KVER"
dkms install -m "$NAME" -v "$VER" -k "$KVER" --force

# Make sure modprobe prefers these modules over the kernel's own ones,
# wherever this DKMS version installs them (updates/dkms or extra)
ko="$(find "/lib/modules/$KVER" -path "*/kernel/*" -prune -o -name 'ov01a10.ko*' -print | head -1)"
[ -n "$ko" ] || die "dkms install did not produce ov01a10.ko"
subdir="$(dirname "${ko#/lib/modules/$KVER/}")"
{
	echo "# Written by $NAME install-dkms.sh: prefer the patched camera modules"
	for m in ipu_bridge mei_vsc_hw ov01a10; do echo "override $m * $subdir"; done
} > "$DEPMOD_CONF"
depmod -a "$KVER"

echo
echo "Modules modprobe will use:"
for m in ipu_bridge mei_vsc_hw ov01a10; do echo "  $m -> $(modinfo -n "$m")"; done

if command -v mokutil >/dev/null && mokutil --sb-state 2>/dev/null | grep -q 'SecureBoot enabled'; then
	if [ -f /var/lib/dkms/mok.pub ] && ! mokutil --test-key /var/lib/dkms/mok.pub 2>/dev/null | grep -q 'is already enrolled'; then
		echo
		echo "Secure Boot is enabled and the DKMS signing key is not enrolled yet:"
		echo "    sudo mokutil --import /var/lib/dkms/mok.pub"
		echo "then reboot and confirm the key in the blue MOK manager."
	fi
fi
echo
echo "Done. DKMS rebuilds the modules for every new kernel."
echo "Reboot, then run: bash $REPO/scripts/check-camera.sh"
