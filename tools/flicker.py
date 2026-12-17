#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Measure frame-to-frame flicker (temporal noise) of a static scene.

For a sample of pixels, the standard deviation over time of luma (Y) and of
the colour differences (R-G, B-G) is averaged, over the whole image and over
dark areas only. Lower is better. Input: a directory with PPM frames written
by `cam --file="DIR/vf-#.ppm" -s pixelformat=BGR888`.

Usage: python3 -I flicker.py DIR
"""
import glob
import math
import sys

if len(sys.argv) != 2:
    sys.exit(__doc__)
files = sorted(glob.glob(sys.argv[1] + "/vf-*.ppm"))
if len(files) < 2:
    sys.exit("need at least 2 frames (vf-*.ppm) in " + sys.argv[1])
frames = []
for fn in files:
    data = open(fn, "rb").read()
    frames.append(data.split(b"\n", 3)[3])

n = len(frames)
step = 3 * 11  # every 11th pixel
total = {"Y": [0.0, 0], "C": [0.0, 0]}
dark = {"Y": [0.0, 0], "C": [0.0, 0]}


def sd(v):
    m = sum(v) / n
    return math.sqrt(sum((a - m) ** 2 for a in v) / n)


for i in range(0, len(frames[0]) - 2, step):
    ys, cr, cb = [], [], []
    for f in frames:
        r, g, b = f[i], f[i + 1], f[i + 2]
        ys.append((r + 2 * g + b) / 4)
        cr.append(r - g)
        cb.append(b - g)
    sy = sd(ys)
    sc = (sd(cr) + sd(cb)) / 2
    for acc in (total,) + ((dark,) if sum(ys) / n < 50 else ()):
        acc["Y"][0] += sy
        acc["Y"][1] += 1
        acc["C"][0] += sc
        acc["C"][1] += 1


def avg(a):
    return round(a[0] / max(a[1], 1), 2)


print(f"{sys.argv[1].rstrip('/').split('/')[-1]}: {n} frames; "
      f"flicker luma {avg(total['Y'])}, colour {avg(total['C'])}; "
      f"dark areas: luma {avg(dark['Y'])}, colour {avg(dark['C'])} "
      f"({dark['Y'][1]} samples)")
