#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Build the three patched kernel modules for the running kernel (or the kernel
# version given as the first argument). Run as a normal user, no root needed.
#
#   ipu-bridge.ko  - adds the IVSC to the camera graph (DMI quirk: the
#                    Latitude 9420 ACPI tables do not declare it)
#   mei-vsc-hw.ko  - Tiger Lake GPIO layout for the IVSC (vsc-tp)
#   ov01a10.ko     - OV01A1S (OVTI01AS) sensor support, waits for IVSC power
#
# Needs: kernel-devel for the target kernel, gcc, make.
# Output: build/kernel/<module>/*.ko
# KDIR=/path/to/kernel/build overrides the kernel build directory.
set -eu

REPO="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
KVER="${1:-$(uname -r)}"
KDIR="${KDIR:-/lib/modules/$KVER/build}"
# kernel-devel alone (e.g. in a container) has no /lib/modules/.../build link
[ -d "$KDIR" ] || KDIR="/usr/src/kernels/$KVER"
OUT="$REPO/build/kernel"

die() { echo "ERROR: $*" >&2; exit 1; }

# Root is allowed only in CI containers
[ "$(id -u)" -ne 0 ] || [ -n "${CI:-}" ] || die "run as a normal user, not root"
[ -d "$KDIR" ] || die "kernel headers for $KVER not found. Install them with:
    sudo dnf install kernel-devel-$KVER"
command -v make >/dev/null || die "make not found: sudo dnf install make gcc"

case "$KVER" in
7.3.*) ;;
*) echo "WARNING: the module sources come from Linux 7.3.9; kernel $KVER may need changes." ;;
esac

model="$(cat /sys/class/dmi/id/product_name 2>/dev/null || true)"
if [ "$model" != "Latitude 9420" ]; then
	echo "WARNING: this machine is '$model', the IVSC quirk only matches 'Latitude 9420'."
fi

rm -rf "$OUT"
mkdir -p "$OUT"
for m in ipu-bridge mei-vsc-hw ov01a10; do
	echo "=== Building $m for $KVER"
	cp -r "$REPO/kernel/$m" "$OUT/$m"
	make -C "$KDIR" M="$OUT/$m" modules
done
echo "$KVER" > "$OUT/KERNEL_VERSION"

echo
echo "Built modules:"
ls -l "$OUT"/*/*.ko
echo
echo "Next: sudo bash $REPO/scripts/install-modules.sh"
