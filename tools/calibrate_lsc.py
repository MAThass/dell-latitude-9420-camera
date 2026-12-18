#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Measure the lens shading (vignetting) of the OV01A1S from a flat field.

Capture raw frames of an evenly lit, featureless white surface: put a few
sheets of white printer paper flat against the lens and point the laptop
at a bright, even light (a window by day, a ceiling lamp). Then:

  cam -c1 -C20 -s role=raw -F/tmp/flat/raw-#.bin
  python3 -I calibrate_lsc.py /tmp/flat

The raw frames are 1296x816, 16-bit little endian (10 bits used), RGB-IR
pattern GRGB / IGIG / GBGR / IGIG, black level 64. For each channel (G, R,
B, IR) the brightness falloff towards the corners is fitted with
gain(r) = 1 + k2 r^2 + k4 r^4 (r = 1 in the corners). The result is printed
as a LensShading entry for /usr/share/libcamera/ipa/simple/ov01a1s.yaml.

Usage: python3 -I calibrate_lsc.py DIR
"""
import glob
import math
import os
import sys

W, H, BLACK = 1296, 816, 64
BLOCK = 16          # pixels per side of an averaging block
CHANNELS = "GRBI"


def colour(x, y):
    c, r = x & 3, y & 3
    if r & 1:
        return "I" if c % 2 == 0 else "G"
    if c % 2 == 0:
        return "G"
    if r == 0:
        return "R" if c == 1 else "B"
    return "B" if c == 1 else "R"


def solve3(a, b):
    """Solve a 3x3 linear system by Gaussian elimination."""
    m = [row[:] + [v] for row, v in zip(a, b)]
    for i in range(3):
        p = max(range(i, 3), key=lambda r: abs(m[r][i]))
        m[i], m[p] = m[p], m[i]
        if abs(m[i][i]) < 1e-12:
            raise ValueError("singular fit")
        for r in range(3):
            if r != i:
                f = m[r][i] / m[i][i]
                m[r] = [x - f * y for x, y in zip(m[r], m[i])]
    return [m[i][3] / m[i][i] for i in range(3)]


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    files = sorted(glob.glob(os.path.join(sys.argv[1], "*.bin")))
    if not files:
        sys.exit("no .bin frames in " + sys.argv[1])

    size = os.path.getsize(files[0])
    stride = size // H
    if stride < W * 2:
        sys.exit(f"unexpected frame size {size}: need 16-bit samples "
                 f"(stride >= {W * 2}), got stride {stride}")

    bw, bh = W // BLOCK, H // BLOCK
    sums = {c: [0.0] * (bw * bh) for c in CHANNELS}
    counts = {c: [0] * (bw * bh) for c in CHANNELS}
    colours = [[colour(x, y) for x in range(W)] for y in range(4)]
    saturated = 0

    for f in files:
        data = open(f, "rb").read()
        if len(data) != size:
            continue
        for y in range(H):
            row = data[y * stride:y * stride + W * 2]
            cols = colours[y & 3]
            base = (y // BLOCK) * bw
            for x in range(W):
                v = row[2 * x] | (row[2 * x + 1] << 8)
                if v >= 1000:
                    saturated += 1
                i = base + x // BLOCK
                c = cols[x]
                sums[c][i] += v - BLACK
                counts[c][i] += 1

    total = len(files) * W * H
    if saturated > total // 100:
        print(f"warning: {100 * saturated / total:.1f} % of the samples are "
              "saturated, use less light", file=sys.stderr)

    cx, cy = W / 2, H / 2
    rmax2 = cx * cx + cy * cy
    k2s, k4s = [], []
    print(f"# {len(files)} frames")
    for c in CHANNELS:
        # Fit 1/v = a + b r^2 + c r^4, then gain = 1 + (b/a) r^2 + (c/a) r^4
        ata = [[0.0] * 3 for _ in range(3)]
        atb = [0.0] * 3
        centre = []
        used = 0
        for by in range(bh):
            for bx in range(bw):
                i = by * bw + bx
                if not counts[c][i]:
                    continue
                v = sums[c][i] / counts[c][i]
                if v < 20:
                    continue
                dx = (bx + 0.5) * BLOCK - cx
                dy = (by + 0.5) * BLOCK - cy
                r2 = (dx * dx + dy * dy) / rmax2
                if r2 < 0.01:
                    centre.append(v)
                used += 1
                row = [1.0, r2, r2 * r2]
                w = v * v       # weight: relative error of 1/v
                for p in range(3):
                    atb[p] += w * row[p] / v
                    for q in range(3):
                        ata[p][q] += w * row[p] * row[q]
        if used < bw * bh // 2:
            sys.exit(f"{c}: too dark, only {used} of {bw * bh} blocks have "
                     "signal; use more light")
        a, b, cc = solve3(ata, atb)
        k2, k4 = b / a, cc / a
        k2s.append(k2)
        k4s.append(k4)
        level = sum(centre) / len(centre) if centre else 1 / a
        corner = 1 + k2 + k4
        print(f"# {c}: centre {level:6.1f} above black, corner gain {corner:.2f}")
        if level < 80:
            print(f"warning: {c} is dark ({level:.0f} above black), use more "
                  "light for a better fit", file=sys.stderr)

    print("  - LensShading:")
    print("      k2: [ " + ", ".join(f"{v:.4f}" for v in k2s) + " ]")
    print("      k4: [ " + ", ".join(f"{v:.4f}" for v in k4s) + " ]")


if __name__ == "__main__":
    main()
