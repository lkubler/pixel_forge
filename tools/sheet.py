#!/usr/bin/env python3
"""Stack several frames into one image, so they can be compared side by side.

Three rigs used to mean three Godot launches, three windows opening and
closing too fast to see, and three files to open by hand afterwards. The point
of rendering all the rigs is to LOOK at them together; this is the bit that
makes that possible.

  python3 tools/sheet.py --out /tmp/sheet.png --zoom 2 a.png b.png c.png
"""

import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import png

GAP = 6
BG = (24, 26, 30, 255)


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("frames", nargs="+")
    ap.add_argument("--out", required=True)
    ap.add_argument("--zoom", type=int, default=1)
    ap.add_argument("--columns", type=int, default=1)
    args = ap.parse_args()

    imgs = [png.read(f) for f in args.frames]
    z = args.zoom
    cols = max(1, args.columns)
    rows = (len(imgs) + cols - 1) // cols

    col_w = [0] * cols
    row_h = [0] * rows
    for i, im in enumerate(imgs):
        c, r = i % cols, i // cols
        col_w[c] = max(col_w[c], im.w * z)
        row_h[r] = max(row_h[r], im.h * z)

    W = sum(col_w) + GAP * (cols + 1)
    H = sum(row_h) + GAP * (rows + 1)
    sheet = png.Image(W, H)
    for i in range(0, len(sheet.px), 4):
        sheet.px[i:i + 4] = bytes(BG)

    for i, im in enumerate(imgs):
        c, r = i % cols, i // cols
        ox = GAP + sum(col_w[:c]) + GAP * c
        oy = GAP + sum(row_h[:r]) + GAP * r
        for y in range(im.h):
            for x in range(im.w):
                p = im.get(x, y)
                for dy in range(z):
                    for dx in range(z):
                        sheet.set(ox + x * z + dx, oy + y * z + dy, p)

    png.write(args.out, sheet)
    print("%s  %dx%d  (%s)" % (args.out, sheet.w, sheet.h,
                               ", ".join(os.path.basename(f) for f in args.frames)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
