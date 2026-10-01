#!/usr/bin/env python3
"""Regenerate the addon's shipped defaults from look/default.json.

The addon carries its own look, palette, material library and camera rigs so
that it produces a correct frame in a project containing nothing else. Those
files are GENERATED, and the first time they were generated was the last time
anybody thought about them -- so every look feature added afterwards (ramps,
the sky ramp, the ramp tolerance, light-aware outlines, the material-to-ramp
assignments) was quietly missing from every new project that used them.

Nothing caught it. The acceptance test checks that a new project renders a
palette-exact frame, and a frame rendered with half the look switched off is
still palette-exact -- it just is not the look.

So this regenerates them, and reports whether they had drifted. Run with
--check to fail instead of writing, which is what a check script wants.

  python3 tools/sync_defaults.py
  python3 tools/sync_defaults.py --check
"""

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEST = os.path.join(ROOT, "godot", "addons", "pixel_forge", "defaults")

# Rigs that belong to a showcase scene rather than to the addon. A project that
# installs this should get the three generic framings and not the two that are
# pointed at a specific lake and a specific crater.
SCENE_RIGS = {"grove.json", "mare.json", "walker.json"}

STAMP = ("The look the addon falls back to when a project has not supplied its own. "
         "Generated from look/default.json by tools/sync_defaults.py -- edit that, not this.")


def build(tmp):
    subprocess.run(
        [sys.executable, os.path.join(ROOT, "tools", "sync_look.py"),
         "--look", os.path.join(ROOT, "look", "default.json"), "--godot", tmp],
        check=True, stdout=subprocess.DEVNULL)
    built = os.path.join(tmp, "look")

    # scenes.json names the repo's own showcase assets, which no installing
    # project has.
    scenes = os.path.join(built, "scenes.json")
    if os.path.exists(scenes):
        os.remove(scenes)
    rigs = os.path.join(built, "rigs")
    for r in list(os.listdir(rigs)):
        if r in SCENE_RIGS:
            os.remove(os.path.join(rigs, r))

    for name in ("look.json", "materials.json"):
        p = os.path.join(built, name)
        with open(p) as f:
            d = json.load(f)
        d["_generated"] = STAMP
        with open(p, "w") as f:
            json.dump(d, f, indent=2)
    return built


def tree(path):
    """Every file under path, as bytes.

    Bytes rather than text because the defaults now carry a PNG: a material may
    name an authored texture, sync_look copies it in, and reading that as utf-8
    throws on the first byte of the header.
    """
    out = {}
    for base, _dirs, files in os.walk(path):
        for f in sorted(files):
            # .import and .uid are Godot's own bookkeeping, written next to a
            # resource when the editor first sees it. They are not part of what
            # this generates, and counting them makes the defaults look stale
            # the moment anybody opens the project.
            if f.endswith((".import", ".uid")):
                continue
            full = os.path.join(base, f)
            with open(full, "rb") as fh:
                out[os.path.relpath(full, path)] = fh.read()
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true",
                    help="report drift and fail, instead of writing")
    args = ap.parse_args()

    with tempfile.TemporaryDirectory() as tmp:
        built = build(tmp)
        want = tree(built)
        have = tree(DEST) if os.path.isdir(DEST) else {}

        if want == have:
            print("addon defaults are current (%d files)" % len(want))
            return 0

        added = sorted(set(want) - set(have))
        removed = sorted(set(have) - set(want))
        changed = sorted(k for k in set(want) & set(have) if want[k] != have[k])
        for k in added:
            print("  + %s" % k)
        for k in removed:
            print("  - %s" % k)
        for k in changed:
            print("  ~ %s" % k)

        if args.check:
            print("STALE: the addon ships defaults that no longer match look/default.json.")
            print("A project installing the addon would silently get an older look.")
            print("Run: python3 tools/sync_defaults.py")
            return 1

        shutil.rmtree(DEST, ignore_errors=True)
        shutil.copytree(built, DEST)
        print("regenerated %s (%d files)" % (os.path.relpath(DEST, ROOT), len(want)))
        return 0


if __name__ == "__main__":
    sys.exit(main())
