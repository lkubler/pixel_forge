#!/usr/bin/env python3
"""Draw the repo's one authored texture: a sign.

Everything else in this pipeline is procedural, projected from world space and
locked to the texel grid, which is why nothing has UVs. The handover has always
named one exception -- "an image-based path will be needed eventually for
specific motifs, a sign, a face" -- and this is that motif, so the path has
something to exercise it.

Drawn rather than committed as a binary blob, for the same reason the palettes
and the addon's defaults are generated: a picture nobody can regenerate is a
picture nobody can change. Colours are taken from the palette on purpose, so
the quantizer has nothing to do and any off-palette pixel in a frame carrying
this sign came from somewhere else.

  python3 tools/make_atlas.py
"""

import argparse
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import png

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# 32x32, so one sign is exactly one authoring tile at pixels_per_unit 32 and a
# quad one unit across draws it one texel per pixel -- the same lock everything
# else here gets for free from the triplanar projection.
SIZE = 32

# A 7x7 arrow, which is about as much as reads at this size. 1 is the glyph
# colour, 0 the plate behind it.
ARROW = [
    "...X...",
    "..XXX..",
    ".XXXXX.",
    "XXXXXXX",
    "..XXX..",
    "..XXX..",
    "..XXX..",
]


def hexrgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--palette", default=os.path.join(ROOT, "look", "palettes", "stylized.json"))
    ap.add_argument("--out", default=os.path.join(ROOT, "look", "textures", "sign.png"))
    args = ap.parse_args()

    with open(args.palette) as f:
        pal = json.load(f)
    cols = pal["colors"]
    ramps = {r["name"]: r for r in pal.get("ramps", [])}

    # Taken from named ramps rather than by index: an index is a number that
    # silently means something else the next time the palette is rebuilt.
    def entry(ramp, step):
        r = ramps[ramp]
        return hexrgb(cols[r["start"] + min(step, r["count"] - 1)])

    plate = entry("wood", 2)
    edge = entry("wood", 0)
    glyph = entry("accent", 1)
    rivet = entry("neutral", 3)

    img = png.Image(SIZE, SIZE)
    for y in range(SIZE):
        for x in range(SIZE):
            on_border = x < 2 or y < 2 or x >= SIZE - 2 or y >= SIZE - 2
            img.set(x, y, (edge if on_border else plate) + (255,))

    # A rivet in each corner of the plate.
    for cx, cy in [(4, 4), (SIZE - 5, 4), (4, SIZE - 5), (SIZE - 5, SIZE - 5)]:
        img.set(cx, cy, rivet + (255,))

    ox = (SIZE - len(ARROW[0])) // 2
    oy = (SIZE - len(ARROW)) // 2
    for j, row in enumerate(ARROW):
        for i, ch in enumerate(row):
            if ch == "X":
                img.set(ox + i, oy + j, glyph + (255,))

    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    png.write(args.out, img)
    print("wrote %s  %dx%d, %d colours, all from the palette"
          % (os.path.relpath(args.out, ROOT), SIZE, SIZE,
             len({tuple(img.px[i:i + 3]) for i in range(0, len(img.px), 4)})))
    return 0


if __name__ == "__main__":
    sys.exit(main())
