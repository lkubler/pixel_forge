#!/usr/bin/env python3
"""Render a scene analytically, run it through the pipeline, prove the chain.

Blender is the slow, heavy, installable half of this pipeline. Everything
after the render is arithmetic, and arithmetic can be tested against a scene
this file makes up: two spheres and a wall, lit by the real light rig out of
the look file, written out as the same three passes the bake writes.

So `./check.sh selftest` answers "is the pipeline working" on a machine with
no Blender, no Godot and no network. That matters more than it sounds -- when
a render comes out wrong, this is what tells you whether to go looking in the
.blend or in the code.
"""

import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import png
import quantize


def light_dir(cfg):
    el = math.radians(cfg["elevation_deg"])
    az = math.radians(cfg["azimuth_deg"])
    return (math.cos(el) * math.sin(az), math.sin(el), math.cos(el) * math.cos(az))


def hexrgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))


def render(look, rig, outdir):
    w, h = rig["frame_px"]
    ss = look["render"]["supersample"]
    ppu = look["authoring"]["pixels_per_unit"]
    W, H = w * ss, h * ss
    # 0.05 is PixelCamera's near plane. No rig file carries a depth_near and
    # none should have to -- the near plane is a property of the camera, not of
    # the shot. Reading it as a required key broke this check the moment the
    # rigs stopped listing it, which read as a missing rig rather than as this.
    near, far = rig.get("depth_near", 0.05), rig["depth_far"]

    key, fill = look["light"]["key"], look["light"]["fill"]
    kd, fd = light_dir(key), light_dir(fill)
    kc, fc = hexrgb(key["color"]), hexrgb(fill["color"])
    ke, fe = key["energy"], fill["energy"]
    amb = hexrgb(look["light"]["ambient"])

    # world units, camera at origin looking down -Z
    spheres = [((-1.2, -0.3, -6.0), 1.4, (0.55, 0.62, 0.35)),   # mossy
               ((1.4, 0.5, -5.2), 1.0, (0.72, 0.42, 0.34))]     # terracotta
    wall_z = -9.0
    wall_albedo = (0.42, 0.45, 0.52)

    diffuse = png.Image(W, H)
    depth = png.Image(W, H)
    normal = png.Image(W, H)

    for py in range(H):
        wy = -(py - H / 2.0) / (ppu * ss)
        for px in range(W):
            wx = (px - W / 2.0) / (ppu * ss)

            hit_z, n, albedo = wall_z, (0.0, 0.0, 1.0), wall_albedo
            for (cx, cy, cz), r, alb in spheres:
                dx, dy = wx - cx, wy - cy
                d2 = dx * dx + dy * dy
                if d2 <= r * r:
                    z = cz + math.sqrt(r * r - d2)
                    if z > hit_z:
                        hit_z = z
                        n = (dx / r, dy / r, math.sqrt(max(0.0, r * r - d2)) / r)
                        albedo = alb

            shade = []
            for i in range(3):
                v = amb[i]
                v += ke * kc[i] * max(0.0, sum(a * b for a, b in zip(n, kd)))
                v += fe * fc[i] * max(0.0, sum(a * b for a, b in zip(n, fd)))
                shade.append(min(255, int(albedo[i] * v * 255)))
            diffuse.set(px, py, (shade[0], shade[1], shade[2], 255))

            t = min(1.0, max(0.0, (-hit_z - near) / (far - near)))
            packed = int(t * 65535)
            depth.set(px, py, (packed >> 8, packed & 255, 0, 255))

            normal.set(px, py, tuple(int((c + 1.0) * 127.5) for c in n) + (255,))

    os.makedirs(outdir, exist_ok=True)
    png.write(os.path.join(outdir, "selftest_diffuse.png"), diffuse)
    png.write(os.path.join(outdir, "selftest_depth.png"), depth)
    png.write(os.path.join(outdir, "selftest_normal.png"), normal)
    return diffuse, depth, normal


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    look = quantize.load_look(os.path.join(root, "look", "default.json"))
    with open(os.path.join(root, "look", "rigs", "side_on.json")) as f:
        rig = json.load(f)

    print("rendering %dx%d at %dx supersample..."
          % (rig["frame_px"][0], rig["frame_px"][1], look["render"]["supersample"]))
    diffuse, depth, normal = render(look, rig, os.path.join(root, "out", "raw"))

    print("quantizing...")
    result = quantize.process(look, diffuse, depth, normal)
    out = os.path.join(root, "out", "selftest.png")
    png.write(out, result)

    seen = set()
    for i in range(0, len(result.px), 4):
        if result.px[i + 3]:
            seen.add(tuple(result.px[i:i + 3]))
    print("wrote %s  %dx%d" % (out, result.w, result.h))
    print("%d distinct colours, all of them in the %d-colour palette: %s"
          % (len(seen), len(look["_palette"]),
             seen <= set(look["_palette"])))
    return 0 if seen <= set(look["_palette"]) else 1


if __name__ == "__main__":
    sys.exit(main())
