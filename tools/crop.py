#!/usr/bin/env python3
"""Cut a region out of a frame and blow it up, so a detail can be looked at.

At 320x180 a one-pixel outline is one pixel, and the honest answer to "is the
outline there" is not available by squinting at the whole frame. Nearest
neighbour only -- a zoom that interpolates would invent exactly the softness
being looked for.

  python3 tools/crop.py --in /tmp/a.png --out /tmp/z.png --x 160 --y 70 --w 90 --h 60 --zoom 5
"""

import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import png


def crop(img, x, y, w, h, zoom):
    x = max(0, min(img.w - 1, x))
    y = max(0, min(img.h - 1, y))
    w = min(w, img.w - x)
    h = min(h, img.h - y)
    out = png.Image(w * zoom, h * zoom)
    for sy in range(h):
        for sx in range(w):
            c = img.get(x + sx, y + sy)
            for dy in range(zoom):
                for dx in range(zoom):
                    out.set(sx * zoom + dx, sy * zoom + dy, c)
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--in", dest="src", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--x", type=int, default=0)
    ap.add_argument("--y", type=int, default=0)
    ap.add_argument("--w", type=int, default=64)
    ap.add_argument("--h", type=int, default=64)
    ap.add_argument("--zoom", type=int, default=4)
    args = ap.parse_args()
    out = crop(png.read(args.src), args.x, args.y, args.w, args.h, args.zoom)
    png.write(args.out, out)
    print("%s  %dx%d" % (args.out, out.w, out.h))
    return 0


if __name__ == "__main__":
    sys.exit(main())
