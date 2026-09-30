#!/usr/bin/env python3
"""Read drawings, report the colours in them, and cut them down to a palette.

Two jobs, and the first one matters more than it sounds. `--report` over an
existing folder of art answers "how many colours is this look actually made
of", which is the question you have to answer before you can write a look file
at all. Hand-drawn art is usually carrying far more colours than its author
thinks -- most of them anti-aliasing nobody asked for.

  python3 tools/palette.py --report  ../greenhouse_idle/sprites
  python3 tools/palette.py --reduce 32 --out look/palettes/greenhouse.json \
      ../greenhouse_idle/sprites

Median cut runs in Oklab, so a box is split along the axis the eye sees as
widest, and each entry is the perceptual centre of its box rather than the
arithmetic mean of some RGB cloud.
"""

import argparse
import glob
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import png
from color import srgb_to_oklab, oklab_to_srgb, luma


def collect(paths, alpha_min=8):
    """Count every opaque colour across every PNG under `paths`."""
    counts = {}
    files = []
    for p in paths:
        if os.path.isdir(p):
            files += sorted(glob.glob(os.path.join(p, "**", "*.png"), recursive=True))
        else:
            files.append(p)
    for f in files:
        img = png.read(f)
        for i in range(0, len(img.px), 4):
            if img.px[i + 3] < alpha_min:
                continue
            key = (img.px[i], img.px[i + 1], img.px[i + 2])
            counts[key] = counts.get(key, 0) + 1
    return counts, files


def median_cut(counts, target, merge_eps=0.02):
    """Weighted median cut in Oklab. Returns `target` colours, dark first."""
    entries = [(srgb_to_oklab(c), n) for c, n in counts.items()]
    boxes = [entries]
    while len(boxes) < target:
        # Split the box with the widest perceptual spread, weighted by how many
        # pixels sit in it -- a wide box holding nine pixels is not the one
        # costing you fidelity.
        best = None
        for bi, box in enumerate(boxes):
            if len(box) < 2:
                continue
            weight = sum(n for _, n in box)
            for axis in range(3):
                lo = min(lab[axis] for lab, _ in box)
                hi = max(lab[axis] for lab, _ in box)
                score = (hi - lo) * (weight ** 0.5)
                if best is None or score > best[0]:
                    best = (score, bi, axis)
        if best is None:
            break
        _, bi, axis = best
        box = sorted(boxes.pop(bi), key=lambda e: e[0][axis])
        half = sum(n for _, n in box) / 2.0
        run = 0
        cut = 1
        for i, (_, n) in enumerate(box):
            run += n
            if run >= half:
                cut = max(1, min(len(box) - 1, i))
                break
        boxes += [box[:cut], box[cut:]]

    out = []
    for box in boxes:
        total = sum(n for _, n in box) or 1
        mean = [sum(lab[i] * n for lab, n in box) / total for i in range(3)]
        out.append(oklab_to_srgb(mean))

    # Drop entries the eye cannot tell apart. Median cut spends boxes where the
    # pixels are, and art with a lot of flat black gets three near-identical
    # blacks out of a 32-colour budget -- three slots that buy nothing and, at
    # snap time, chatter against each other across a gradient.
    kept = []
    for c in sorted(set(out), key=luma):
        lab = srgb_to_oklab(c)
        if all(sum((lab[i] - srgb_to_oklab(k)[i]) ** 2 for i in range(3)) > merge_eps ** 2
               for k in kept):
            kept.append(c)
    return kept


def strip(palette, path, cell=16):
    """A swatch strip, so a palette can be looked at instead of read."""
    img = png.Image(cell * len(palette), cell)
    for i, c in enumerate(palette):
        for y in range(cell):
            for x in range(cell):
                img.set(i * cell + x, y, (c[0], c[1], c[2], 255))
    png.write(path, img)


def lut(palette, path):
    """N x 1 pixels, one texel per entry -- what the Godot shader indexes.

    Separate from the strip on purpose. The strip is for looking at and has
    fat cells; a shader wants texel i to BE entry i, and a strip quietly gives
    it entry i/16 instead.
    """
    img = png.Image(len(palette), 1)
    for i, c in enumerate(palette):
        img.set(i, 0, (c[0], c[1], c[2], 255))
    png.write(path, img)


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("paths", nargs="+", help="PNG files or folders of them")
    ap.add_argument("--report", action="store_true", help="just count, change nothing")
    ap.add_argument("--reduce", type=int, metavar="N", help="cut down to N colours")
    ap.add_argument("--out", help="write the palette here as JSON")
    ap.add_argument("--strip", help="write a swatch strip PNG here")
    ap.add_argument("--lut", help="write an Nx1 palette texture here (for the shader)")
    ap.add_argument("--top", type=int, default=16, help="how many to list (--report)")
    args = ap.parse_args()

    counts, files = collect(args.paths)
    print("%d files, %d distinct opaque colours" % (len(files), len(counts)))

    if args.report or not args.reduce:
        ranked = sorted(counts.items(), key=lambda kv: -kv[1])
        total = sum(counts.values())
        print("\n%-18s %10s %7s" % ("colour", "pixels", "share"))
        for c, n in ranked[:args.top]:
            print("  #%02x%02x%02x        %10d %6.2f%%" % (c[0], c[1], c[2], n, 100.0 * n / total))
        tail = sum(n for _, n in ranked[args.top:])
        print("  %d further colours   %10d %6.2f%%"
              % (max(0, len(ranked) - args.top), tail, 100.0 * tail / total))
        if not args.reduce:
            return 0

    palette = median_cut(counts, args.reduce)
    print("\nreduced to %d colours:" % len(palette))
    for c in palette:
        print("  #%02x%02x%02x" % c)
    if args.out:
        os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
        with open(args.out, "w") as f:
            json.dump({"name": os.path.splitext(os.path.basename(args.out))[0],
                       "colors": ["#%02x%02x%02x" % c for c in palette]}, f, indent=2)
        print("\nwrote %s" % args.out)
    if args.strip:
        strip(palette, args.strip)
        print("wrote %s" % args.strip)
    if args.lut:
        lut(palette, args.lut)
        print("wrote %s" % args.lut)
    return 0


if __name__ == "__main__":
    sys.exit(main())
