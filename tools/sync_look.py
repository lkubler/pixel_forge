#!/usr/bin/env python3
"""Copy the look into the Godot project, so there is one of it and not two.

Godot cannot read above res://, so the runtime needs its own copy of the look
file and the palette LUT. A copy that anyone might edit is two looks waiting
to disagree, which is precisely the failure this repo exists to prevent -- so
the copy is generated, stamped, and overwritten every time.

  python3 tools/sync_look.py [--look look/default.json]
"""

import argparse
import json
import os
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--look", default=os.path.join(ROOT, "look", "default.json"))
    ap.add_argument("--godot", default=os.path.join(ROOT, "godot"))
    args = ap.parse_args()

    with open(args.look) as f:
        look = json.load(f)

    dest = os.path.join(args.godot, "look")
    os.makedirs(dest, exist_ok=True)

    look["_generated"] = ("copied from %s by tools/sync_look.py -- edit that file, not this one"
                          % os.path.relpath(args.look, ROOT))

    rigsrc = os.path.join(os.path.dirname(os.path.abspath(args.look)), "rigs")
    rigdest = os.path.join(dest, "rigs")
    os.makedirs(rigdest, exist_ok=True)
    for r in sorted(os.listdir(rigsrc)):
        if r.endswith(".json"):
            shutil.copyfile(os.path.join(rigsrc, r), os.path.join(rigdest, r))
    print("rigs   -> %s (%d)" % (os.path.relpath(rigdest, ROOT), len(os.listdir(rigdest))))

    # Inline the palette INTO the synced look, rather than copying a LUT
    # texture next to it. A PNG has to go through Godot's importer, which
    # generates mipmaps, "fixes" alpha borders and may or may not tag the file
    # sRGB -- every one of those quietly rewrites palette entries, and the
    # shader reads the result one exact texel at a time. Numbers in a JSON
    # file cannot be reinterpreted by an importer.
    pal_ref = look["quantize"]["palette"]
    pal_path = pal_ref if os.path.isabs(pal_ref) else os.path.join(
        os.path.dirname(os.path.abspath(args.look)), pal_ref)
    with open(pal_path) as f:
        pal = json.load(f)
    look["quantize"]["palette_colors"] = pal["colors"]

    # The ramps come across too, as {name, start, count} into the colour list.
    # A palette built by tools/ramp.py already knows which entries belong to
    # which ramp, and that is the whole input the per-material ramp snap needs
    # -- without it the runtime would have to infer runs of related colours out
    # of a flat list, which is guessing at something already written down.
    # A median-cut palette has no ramps, and the runtime falls back to
    # searching the whole palette, which is what it did before any of this.
    if "ramps" in pal:
        look["quantize"]["palette_ramps"] = pal["ramps"]

    # A look may name its own material library. The names in it mean different
    # colours under a different palette, so the library belongs to the look
    # rather than to the project.
    mats = os.path.join(os.path.dirname(os.path.abspath(args.look)),
                        look.get("materials", "materials.json"))
    if os.path.exists(mats):
        with open(mats) as f:
            lib = json.load(f)

        # A material may name an authored texture. Godot cannot read above
        # res://, so the file has to be copied in and the path rewritten --
        # the same problem the palette has, solved the same way. Left as a
        # repo-relative path it loads as null and the material silently falls
        # back to its flat albedo, which looks like the texture not working
        # rather than like the texture not being there.
        copied = 0
        for name, d in lib.get("materials", {}).items():
            ref = d.get("texture")
            if not ref or ref.startswith("res://"):
                continue
            src = ref if os.path.isabs(ref) else os.path.join(ROOT, ref)
            if not os.path.exists(src):
                print("mats   !! material '%s' names a texture that is not there: %s"
                      % (name, ref))
                continue
            texdir = os.path.join(dest, "textures")
            os.makedirs(texdir, exist_ok=True)
            shutil.copyfile(src, os.path.join(texdir, os.path.basename(src)))
            d["texture"] = "res://look/textures/%s" % os.path.basename(src)
            copied += 1

        with open(os.path.join(dest, "materials.json"), "w") as f:
            json.dump(lib, f, indent=2)
        print("mats   -> %s (%d materials%s)"
              % (os.path.relpath(os.path.join(dest, "materials.json"), ROOT),
                 len(lib["materials"]),
                 "" if copied == 0 else ", %d texture(s) copied" % copied))

    sc = os.path.join(os.path.dirname(os.path.abspath(args.look)), "scenes.json")
    if os.path.exists(sc):
        shutil.copyfile(sc, os.path.join(dest, "scenes.json"))

    with open(os.path.join(dest, "look.json"), "w") as f:
        json.dump(look, f, indent=2)
    print("look   -> %s (%d palette colours inlined)"
          % (os.path.relpath(os.path.join(dest, "look.json"), ROOT),
             len(look["quantize"]["palette_colors"])))
    return 0


if __name__ == "__main__":
    sys.exit(main())
