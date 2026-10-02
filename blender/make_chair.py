"""One object, several material slots: the multi-colour test asset.

A chair, because a chair is the thing everybody asks about. It has wooden legs
and a fabric seat, and it is ONE Blender object with two material slots rather
than two objects -- which is how anybody who models actually works, and which
did not work here until the pipeline learned to read material names per
surface.

The third slot is deliberately named something the library does not have, to
exercise the last fallback: a surface whose name means nothing gets the nearest
library material by colour. That is what makes art from an asset pack usable
without a mapping table written by hand.

  blender --background --python blender/make_chair.py -- --out godot/assets
"""

import os
import sys

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common

# (slot name, base colour). The first two are library material names and will
# be matched by NAME. The third is not, and will be matched by COLOUR.
SLOTS = [
    ("wood", (0.40, 0.25, 0.12, 1.0)),
    ("cloth", (0.20, 0.30, 0.50, 1.0)),
    ("some_metal_thing", (0.42, 0.44, 0.48, 1.0)),
]


def box(ox, oy, oz, sx, sy, sz, verts, faces):
    i = len(verts)
    verts += [(ox - sx, oy - sy, oz - sz), (ox + sx, oy - sy, oz - sz),
              (ox + sx, oy + sy, oz - sz), (ox - sx, oy + sy, oz - sz),
              (ox - sx, oy - sy, oz + sz), (ox + sx, oy - sy, oz + sz),
              (ox + sx, oy + sy, oz + sz), (ox - sx, oy + sy, oz + sz)]
    faces += [(i + a, i + b, i + c, i + d) for a, b, c, d in
              [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4),
               (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]]


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = argv[argv.index("--out") + 1] if "--out" in argv else "godot/assets"

    common.clear()
    verts, faces = [], []
    leg = []
    for dx, dy in [(-0.26, -0.26), (0.26, -0.26), (0.26, 0.26), (-0.26, 0.26)]:
        start = len(faces)
        box(dx, dy, 0.22, 0.05, 0.05, 0.22, verts, faces)
        leg += list(range(start, len(faces)))
    seat_start = len(faces)
    box(0.0, 0.0, 0.48, 0.32, 0.32, 0.05, verts, faces)
    box(0.0, 0.30, 0.78, 0.32, 0.04, 0.26, verts, faces)
    seat = list(range(seat_start, len(faces)))
    rail_start = len(faces)
    box(0.0, 0.0, 0.30, 0.30, 0.03, 0.02, verts, faces)
    rail = list(range(rail_start, len(faces)))

    # NOT `name__material`: this object deliberately carries no material in its
    # name, so the only thing the runtime can read is the slots.
    obj = common.add("chair", "", verts, faces)
    obj.name = "chair"

    for name, rgba in SLOTS:
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = rgba
        obj.data.materials.append(m)
    for f in leg:
        obj.data.polygons[f].material_index = 0
    for f in seat:
        obj.data.polygons[f].material_index = 1
    for f in rail:
        obj.data.polygons[f].material_index = 2

    path = os.path.join(os.path.abspath(out), "chair.glb")
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", export_apply=False,
        export_materials="EXPORT", export_cameras=False, export_lights=False,
        export_yup=True)
    print("[pixel_forge] exported %s (1 object, %d slots)" % (path, len(SLOTS)))


if __name__ == "__main__":
    main()
