#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Generate the debayerRgbIr10_* row functions of debayer_cpu.cpp (OV01A1S).

Luma comes from the G pixels at full resolution; the colour differences
(R-G, B-G) and the IR estimate come from averages over a 6x5 window around
each group of 4 output pixels. The 4x4 RGB-IR pattern is:

    G R G B
    I G I G
    G B G R
    I G I G

Usage: python3 gen_rgbir_debayer.py > rows.inc, then paste the output over
the debayerRgbIr10_* functions in src/libcamera/software_isp/debayer_cpu.cpp.
"""
P = ["GRGB", "IGIG", "GBGR", "IGIG"]
LINES = {-2: "p2", -1: "p1", 0: "c", 1: "n1", 2: "n2"}
NAMES = ["GRGB", "IGIG1", "GBGR", "IGIG3"]

def ref(d, j):
    return f"{LINES[d]}[x0 + {j}]" if j >= 0 else f"{LINES[d]}[x0 - {-j}]"

def gen(k):
    samples = {"R": [], "B": [], "I": [], "G": []}
    for d in range(-2, 3):
        for j in range(-1, 5):
            col = P[(k + d) % 4][j % 4]
            if col == "G":
                if -1 <= d <= 1 and 0 <= j <= 3:
                    samples["G"].append(ref(d, j))
            else:
                samples[col].append(ref(d, j))
    out = []
    out.append("template<bool addAlphaByte, bool ccmEnabled>")
    out.append(f"void DebayerCpu::debayerRgbIr10_{NAMES[k]}(uint8_t *dst, const uint8_t *src[])")
    out.append("{")
    out.append("\tRGBIR_DECLARE_SRC_POINTERS")
    out.append("\tRGBIR_TNR_ROW")
    out.append("")
    out.append("\tfor (int x = 0; x < (int)window_.width;) {")
    out.append("\t\tconst int x0 = x;")
    for c in "RBIG":
        s = samples[c]
        out.append(f"\t\tconst int {c.lower()}a = ({' + '.join(s)}) / {len(s)};")
    out.append("\t\tRGBIR_GROUP_CHROMA")
    for j in range(4):
        if P[k][j] == "G":
            g = ref(0, j)
        else:
            g = f"({ref(0, j - 1)} + {ref(0, j + 1)} + {ref(-1, j)} + {ref(1, j)}) / 4"
        out.append(f"\t\tRGBIR_STORE_G({g})")
    out.append("\t}")
    out.append("\tif (tnrMoving)")
    out.append("\t\ttnrMovingGroups_ += tnrMoving;")
    out.append("}")
    counts = {c: len(v) for c, v in samples.items()}
    return "\n".join(out), counts

if __name__ == "__main__":
    for k in range(4):
        code, counts = gen(k)
        print(f"/* row {k} ({P[k]}): samples {counts} */")
        print(code)
        print()
