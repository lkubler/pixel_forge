#!/usr/bin/env python3
"""World-space normals out of Blender, camera-space normal map into Godot.

Blender's Normal pass is world space. Edge detection does not care -- a dot
product between two neighbours is the same in any frame -- but Godot's 2D
lighting very much does: it wants the normal relative to the screen, so that
+Z is out of the screen and a light moved to the left of a sprite lights its
left side. Feeding world-space normals to a 2D light gives lighting that is
subtly, unfixably wrong and looks like a bad art decision rather than a bug.

  python3 tools/normalmap.py --rig look/rigs/side_on.json \
      --in out/raw/shed_normal_0001.png --out out/shed_n.png
"""

import argparse
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import png


def camera_basis(rig):
    """Transpose of the camera's rotation: world vector -> camera vector."""
    rx = math.radians(90.0 - rig["elevation_deg"])
    ry = math.radians(rig.get("roll_deg", 0.0))
    rz = math.radians(rig["azimuth_deg"])
    cx, sx = math.cos(rx), math.sin(rx)
    cy, sy = math.cos(ry), math.sin(ry)
    cz, sz = math.cos(rz), math.sin(rz)
    # Blender XYZ euler composes as Rz @ Ry @ Rx.
    r = [
        [cz * cy, cz * sy * sx - sz * cx, cz * sy * cx + sz * sx],
        [sz * cy, sz * sy * sx + cz * cx, sz * sy * cx - cz * sx],
        [-sy,     cy * sx,                cy * cx],
    ]
    return [[r[j][i] for j in range(3)] for i in range(3)]   # transpose


def convert(img, rig):
    m = camera_basis(rig)
    out = png.Image(img.w, img.h)
    for i in range(0, len(img.px), 4):
        if img.px[i + 3] == 0:
            out.px[i:i + 4] = bytes((128, 128, 255, 0))
            continue
        n = [img.px[i + k] / 127.5 - 1.0 for k in range(3)]
        c = [sum(m[r][k] * n[k] for k in range(3)) for r in range(3)]
        ln = math.sqrt(sum(v * v for v in c)) or 1.0
        out.px[i:i + 4] = bytes(
            tuple(max(0, min(255, int((v / ln + 1.0) * 127.5))) for v in c) + (255,))
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rig", required=True)
    ap.add_argument("--in", dest="src", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()
    with open(args.rig) as f:
        rig = json.load(f)
    out = convert(png.read(args.src), rig)
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    png.write(args.out, out)
    print("%s  %dx%d  camera-space normals for rig '%s'"
          % (args.out, out.w, out.h, rig["name"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
