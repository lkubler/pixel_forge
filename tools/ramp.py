#!/usr/bin/env python3
"""Build a palette out of RAMPS, which is how pixel artists actually build one.

A palette from median cut is a cloud of colours that happen to appear in some
art. A palette a human made is a set of RAMPS: short runs of 4-6 colours that
shade one material from its darkest to its lightest, with the hue ROTATING
along the run -- toward blue in the shadows, toward yellow in the light -- and
the saturation peaking in the middle rather than at either end.

That hue rotation is most of the difference between a picture that looks
rendered and one that looks painted. A 3D renderer darkens a colour by
multiplying it, so a shadow is the same hue with less of it, and the eye reads
that instantly as "computer". Real light does not behave that way: shadows are
filled by the sky and go cool, direct light is warm and goes yellow.

The ramp DEFINITIONS are per-game -- they are the art direction. This
generator is not: every game gets the same machinery and a different input.

  python3 tools/ramp.py look/palettes/stylized.ramps.json \
      --out look/palettes/stylized.json --strip look/palettes/stylized.png
"""

import argparse
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import png
from color import oklab_to_srgb, srgb_to_oklab


def angle_lerp(a, b, t):
    """Shortest way round the hue circle, in degrees."""
    d = ((b - a + 180.0) % 360.0) - 180.0
    return a + d * t


def build_ramp(spec, shadow_hue, light_hue, shift):
    # A ramp may resist the global rotation. The shift is what ties a palette
    # together, so it should normally apply to everything -- but a palette
    # usually has one material whose job is to be the exception: the only warm
    # thing in a cold scene, the one that the eye is meant to go to. Rotating
    # its highlight into the scene's light hue is exactly what destroys that.
    shift = float(spec.get("hue_shift", shift))
    steps = int(spec["steps"])
    lo, hi = spec["L"]
    base = float(spec["hue_deg"])
    chroma = float(spec["chroma"])
    out = []
    for i in range(steps):
        t = i / float(steps - 1) if steps > 1 else 0.5
        L = lo + (hi - lo) * t

        # Rotate toward the shadow hue going down, the light hue going up, by
        # how far from the midtone we are. The midtone keeps the material's own
        # hue, which is what stops a ramp reading as two different objects.
        target = shadow_hue if t < 0.5 else light_hue
        hue = angle_lerp(base, target, shift * abs(2.0 * t - 1.0))

        # Chroma peaks in the middle. Pushed at the ends instead, the darkest
        # step goes muddy and the lightest goes neon -- the two failure modes
        # of a ramp built by just multiplying a colour.
        c = chroma * (1.0 - 0.55 * abs(2.0 * t - 1.0) ** 1.4)
        rad = math.radians(hue)
        out.append(oklab_to_srgb((L, c * math.cos(rad), c * math.sin(rad))))
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("spec")
    ap.add_argument("--out", required=True)
    ap.add_argument("--strip")
    ap.add_argument("--lut")
    args = ap.parse_args()

    with open(args.spec) as f:
        spec = json.load(f)

    shadow_hue = float(spec.get("shadow_hue_deg", 275.0))
    light_hue = float(spec.get("light_hue_deg", 85.0))
    shift = float(spec.get("hue_shift", 0.45))

    colors = []
    ramps = []
    for r in spec["ramps"]:
        entries = build_ramp(r, shadow_hue, light_hue, shift)
        ramps.append({"name": r["name"], "start": len(colors), "count": len(entries)})
        colors += entries
        print("  %-9s %2d steps  %s" % (r["name"], len(entries),
                                        " ".join("#%02x%02x%02x" % c for c in entries)))

    out = {
        "name": spec.get("name", "ramps"),
        "colors": ["#%02x%02x%02x" % c for c in colors],
        "ramps": ramps,
        "shadow_hue_deg": shadow_hue,
        "light_hue_deg": light_hue,
    }
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "w") as f:
        json.dump(out, f, indent=2)
    print("\n%d colours in %d ramps -> %s" % (len(colors), len(ramps), args.out))

    if args.strip:
        # One ramp per row, so a ramp can be READ as a ramp. A single long
        # strip sorted by lightness is how you look at a colour cloud; it is
        # exactly the wrong way to look at structure.
        cell = 18
        width = max(r["count"] for r in ramps)
        img = png.Image(width * cell, len(ramps) * cell)
        for ri, r in enumerate(ramps):
            for ci in range(r["count"]):
                c = colors[r["start"] + ci]
                for y in range(cell):
                    for x in range(cell):
                        img.set(ci * cell + x, ri * cell + y, (c[0], c[1], c[2], 255))
        png.write(args.strip, img)
        print("wrote %s" % args.strip)
    if args.lut:
        img = png.Image(len(colors), 1)
        for i, c in enumerate(colors):
            img.set(i, 0, (c[0], c[1], c[2], 255))
        png.write(args.lut, img)
        print("wrote %s" % args.lut)
    return 0


if __name__ == "__main__":
    sys.exit(main())
