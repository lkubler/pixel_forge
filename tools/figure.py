#!/usr/bin/env python3
"""How big is the thing in the picture, in pixels?

A character has to be judged at the size it is drawn, and "roughly 30 pixels
tall" is the number the handover asks about -- so it is worth measuring rather
than estimating off a magnified contact sheet, where everything looks legible.

Background is sampled from the top-left corner, which is sky in every rig here.

  python3 tools/figure.py /tmp/pf_pose_0.png
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import png


def measure(path):
    im = png.read(path)
    bg = im.get(2, 2)[:3]
    rows = [y for y in range(im.h)
            if any(im.get(x, y)[:3] != bg for x in range(im.w))]
    cols = [x for x in range(im.w)
            if any(im.get(x, y)[:3] != bg for y in range(im.h))]
    if not rows:
        print("%-28s frame %dx%d   nothing but background" % (os.path.basename(path), im.w, im.h))
        return
    print("%-28s frame %3dx%-3d  subject %2d x %2d px"
          % (os.path.basename(path), im.w, im.h,
             max(cols) - min(cols) + 1, max(rows) - min(rows) + 1))


if __name__ == "__main__":
    for p in sys.argv[1:]:
        measure(p)
