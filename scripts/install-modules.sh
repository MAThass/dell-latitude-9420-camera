#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Install the modules built by build-modules.sh into
# /lib/modules/<kernel>/updates/latitude9420-camera/. Modules in updates/
# take precedence over the ones shipped with the kernel. Reboot afterwards.
#
# Secure Boot: unsigned modules do not load when Secure Boot is enabled.
# Set SIGN_KEY and SIGN_CERT to a private key and DER certificate enrolled
# with mokutil, and the modules are signed before installation:
#   sudo SIGN_KEY=/path/key.priv SIGN_CERT=/path/cert.der bash install-modules.sh
# If an akmods key exists (/etc/pki/akmods), it is used automatically.
#
# Undo: sudo bash uninstall-modules.sh
set -eu

REPO="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
OUT="$REPO/build/kernel"
MODULES="ipu-bridge/ipu-bridge.ko mei-vsc-hw/mei-vsc-hw.ko ov01a10/ov01a10.ko"

die() { echo "ERROR: $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "run with sudo"
if command -v dkms >/dev/null && [ -n "$(dkms status -m latitude9420-camera 2>/dev/null)" ]; then
	die "the modules are installed with DKMS already; remove that first: sudo bash scripts/uninstall-dkms.sh"
fi
[ -f "$OUT/KERNEL_VERSION" ] || die "nothing built yet, run scripts/build-modules.sh first (without sudo)"
KVER="$(cat "$OUT/KERNEL_VERSION")"
[ -d "/lib/modules/$KVER" ] || die "kernel $KVER is not installed"
DST="/lib/modules/$KVER/updates/latitude9420-camera"

for m in $MODULES; do
	f="$OUT/$m"
	[ -f "$f" ] || die "missing $f, run scripts/build-modules.sh again"
	[ "$(modinfo -F vermagic "$f" | cut -d' ' -f1)" = "$KVER" ] ||
		die "$f was not built for $KVER"
done

# Decide about signing
SB=disabled
if command -v mokutil >/dev/null && mokutil --sb-state 2>/dev/null | grep -q 'SecureBoot enabled'; then
	SB=enabled
fi
if [ -z "${SIGN_KEY:-}" ] && [ -f /etc/pki/akmods/private/private_key.priv ] &&
   [ -f /etc/pki/akmods/certs/public_key.der ]; then
	SIGN_KEY=/etc/pki/akmods/private/private_key.priv
	SIGN_CERT=/etc/pki/akmods/certs/public_key.der
fi
SIGN_FILE="/usr/src/kernels/$KVER/scripts/sign-file"
if [ -n "${SIGN_KEY:-}" ]; then
	[ -f "$SIGN_KEY" ] && [ -f "${SIGN_CERT:-}" ] || die "SIGN_KEY and SIGN_CERT must both point to existing files"
	[ -x "$SIGN_FILE" ] || die "$SIGN_FILE not found (kernel-devel-$KVER)"
elif [ "$SB" = enabled ]; then
	die "Secure Boot is enabled, so unsigned modules will not load.
Create and enroll a key (see README, 'Secure Boot'), then run again with
SIGN_KEY=... SIGN_CERT=..."
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
for m in $MODULES; do
	cp "$OUT/$m" "$TMP/"
	if [ -n "${SIGN_KEY:-}" ]; then
		"$SIGN_FILE" sha256 "$SIGN_KEY" "$SIGN_CERT" "$TMP/$(basename "$m")"
		echo "signed $(basename "$m")"
	fi
done

mkdir -p "$DST"
install -m 644 -o root -g root "$TMP"/*.ko "$DST/"
depmod -a "$KVER"

echo "Installed in $DST:"
ls -l "$DST"
if [ "$KVER" = "$(uname -r)" ]; then
	echo "Modules modprobe will use:"
	for m in ipu_bridge mei_vsc_hw ov01a10; do echo "  $m -> $(modinfo -n "$m")"; done
fi
if command -v lsinitrd >/dev/null &&
   lsinitrd "/boot/initramfs-$KVER.img" 2>/dev/null | grep -qE 'ipu-bridge|mei-vsc-hw|ov01a10'; then
	echo "NOTE: the initramfs contains one of these modules, rebuild it: sudo dracut -f --kver $KVER"
fi
echo "Done. Reboot, then run: bash $REPO/scripts/check-camera.sh"
