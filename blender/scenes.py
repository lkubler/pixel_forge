"""The two showcase scenes, built procedurally. Runs inside Blender.

  blender --background --python blender/make_scene.py -- --scene grove

Composition first, detail second. Both scenes are built as a wallpaper would
be: something large and simple in the foreground to read instantly, a subject
at the optical centre, and a far edge that the atmosphere can push back. A
stylised look does not rescue a flat arrangement -- it makes a flat
arrangement look deliberate, which is worse.
"""

import math

from common import add, box, fbm, grid, icosphere, noise2, prism


def smoothstep(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3.0 - 2.0 * t)


# --------------------------------------------------------------------- grove

LAKE = (2.5, 0.0)
LAKE_R = 7.6
WATER_Z = -1.15


def _grove_height(x, y):
    # Rolling field, then a basin scooped out of it. The basin is subtracted
    # from the same surface rather than being a separate mesh, so the shore is
    # continuous -- and a continuous shore is what the water's foam needs,
    # exactly as the demo pond had to learn.
    base = fbm(x * 0.09 + 10.0, y * 0.09, 3, seed=2) * 1.9 - 0.6
    d = math.sqrt((x - LAKE[0]) ** 2 + ((y - LAKE[1]) * 1.15) ** 2)
    basin = -3.1 * (1.0 - smoothstep(0.0, LAKE_R, d))
    ridge = 7.5 * smoothstep(14.0, 34.0, y) * (0.6 + 0.4 * noise2(x * 0.14, 3.0, 5))
    return base + basin + ridge


def _tree(name, x, y, height, lean=0.0, seed=0):
    z = _grove_height(x, y)
    trunk = prism("%s_trunk" % name, "bark", 0.42, 0.24, height,
                  (x, y, z - 0.3), sides=7)
    trunk.rotation_euler = (lean, lean * 0.4, 0.0)
    # Three overlapping blobs rather than one. A single sphere reads as a
    # lollipop; the overlaps give the silhouette the irregular notches that
    # the outline pass then draws, and the silhouette is most of what a tree
    # is at this resolution.
    tops = [(0.0, 0.0, height * 0.94, 2.35), (-1.3, 0.5, height * 0.74, 1.75),
            (1.25, -0.45, height * 0.70, 1.6)]
    for i, (dx, dy, dz, r) in enumerate(tops):
        wob = 0.85 + 0.3 * noise2(seed * 7.0 + i, 1.0, 3)
        icosphere("%s_canopy%d" % (name, i), "foliage", r * wob,
                  (x + dx, y + dy, z + dz), subdiv=1, squash=0.78)


def _pier(x0, y0, length):
    z = WATER_Z + 0.55
    for i in range(int(length)):
        box("plank%d" % i, "bark", (1.0, 2.6, 0.17), (x0 + i * 1.02, y0, z))
    for i in range(0, int(length), 3):
        prism("post%d" % i, "bark", 0.17, 0.15, 2.2,
              (x0 + i * 1.02, y0 - 1.05, z - 2.0), sides=6)
        prism("postb%d" % i, "bark", 0.17, 0.15, 2.2,
              (x0 + i * 1.02, y0 + 1.05, z - 2.0), sides=6)


def build_grove():
    # The ground has to be much larger than the shot. A 44-unit field with the
    # camera 40 units back puts the camera OUTSIDE it, and the near edge of
    # the world shows along the bottom of the frame as a band of raw sky.
    grid("field", "wheat", 110, 96, 190, 170, _grove_height)
    # A grid is a single surface with no underside, so any ray that starts
    # below it sees straight through to the background -- which drew a band of
    # raw sky along the bottom of the frame. A slab underneath closes it.
    #
    # Its top must sit BELOW the deepest point of the terrain. The first
    # version stopped at -0.6, which is above the lake bed at -3.7, so the
    # slab filled the basin and the lake rendered as solid bark. Nothing was
    # wrong with the water at all.
    box("bedrock", "bark", (110, 96, 18), (0, 0, -13.5))

    # A DISC sized to the basin, not a box. A square of water over a round
    # hollow puts its corners above the surrounding ground, and the lake
    # floods the field -- which is exactly what the first render did, with the
    # water sitting on top of the wheat halfway to the horizon.
    lake = prism("lake", "water", LAKE_R * 0.97, LAKE_R * 0.97, 2.6,
                 (LAKE[0], LAKE[1], WATER_Z - 2.6), sides=28)
    lake.scale = (1.0, 0.88, 1.0)

    _tree("tree_a", -7.4, 2.6, 5.6, lean=0.03, seed=1)
    _tree("tree_b", -10.2, -3.4, 4.4, lean=-0.05, seed=4)
    _pier(-3.4, -0.6, 7)

    for i in range(11):
        a = 2.4 + i * 0.77
        rx = LAKE[0] + math.cos(a) * (LAKE_R + 1.1 + noise2(i, 0.0, 9) * 1.3)
        ry = LAKE[1] + math.sin(a) * (LAKE_R * 0.86 + noise2(i, 3.0, 9))
        icosphere("rock%d" % i, "stone", 0.30 + noise2(i, 7.0, 2) * 0.55,
                  (rx, ry, _grove_height(rx, ry) + 0.1), subdiv=1, squash=0.6)

    # Reeds at the near shore, where a wallpaper wants something close and
    # vertical to sit in front of everything else.
    for i in range(34):
        rx = -6.0 + noise2(i, 11.0, 6) * 18.0
        ry = -10.5 + noise2(i, 19.0, 6) * 3.0
        h = 0.9 + noise2(i, 31.0, 6) * 1.5
        r = prism("reed%d" % i, "foliage", 0.075, 0.02, h,
                  (rx, ry, _grove_height(rx, ry)), sides=4)
        r.rotation_euler = (noise2(i, 5.0, 8) * 0.3 - 0.15,
                            noise2(i, 9.0, 8) * 0.3 - 0.15, 0.0)


# ---------------------------------------------------------------------- mare

CRATERS = [(-7.5, 4.0, 4.2, 1.0), (6.0, 6.5, 3.0, 0.75), (-2.0, -6.0, 2.4, 0.5),
           (11.0, -1.5, 3.6, 0.9), (-12.0, -3.0, 2.8, 0.6)]


def _mare_height(x, y):
    base = fbm(x * 0.07 + 3.0, y * 0.07, 3, seed=11) * 1.1 - 0.4
    for cx, cy, cr, depth in CRATERS:
        d = math.sqrt((x - cx) ** 2 + (y - cy) ** 2)
        # A crater is a bowl with a raised lip, and the lip is what makes it
        # read as an impact rather than as a dent.
        base -= depth * 1.5 * (1.0 - smoothstep(0.0, cr, d))
        base += depth * 0.55 * (smoothstep(cr * 0.72, cr, d) - smoothstep(cr, cr * 1.5, d))
    base += 4.2 * smoothstep(10.0, 16.0, y)
    return base


def _rocket(x, y):
    z = _mare_height(x, y)
    prism("hull", "hull", 1.05, 0.92, 4.6, (x, y, z + 0.35), sides=12)
    prism("collar", "ember", 1.1, 1.05, 0.42, (x, y, z + 2.6), sides=12)
    prism("nose", "hull", 0.92, 0.04, 2.1, (x, y, z + 4.95), sides=12)
    prism("skirt", "ember", 0.86, 1.12, 0.7, (x, y, z + 0.0), sides=12)
    for i in range(3):
        a = math.pi * 2.0 * i / 3.0
        fin = box("fin%d" % i, "ember", (0.16, 2.0, 2.3),
                  (x + math.cos(a) * 1.25, y + math.sin(a) * 1.25, z + 1.05))
        fin.rotation_euler = (0.0, 0.0, a + math.pi * 0.5)
    for i in range(3):
        a = math.pi * 2.0 * i / 3.0 + 0.5
        leg = prism("leg%d" % i, "hull", 0.11, 0.09, 2.1,
                    (x + math.cos(a) * 1.5, y + math.sin(a) * 1.5, z - 0.1), sides=5)
        leg.rotation_euler = (math.sin(a) * 0.42, -math.cos(a) * 0.42, 0.0)
    prism("port", "ore", 0.33, 0.33, 0.1, (x, y - 1.0, z + 3.0), sides=10)


def _ore(name, x, y, scale, count, seed):
    """A cluster of shards, not a lump.

    The shards are prisms tapering to a point with a low side count, so each
    catches the key light on one facet and loses it on the next -- which at
    this resolution is the only way something reads as faceted and bright
    rather than as a coloured blob.
    """
    z = _mare_height(x, y)
    icosphere("%s_base" % name, "rock", scale * 1.15, (x, y, z - scale * 0.5),
              subdiv=1, squash=0.55)
    for i in range(count):
        a = 2.0 * math.pi * i / count + seed
        rr = scale * (0.25 + 0.5 * noise2(i, seed, 13))
        h = scale * (1.3 + 1.7 * noise2(i, seed + 5.0, 13))
        sh = prism("%s_shard%d" % (name, i), "ore", scale * 0.26, 0.015, h,
                   (x + math.cos(a) * rr, y + math.sin(a) * rr, z - scale * 0.2),
                   sides=5, twist=a)
        tilt = 0.30 + noise2(i, seed + 9.0, 13) * 0.45
        sh.rotation_euler = (math.sin(a) * tilt, -math.cos(a) * tilt, 0.0)


def build_mare():
    grid("regolith", "regolith", 120, 108, 200, 180, _mare_height)
    box("bedrock", "rock", (120, 108, 18), (0, 0, -12.5))
    _rocket(1.0, 1.5)
    _ore("ore_a", -6.2, -3.2, 1.25, 7, 1.0)
    _ore("ore_b", 8.4, -2.0, 0.95, 6, 3.0)

    for i in range(22):
        rx = -18.0 + noise2(i, 2.0, 21) * 36.0
        ry = -12.0 + noise2(i, 8.0, 21) * 24.0
        if abs(rx - 1.0) < 4.0 and abs(ry - 1.5) < 4.0:
            continue
        s = 0.25 + noise2(i, 14.0, 21) * 0.95
        r = icosphere("rock%d" % i, "rock", s,
                      (rx, ry, _mare_height(rx, ry) + s * 0.25),
                      subdiv=1, squash=0.6)
        r.rotation_euler = (noise2(i, 3.0, 7), noise2(i, 6.0, 7), noise2(i, 9.0, 7))


SCENES = {"grove": build_grove, "mare": build_mare}
