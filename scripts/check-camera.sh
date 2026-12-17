#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Check that the camera stack is set up and, with --capture, grab 30 frames.
# Run as a normal user. The output contains no serial numbers or other
# personal data, so it can be pasted into a bug report.
set -u

ok() { echo "  [ok]   $*"; }
bad() { echo "  [FAIL] $*"; }
info() { echo "  [info] $*"; }

echo "== System"
info "model: $(cat /sys/class/dmi/id/sys_vendor 2>/dev/null) $(cat /sys/class/dmi/id/product_name 2>/dev/null)"
info "kernel: $(uname -r)"
if command -v mokutil >/dev/null; then info "$(mokutil --sb-state 2>/dev/null | head -1)"; fi

echo "== Kernel modules"
for m in ipu_bridge mei_vsc_hw ov01a10; do
	p="$(modinfo -n "$m" 2>/dev/null)"
	case "$p" in
	*/updates/latitude9420-camera/*) ok "$m: patched, manual install ($p)" ;;
	*/updates/dkms/* | */extra/*) ok "$m: patched, DKMS ($p)" ;;
	"") bad "$m: not found" ;;
	*) bad "$m: kernel's own module is used ($p) - run scripts/install-dkms.sh" ;;
	esac
done

echo "== Boot log (this boot)"
LOG="$(journalctl -k -b --no-pager 2>/dev/null || dmesg 2>/dev/null)"
if [ -z "$LOG" ]; then
	info "cannot read the kernel log (try with sudo)"
else
	echo "$LOG" | grep -q 'routed through IVSC' && ok "sensor routed through the IVSC" || bad "no 'routed through IVSC' message (ipu-bridge quirk did not apply)"
	echo "$LOG" | grep -q 'trying Tiger Lake layout' && ok "IVSC GPIO layout fixed (vsc-tp)" || info "no Tiger Lake GPIO fallback message"
	answered="$(echo "$LOG" | grep -o 'sensor answered after [0-9]* ms' | tail -1)"
	[ -n "$answered" ] && ok "OV01A1S $answered" || bad "sensor did not answer (look for ov01a10 errors below)"
	# Before the IVSC powers the sensor, reading its ID fails (-5): normal
	retries="$(echo "$LOG" | grep -c 'Error reading reg 0x300a')"
	[ -z "$answered" ] || [ "$retries" -eq 0 ] ||
		info "$retries sensor ID reads failed while waiting for IVSC power (normal)"
	# Messages that are expected at boot (drivers wait for each other) or
	# when a stream stops
	expected='Error reading reg 0x300a|deferred probe pending|Transfer FIFO overflow|Inter-frame (long|short) packet discarded|module verification failed'
	echo "$LOG" | grep -E 'ov01a10|vsc-tp|intel_vsc|ivsc|ipu6' | grep -iE 'error|fail|time out|timeout' |
		grep -vE "$expected" | sed -E 's/^.*kernel: /  [log]  /' | tail -5
fi

echo "== libcamera"
info "$(rpm -q libcamera libcamera-ipa 2>/dev/null | tr '\n' ' ')"
if rpm -q --qf '%{RELEASE}' libcamera 2>/dev/null | grep -qE 'ov01a1s|rgbir'; then
	ok "patched libcamera installed"
else
	bad "Fedora's libcamera is installed - colours will be wrong (run scripts/install-libcamera-rpm.sh)"
fi
if command -v cam >/dev/null; then
	cams="$(cam -l 2>/dev/null | grep -E '^[0-9]+:')"
	[ -n "$cams" ] && ok "cameras: $cams" || bad "libcamera finds no camera"
else
	info "cam not installed (sudo dnf install libcamera-tools) - skipping camera tests"
	exit 0
fi

if [ "${1:-}" = "--capture" ]; then
	echo "== Capture test (30 frames, nothing is saved)"
	out="$(LIBCAMERA_LOG_LEVELS='*:ERROR' timeout -s INT 30 cam -c1 -C30 -s role=viewfinder,pixelformat=XRGB8888 2>&1)"
	n="$(echo "$out" | grep -c 'seq:')"
	fps="$(echo "$out" | grep -o '([0-9.]* fps)' | sort | uniq -c | sort -rn | head -1)"
	[ "$n" -ge 30 ] && ok "$n frames, most common rate: $fps" || bad "only $n frames captured; close other camera apps and try again"
else
	info "run with --capture to grab 30 test frames"
fi
