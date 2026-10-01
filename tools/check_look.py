#!/usr/bin/env python3
"""Judge a drawing against the look. The tool you run before anything ships.

Answers four questions a look either survives or does not:

  palette   is every opaque pixel a colour the look allows
  alpha     is every pixel fully there or fully absent, never half
  scale     was this authored at 1x, or exported at 2x and now unfixable
  grid      do the dimensions sit on the tile

--pairing takes no files and judges the look file against ITSELF instead: the
colours it aims the frame at have to be colours the palette actually contains.

It does not care where the file came from. A Blender bake, an Aseprite export
and a drawing somebody mailed you are all judged the same, which is the point:
the look is the contract, not the tool that met it.

  python3 tools/check_look.py out/selftest.png
  python3 tools/check_look.py --look look/default.json ../mygame/sprites
  python3 tools/check_look.py --look look/grove.json --pairing
"""

import argparse
import glob
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import png
import quantize
from color import Matcher


def integer_scale(img):
    """Largest N for which this image is an exact N x N block upscale.

    1 means authored at its own resolution. Anything above 1 means the real
    drawing is smaller than the file, and every tool downstream -- the palette
    check included -- is measuring a blow-up. It is worth catching early
    because it is not reversible later by anything except redrawing: once a 2x
    export has been painted over, the 1x original is gone.
    """
    best = 1
    for n in range(2, 9):
        if img.w % n or img.h % n:
            continue
        ok = True
        for y in range(0, img.h, n):
            for x in range(0, img.w, n):
                first = img.get(x, y)
                for dy in range(n):
                    for dx in range(n):
                        if img.get(x + dx, y + dy) != first:
                            ok = False
                            break
                    if not ok:
                        break
                if not ok:
                    break
            if not ok:
                break
        if ok:
            best = n
    return best


def check(path, look, matcher, tile, verbose):
    img = png.read(path)
    thr = look["quantize"].get("alpha_threshold", 128)
    allowed = set(look["_palette"]) | {
        tuple(int(h.lstrip("#")[i:i + 2], 16) for i in (0, 2, 4))
        for h in look["quantize"].get("reserved", [])}

    off = {}
    soft = 0
    for i in range(0, len(img.px), 4):
        a = img.px[i + 3]
        if a == 0:
            continue
        if a != 255:
            soft += 1
        if a < thr:
            continue
        c = tuple(img.px[i:i + 3])
        if c not in allowed:
            off[c] = off.get(c, 0) + 1

    scale = integer_scale(img)
    grid = (img.w % tile == 0 and img.h % tile == 0)
    fails = []
    if off:
        fails.append("palette")
    if soft:
        fails.append("alpha")
    if scale > 1:
        fails.append("scale")

    status = "ok  " if not fails else "FAIL"
    print("%s %-44s %4dx%-4d %s" % (
        status, os.path.relpath(path)[-44:], img.w, img.h,
        ("" if not fails else " ".join(fails))))

    if verbose and off:
        ranked = sorted(off.items(), key=lambda kv: -kv[1])
        print("       %d off-palette colours, %d pixels" % (len(off), sum(off.values())))
        for c, n in ranked[:6]:
            near = matcher.nearest(c)
            print("         #%02x%02x%02x x%-7d nearest allowed #%02x%02x%02x (Δ %.3f)"
                  % (c + (n,) + near + (matcher.distance(c),)))
        if len(ranked) > 6:
            print("         ...and %d more" % (len(ranked) - 6))
    if verbose and soft:
        print("       %d pixels with partial alpha (soft edges)" % soft)
    if verbose and scale > 1:
        print("       every %dx%d block is one colour -- authored at %dx%d, exported at %dx"
              % (scale, scale, img.w // scale, img.h // scale, scale))
    if verbose and not grid:
        print("       note: %dx%d is not a multiple of the %dpx tile" % (img.w, img.h, tile))
    return not fails


def check_pairing(look, look_path):
    """Is the look internally consistent -- does it aim at colours it has?

    This exists because of a bug that was invisible in every frame it ruined.
    grove's palette has a dedicated four-entry sky ramp; its atmosphere colour
    and its sky gradient were cool blues that appear nowhere in it. Haze
    therefore faded the distance toward a colour the palette did not contain,
    the snap sent every one of those pixels to the nearest thing it DID
    contain -- the stone ramp and the water ramp -- and the sky rendered in
    rock and lake colours while the sky ramp went completely unused.

    Nothing caught it. The frames passed the palette check, because landing on
    the wrong palette entry is still landing on a palette entry. The look file
    had said the rule out loud for weeks, in a note nobody could execute.
    """
    pal = {c.lower() for c in ["#%02x%02x%02x" % c for c in look["_palette"]]}
    ramps = {r["name"]: r for r in look.get("_ramps", [])}
    cols = ["#%02x%02x%02x" % c for c in look["_palette"]]
    problems = []

    sky_name = look["quantize"].get("sky_ramp", "")
    if not sky_name:
        print("  no quantize.sky_ramp -- the background snaps across the whole palette")
    elif sky_name not in ramps:
        problems.append("quantize.sky_ramp names '%s', which the palette does not have"
                        % sky_name)
    else:
        r = ramps[sky_name]
        entries = [cols[i].lower() for i in range(r["start"], r["start"] + r["count"])]
        aimed = [("atmosphere.color", look.get("atmosphere", {}).get("color"))]
        grad = look.get("light", {}).get("sky_gradient", {})
        aimed.append(("light.sky_gradient.top", grad.get("top")))
        aimed.append(("light.sky_gradient.horizon", grad.get("horizon")))
        for name, hexv in aimed:
            if hexv is None:
                continue
            if hexv.lower() not in entries:
                problems.append("%s is %s, which is not in the '%s' ramp %s"
                                % (name, hexv, sky_name, entries))

    # Every material has to name a ramp the palette has, or it silently falls
    # back to searching everything -- which looks like the ramps doing nothing.
    mats_path = os.path.join(os.path.dirname(os.path.abspath(look_path)),
                             look.get("materials", "materials.json"))
    if os.path.exists(mats_path) and ramps:
        with open(mats_path) as f:
            mats = json.load(f)["materials"]
        for name, d in sorted(mats.items()):
            ramp = d.get("ramp")
            if ramp is not None and ramp not in ramps:
                problems.append("material '%s' names ramp '%s', which the palette lacks"
                                % (name, ramp))
            elif ramp is None and d.get("shader", "surface") == "surface" \
                    and not d.get("texture"):
                # Two exemptions, both deliberate. A TEXTURED material carries
                # several colours by design -- a motif spans whatever ramps it
                # was drawn with, and constraining it to one is what made the
                # sign render as a blank board. And a transparent one cannot
                # reach the profile table at all, since the id travels through
                # the normal buffer; it is handed its span directly instead.
                problems.append("material '%s' names no ramp, so it snaps across the "
                                "whole palette" % name)

    if problems:
        print("FAIL  %s" % look_path)
        for p in problems:
            print("        %s" % p)
        return 1
    print("ok    %s -- aims only at colours it has" % look_path)
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("paths", nargs="*")
    ap.add_argument("--pairing", action="store_true",
                    help="judge the look file against itself; takes no files")
    ap.add_argument("--look", default="look/default.json")
    ap.add_argument("-q", "--quiet", action="store_true", help="one line per file, no detail")
    ap.add_argument("--limit", type=int, default=0, help="stop after N files")
    args = ap.parse_args()

    look = quantize.load_look(args.look)
    if args.pairing:
        return check_pairing(look, args.look)
    if not args.paths:
        ap.error("give at least one file, or --pairing")
    matcher = Matcher(look["_palette"])
    tile = look["authoring"]["tile_px"]

    files = []
    for p in args.paths:
        if os.path.isdir(p):
            files += sorted(glob.glob(os.path.join(p, "**", "*.png"), recursive=True))
        else:
            files.append(p)
    if args.limit:
        files = files[:args.limit]

    passed = 0
    for f in files:
        if check(f, look, matcher, tile, not args.quiet):
            passed += 1
    print("\n%d/%d pass the look (%s, %d colours)"
          % (passed, len(files), look["name"], len(look["_palette"])))
    return 0 if passed == len(files) else 1


if __name__ == "__main__":
    sys.exit(main())
