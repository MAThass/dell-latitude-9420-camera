#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Offline colour preview of a raw OV01A1S frame (RGB-IR 4x4 pattern).

Pattern (measured on a Latitude 9420, crop 8,8, no flip):
    G R G B
    I G I G
    G B G R
    I G I G
Frame: 16 bit LE words holding 10 bit data, stride 2624 bytes
(from: cam -c1 -C1 -s role=raw --file=frame.bin).

Usage: rgbir2png.py frame.bin out.png [--ir 0.28,0.32,0.24] [--width 1280]
The output has half the resolution (one RGB pixel per 2x2 block).
Python standard library only.
"""
import argparse
import array
import struct
import sys
import zlib

BLACK = 64

p = argparse.ArgumentParser()
p.add_argument("src")
p.add_argument("dst")
p.add_argument("--ir", type=str, default="0.28,0.32,0.24", help="IR subtraction coefficient: one value or R,G,B")
p.add_argument("--width", type=int, default=1280)
p.add_argument("--height", type=int, default=800)
p.add_argument("--stride", type=int, default=2624)
p.add_argument("--target", type=float, default=0.18, help="target median brightness (0-1)")
a = p.parse_args()

IRK = [float(t) for t in a.ir.split(",")] * (3 if "," not in a.ir else 1)
W, H, S = a.width, a.height, a.stride // 2
px = array.array("H")
px.frombytes(open(a.src, "rb").read()[: a.stride * H])
if sys.byteorder != "little":
    px.byteswap()


def v(x, y):
    x = min(max(x, 0), W - 1)
    y = min(max(y, 0), H - 1)
    return max(0, (px[y * S + x] & 0x3FF) - BLACK)


# colour of the pixel at (x%4, y%4)
CFA = ["GRGB", "IGIG", "GBGR", "IGIG"]

out_w, out_h = W // 2, H // 2
rgb = [[0.0, 0.0, 0.0] for _ in range(out_w * out_h)]
for oy in range(out_h):
    for ox in range(out_w):
        x0, y0 = ox * 2, oy * 2
        acc = {"R": [0, 0], "G": [0, 0], "B": [0, 0], "I": [0, 0]}
        # 4x4 window around the 2x2 cell: contains every colour at least once
        for dy in range(-1, 3):
            for dx in range(-1, 3):
                x, y = x0 + dx, y0 + dy
                c = CFA[y % 4][x % 4]
                acc[c][0] += v(x, y)
                acc[c][1] += 1
        m = {k: (s / n if n else 0.0) for k, (s, n) in acc.items()}
        if max(m["R"], m["G"], m["B"]) >= 1023 - BLACK - 40:
            # saturated: subtracting IR would leave a black hole, keep it white
            rgb[oy * out_w + ox] = None
            continue
        r = max(0.0, m["R"] - IRK[0] * m["I"])
        g = max(0.0, m["G"] - IRK[1] * m["I"])
        b = max(0.0, m["B"] - IRK[2] * m["I"])
        rgb[oy * out_w + ox] = [r, g, b]

SAT = [x for x in range(len(rgb)) if rgb[x] is None]
for i in SAT:
    rgb[i] = [0.0, 0.0, 0.0]

# white balance: grey world
n = len(rgb)
avg = [sum(c[i] for c in rgb) / n for i in range(3)]
wb = [avg[1] / avg[i] if avg[i] > 0 else 1.0 for i in range(3)]
# gain to the target brightness
lum = sorted(0.25 * c[0] * wb[0] + 0.5 * c[1] + 0.25 * c[2] * wb[2] for c in rgb)
med = lum[n // 2] or 1.0
gain = a.target * 959.0 / med
for i in SAT:
    rgb[i] = [1e9, 1e9, 1e9]  # white after gain and clipping
print(f"saturated pixels: {len(SAT)}")
print(f"IR coef={a.ir} mean R/G/B/(after IR)={avg[0]:.1f}/{avg[1]:.1f}/{avg[2]:.1f} "
      f"WB gains={wb[0]:.2f}/1/{wb[2]:.2f} digital gain={gain:.1f}x")


def enc(x):
    x = min(1.0, max(0.0, x / 959.0))
    return int(255 * (x ** (1 / 2.2)) + 0.5)


rows = []
for oy in range(out_h):
    row = bytearray()
    for ox in range(out_w):
        r, g, b = rgb[oy * out_w + ox]
        row += bytes((enc(r * wb[0] * gain), enc(g * gain), enc(b * wb[2] * gain)))
    rows.append(bytes(row))


def chunk(t, d):
    return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)


raw = b"".join(b"\x00" + r for r in rows)
open(a.dst, "wb").write(
    b"\x89PNG\r\n\x1a\n"
    + chunk(b"IHDR", struct.pack(">IIBBBBB", out_w, out_h, 8, 2, 0, 0, 0))
    + chunk(b"IDAT", zlib.compress(raw, 6))
    + chunk(b"IEND", b"")
)
print(f"wrote {a.dst} ({out_w}x{out_h})")
