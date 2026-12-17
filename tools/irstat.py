#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""IR statistics of a raw OV01A1S frame (RGB-IR 4x4, 10 bit in 16 bit words).

Prints, for blocks with noticeable IR, the percentiles of colour/IR ratios.
The lowest percentiles are an upper bound for the IR leakage of the colour
pixels, used to choose LIBCAMERA_SOFTISP_IR_COEF.

Usage: python3 -I irstat.py frame.bin WIDTH HEIGHT [STRIDE_BYTES]
       (raw frames from: cam -c1 -C1 -s role=raw --file=frame.bin)
"""
import array
import sys

if len(sys.argv) not in (4, 5):
    sys.exit(__doc__)
fn, W, H = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
stride = int(sys.argv[4]) if len(sys.argv) == 5 else 2624
S = stride // 2
BLACK = 64

px = array.array("H")
px.frombytes(open(fn, "rb").read()[: stride * H])
if sys.byteorder != "little":
    px.byteswap()


def v(x, y):
    return (px[y * S + x] & 1023) - BLACK


blocks = []
for y in range(8, H - 8, 4):
    for x in range(8, W - 8, 4):
        g = (v(x, y) + v(x + 2, y) + v(x + 1, y + 1) + v(x + 3, y + 1)) / 4
        r = (v(x + 1, y) + v(x + 3, y + 2)) / 2
        b = (v(x + 3, y) + v(x + 1, y + 2)) / 2
        i = (v(x, y + 1) + v(x + 2, y + 1) + v(x, y + 3) + v(x + 2, y + 3)) / 4
        if max(r, g, b, i) < 900:  # skip saturated blocks
            blocks.append((r, g, b, i))
sel = [t for t in blocks if t[3] > 60]
print(fn.split("/")[-1], "blocks", len(blocks), "with IR > 60:", len(sel))
if sel:
    for k, c in enumerate("RGB"):
        rat = sorted(t[k] / t[3] for t in sel)

        def q(p):
            return round(rat[int(len(rat) * p)], 3)

        print(f"  {c}/IR  p1 {q(.01)}  p5 {q(.05)}  p25 {q(.25)}  median {q(.5)}")
if blocks:
    m = [sum(t[k] for t in blocks) / len(blocks) for k in range(4)]
    print("  mean above black R G B I:", [round(x, 1) for x in m])
