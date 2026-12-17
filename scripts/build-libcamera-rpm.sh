#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Rebuild Fedora's libcamera package with the OV01A1S RGB-IR patch
# (libcamera/0001-ov01a1s-rgbir-softisp.patch). Run as a normal user.
#
# Usage: bash build-libcamera-rpm.sh [libcamera-*.src.rpm]
#   Without an argument the source package of the installed libcamera
#   version is downloaded with "dnf download --source".
#
# Needs once:  sudo dnf install rpm-build dnf-plugins-core
#              sudo dnf builddep libcamera
# Output: build/rpmbuild/RPMS/x86_64/*.rpm (release tagged ".ov01a1s")
set -eu

REPO="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
TOP="$REPO/build/rpmbuild"
PATCH="$REPO/libcamera/0001-ov01a1s-rgbir-softisp.patch"
PATCH_NAME="9001-ov01a1s-rgbir-softisp.patch"
TESTED_VERSION="0.7.2"

die() { echo "ERROR: $*" >&2; exit 1; }

# Root is allowed only in CI containers
[ "$(id -u)" -ne 0 ] || [ -n "${CI:-}" ] || die "run as a normal user, not root"
command -v rpmbuild >/dev/null || die "rpmbuild not found. Install the build tools with:
    sudo dnf install rpm-build dnf-plugins-core
    sudo dnf builddep libcamera"

rm -rf "$TOP"
mkdir -p "$TOP/SRPMS"

SRPM="${1:-}"
if [ -z "$SRPM" ]; then
	ver="$(rpm -q --qf '%{VERSION}-%{RELEASE}' libcamera 2>/dev/null)" ||
		die "libcamera is not installed; pass a libcamera .src.rpm as argument"
	# a previous build of this project: fetch the matching Fedora release
	ver="${ver%%.ov01a1s*}"
	ver="${ver%%.rgbir*}"
	case "$ver" in *.fc*) ;; *) ver="$ver$(rpm -E %{?dist})" ;; esac
	echo "Downloading the source package libcamera-$ver"
	(cd "$TOP/SRPMS" && dnf download --source "libcamera-$ver") ||
		die "download failed; pass a libcamera .src.rpm as argument"
	SRPM="$(ls "$TOP"/SRPMS/libcamera-*.src.rpm | head -1)"
fi
[ -f "$SRPM" ] || die "$SRPM not found"

srpm_version="$(rpm -qp --qf '%{VERSION}' "$SRPM" 2>/dev/null)"
if [ "$srpm_version" != "$TESTED_VERSION" ]; then
	echo "WARNING: the patch was made for libcamera $TESTED_VERSION, this is $srpm_version."
	echo "         If it does not apply, rebase it (see README)."
fi

rpm -i --define "_topdir $TOP" "$SRPM"
SPEC="$TOP/SPECS/libcamera.spec"
cp "$PATCH" "$TOP/SOURCES/$PATCH_NAME"

# Add the patch, tag the release and add a changelog entry
python3 -I - "$SPEC" "$PATCH_NAME" <<'PY'
import re
import sys
import time

spec_path, patch = sys.argv[1], sys.argv[2]
spec = open(spec_path).read()
lines = spec.split("\n")
last = max((i for i, l in enumerate(lines) if re.match(r"Patch\d*:", l)), default=None)
if last is None:
    last = max(i for i, l in enumerate(lines) if re.match(r"Source\d*:", l))
lines.insert(last + 1, f"Patch9001: {patch}")
spec = "\n".join(lines)
spec, n = re.subn(r"^(Release:\s*)(\S+?)(%\{\?dist\})", r"\1\2.ov01a1s\3", spec, count=1, flags=re.M)
if n != 1:
    sys.exit("cannot find the Release: line")
if "%autosetup" not in spec:
    sys.exit("the spec does not use %autosetup; apply the patch by hand")
m = re.search(r"^Release:\s*(\S+?)%\{\?dist\}", spec, flags=re.M)
version = re.search(r"^Version:\s*(\S+)", spec, flags=re.M).group(1)
entry = (f"* {time.strftime('%a %b %d %Y')} Local build - {version}-{m.group(1)}\n"
         "- OV01A1S (Dell Latitude 9420) RGB-IR support in the software ISP (GPU and CPU)\n\n")
spec = spec.replace("%changelog\n", "%changelog\n" + entry, 1)
open(spec_path, "w").write(spec)
PY

echo "=== Building (this takes a few minutes)"
rpmbuild -bb --define "_topdir $TOP" "$SPEC"

echo
echo "Built packages:"
cd "$TOP/RPMS/x86_64"
sha256sum ./*.ov01a1s.*.rpm
echo
echo "Next: sudo bash $REPO/scripts/install-libcamera-rpm.sh"
