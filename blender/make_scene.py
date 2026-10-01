#!/usr/bin/env python3
"""Build a showcase scene and export it. Runs inside Blender.

  blender --background --python blender/make_scene.py -- --scene grove --out godot/assets
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import common
import scenes


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    import argparse
    ap = argparse.ArgumentParser(prog="make_scene.py")
    ap.add_argument("--scene", required=True, choices=sorted(scenes.SCENES))
    ap.add_argument("--out", default="godot/assets")
    args = ap.parse_args(argv)

    common.clear()
    scenes.SCENES[args.scene]()
    os.makedirs(args.out, exist_ok=True)
    common.export(os.path.join(os.path.abspath(args.out), "%s.glb" % args.scene))


if __name__ == "__main__":
    main()
