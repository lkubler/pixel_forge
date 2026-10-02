"""Mesh helpers for the showcase scenes. Runs inside Blender.

Everything is built from vertex and face lists rather than through bpy.ops.
Operators depend on context -- a selection, an active object, a 3D view -- and
headless Blender has none of those, so a script built on them works when run
from the UI and fails in the dark when run from a shell. from_pydata needs no
context at all.

MATERIAL NAMES ARE THE INTERFACE. Every surface carries a material whose NAME
is a key into the look's material library, and nothing else about that material
is used -- no colour, no roughness, no texture. That is the whole asset
contract: no UVs, no textures, no authored shading. The geometry says what it
IS and the look file decides what that means, so a tree exported for the lake
scene is the same file the moon scene would use; only the palette and the
library differ.

Objects used to encode the material in their NAME, as `thing__material`. That
is gone. A node name is the first thing somebody renames in an editor, Godot
mangles it on duplicate, and it made the assets in this repo structurally
different from any asset a game would actually bring -- so the showcase scenes
exercised a path no downstream project uses. Slots are what a modeller reaches
for anyway, and now they are the only mechanism.

Blender is Z-up and Godot is Y-up. The glTF exporter converts, so everything
in here is written in Blender's convention and nothing downstream has to know.
"""

import math

import bpy


def _hash2(x, y, seed=0):
    n = math.sin(x * 127.1 + y * 311.7 + seed * 74.7) * 43758.5453
    return n - math.floor(n)


def noise2(x, y, seed=0):
    """Smooth value noise. Deterministic, dependency-free, good enough."""
    ix, iy = math.floor(x), math.floor(y)
    fx, fy = x - ix, y - iy
    sx = fx * fx * (3.0 - 2.0 * fx)
    sy = fy * fy * (3.0 - 2.0 * fy)
    a = _hash2(ix, iy, seed)
    b = _hash2(ix + 1, iy, seed)
    c = _hash2(ix, iy + 1, seed)
    d = _hash2(ix + 1, iy + 1, seed)
    return (a * (1 - sx) + b * sx) * (1 - sy) + (c * (1 - sx) + d * sx) * sy


def fbm(x, y, octaves=3, seed=0):
    total, amp, freq, norm = 0.0, 1.0, 1.0, 0.0
    for _ in range(octaves):
        total += noise2(x * freq, y * freq, seed) * amp
        norm += amp
        amp *= 0.5
        freq *= 2.0
    return total / norm


def add(name, material, verts, faces, flat=True):
    """One mesh, one object, flat shaded.

    Flat shading is not a stylistic afterthought here. Smooth normals average
    across a face boundary, which softens exactly the creases the outline pass
    is looking for -- so a smooth-shaded low-poly model loses most of its own
    outlines and reads as a blob.
    """
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.validate()
    mesh.update()
    if flat:
        for poly in mesh.polygons:
            poly.use_smooth = False
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    if material:
        obj.data.materials.append(_material(material))
    return obj


def _material(name):
    """A Blender material that exists only to carry its own name.

    None of its values are read downstream -- the look decides colour, pattern,
    ramp and bands. Reused rather than recreated so an exported scene carries
    one material per NAME rather than one per object.
    """
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name)
    return m


def box(name, material, size, loc=(0, 0, 0)):
    sx, sy, sz = (s * 0.5 for s in size)
    x, y, z = loc
    v = [(x - sx, y - sy, z - sz), (x + sx, y - sy, z - sz),
         (x + sx, y + sy, z - sz), (x - sx, y + sy, z - sz),
         (x - sx, y - sy, z + sz), (x + sx, y - sy, z + sz),
         (x + sx, y + sy, z + sz), (x - sx, y + sy, z + sz)]
    f = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4),
         (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
    return add(name, material, v, f)


def prism(name, material, r_bottom, r_top, h, loc=(0, 0, 0), sides=8, twist=0.0):
    """A cylinder, a cone or a frustum, with a low enough side count to read.

    Sides is the single most important number in a low-poly stylised scene. At
    8 a trunk has visible facets that the quantiser turns into flat bands of
    colour; at 32 it is a smooth gradient that quantises into stripes, which
    looks like a rendering fault rather than a decision.
    """
    x, y, z = loc
    v, f = [], []
    for i in range(sides):
        a = twist + 2.0 * math.pi * i / sides
        v.append((x + math.cos(a) * r_bottom, y + math.sin(a) * r_bottom, z))
    for i in range(sides):
        a = twist + 2.0 * math.pi * i / sides
        v.append((x + math.cos(a) * r_top, y + math.sin(a) * r_top, z + h))
    for i in range(sides):
        j = (i + 1) % sides
        f.append((i, j, sides + j, sides + i))
    f.append(tuple(range(sides - 1, -1, -1)))
    f.append(tuple(range(sides, sides * 2)))
    return add(name, material, v, f)


def icosphere(name, material, r, loc=(0, 0, 0), subdiv=1, squash=1.0):
    t = (1.0 + 5.0 ** 0.5) / 2.0
    base = [(-1, t, 0), (1, t, 0), (-1, -t, 0), (1, -t, 0),
            (0, -1, t), (0, 1, t), (0, -1, -t), (0, 1, -t),
            (t, 0, -1), (t, 0, 1), (-t, 0, -1), (-t, 0, 1)]
    faces = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11),
             (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8),
             (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9),
             (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)]
    verts = [list(p) for p in base]
    for _ in range(subdiv):
        mid, new_faces = {}, []

        def midpoint(a, b):
            key = (min(a, b), max(a, b))
            if key not in mid:
                p = [(verts[a][i] + verts[b][i]) * 0.5 for i in range(3)]
                verts.append(p)
                mid[key] = len(verts) - 1
            return mid[key]

        for a, b, c in faces:
            ab, bc, ca = midpoint(a, b), midpoint(b, c), midpoint(c, a)
            new_faces += [(a, ab, ca), (b, bc, ab), (c, ca, bc), (ab, bc, ca)]
        faces = new_faces

    x, y, z = loc
    out = []
    for p in verts:
        n = math.sqrt(sum(c * c for c in p)) or 1.0
        out.append((x + p[0] / n * r, y + p[1] / n * r, z + p[2] / n * r * squash))
    return add(name, material, out, faces)


def grid(name, material, w, d, nx, nz, height, loc=(0, 0, 0)):
    """A displaced plane. `height(x, y)` returns z, in local units."""
    ox, oy, oz = loc
    verts, faces = [], []
    for j in range(nz + 1):
        for i in range(nx + 1):
            x = (i / nx - 0.5) * w
            y = (j / nz - 0.5) * d
            verts.append((ox + x, oy + y, oz + height(x, y)))
    for j in range(nz):
        for i in range(nx):
            a = j * (nx + 1) + i
            faces.append((a, a + 1, a + nx + 2, a + nx + 1))
    return add(name, material, verts, faces)


def clear():
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for mesh in list(bpy.data.meshes):
        bpy.data.meshes.remove(mesh, do_unlink=True)


def export(path):
    """Write the scene out.

    export_materials is EXPORT rather than NONE, which it used to be. The
    pipeline still uses none of a Blender material's VALUES -- the look decides
    colour, pattern, ramp and bands -- but it now reads the material's NAME off
    each surface, which is what lets one object carry several colours. Model a
    chair with slots called `wood` and `cloth` instead of splitting it into two
    objects.

    The `thing__material` object-name convention still works and is what the
    scenes in this repo use. The two coexist: a surface name wins, an object
    name is the fallback, and the nearest library material by colour is the
    last resort for art that arrives with names no library has.
    """
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB",
        export_apply=True, export_materials="EXPORT",
        export_cameras=False, export_lights=False,
        export_yup=True)
    print("[pixel_forge] exported %s (%d objects)" % (path, len(bpy.data.objects)))
