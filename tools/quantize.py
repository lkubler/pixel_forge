#!/usr/bin/env python3
"""Raw render in, pixel art out.

The chain, in the order it has to happen:

  1. downsample   supersampled render -> authoring pixels, alpha-weighted
  2. outline      edges found from depth and normals, AT the final resolution
  3. snap         every colour pulled onto the palette, in Oklab
  4. binarise     alpha becomes 0 or 255, never anything between

Order is not a preference here. Finding outlines before the downsample averages
them into grey mush; snapping before the downsample means averaging on-palette
colours into off-palette ones; binarising first throws away the coverage the
downsample needs to weight by. Each step undoes the next one if moved.

  python3 tools/quantize.py --look look/default.json \
      --diffuse out/raw/shed_diffuse.png \
      --depth   out/raw/shed_depth.png \
      --normal  out/raw/shed_normal.png \
      --out     out/shed.png
"""

import argparse
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import png
from color import Matcher, srgb_to_oklab, oklab_to_srgb

BAYER4 = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]


def hue_shift(lab, cfg):
    """Rotate chroma toward the sky in shadow and the sun in light.

    Must stay identical to pf_hue_shift in godot/shaders/oklab.gdshaderinc.
    Three copies of this look now exist -- here, in GLSL, and in the ramp
    generator that builds the palette it aims at -- and tools/oracle.py is the
    only thing that notices when they stop agreeing.
    """
    strength = float(cfg.get("hue_shift", 0.0))
    boost = float(cfg.get("chroma_boost", 1.0))
    if strength <= 0.0 and boost == 1.0:
        return lab
    L, a, b = lab
    c = math.hypot(a, b)
    if c < 0.0005:
        return lab
    h = math.atan2(b, a)
    t = min(1.0, max(0.0, L))
    target = math.radians(cfg.get("shadow_hue_deg", 278.0) if t < 0.5
                          else cfg.get("light_hue_deg", 82.0))
    amount = strength * abs(2.0 * t - 1.0)
    d = (target - h + math.pi) % (2.0 * math.pi) - math.pi
    h += d * amount
    c *= boost
    return (L, c * math.cos(h), c * math.sin(h))


def load_look(path):
    with open(path) as f:
        look = json.load(f)
    # A SYNCED look carries its palette inline, because the copy that ships
    # next to the runtime cannot reach back to the palette file one directory
    # above the Godot project -- and the addon's default look is a synced one.
    # Preferring the inlined colours is also the stricter reading: they are
    # what the shader is actually using.
    colors = look["quantize"].get("palette_colors")
    ramps = look["quantize"].get("palette_ramps")
    if colors is None:
        pal_ref = look["quantize"]["palette"]
        pal_path = pal_ref if os.path.isabs(pal_ref) else os.path.join(
            os.path.dirname(os.path.abspath(path)), pal_ref)
        with open(pal_path) as f:
            pal = json.load(f)
        colors = pal["colors"]
        # The ramps come from the same two places the colours do: inlined by
        # sync_look for the runtime copy, or still in the palette file for the
        # source one. Resolving only the colours here is what made the pairing
        # check report that a palette had no ramps when it plainly did.
        if ramps is None:
            ramps = pal.get("ramps")
    look["_palette"] = [tuple(int(h.lstrip("#")[i:i + 2], 16) for i in (0, 2, 4))
                        for h in colors]
    look["_ramps"] = ramps or []
    return look


def downsample(img, factor):
    """Box filter, weighting colour by alpha.

    The alpha weighting is the whole reason this is not three lines. Averaging
    RGB straight across a block that is half transparent mixes in whatever
    colour the renderer happened to leave in the transparent pixels -- usually
    black -- and every sprite comes out with a dark fringe that looks like a
    deliberate outline until you try to put it on a light background.
    """
    if factor <= 1:
        return img.copy()
    w, h = img.w // factor, img.h // factor
    out = png.Image(w, h)
    for y in range(h):
        for x in range(w):
            r = g = b = a = 0
            for sy in range(factor):
                row = ((y * factor + sy) * img.w + x * factor) * 4
                for sx in range(factor):
                    i = row + sx * 4
                    av = img.px[i + 3]
                    r += img.px[i] * av
                    g += img.px[i + 1] * av
                    b += img.px[i + 2] * av
                    a += av
            if a:
                out.set(x, y, (r // a, g // a, b // a, a // (factor * factor)))
    return out


def read_depth(img, x, y):
    """Depth packed 16-bit across R (high) and G (low) by the bake."""
    i = (y * img.w + x) * 4
    return (img.px[i] * 256 + img.px[i + 1]) / 65535.0


def read_normal(img, x, y):
    i = (y * img.w + x) * 4
    return tuple(v / 127.5 - 1.0 for v in img.px[i:i + 3])


def find_edges(depth, normal, cfg, w, h):
    """Pixels that sit on a silhouette or a crease.

    Only forward differences against the right and lower neighbour, so an edge
    is marked once, on the nearer side of the step. Checking all four
    neighbours draws every outline two pixels thick, which at 32px a tile is
    the difference between a drawing and a smudge.

    The depth threshold is divided by how square-on the surface faces the
    camera. A bare depth difference is not a measure of anything: on a surface
    slanting away, neighbouring pixels are genuinely far apart in depth without
    there being any edge there, so a fixed threshold fires all over every
    curved object and the result is speckle, not an outline. Scaling by the
    normal's z asks the question that was actually meant -- is this step bigger
    than the surface itself could account for.
    """
    dt = cfg.get("depth_threshold", 0.004)
    nt = cfg.get("normal_threshold", 0.55)
    edges = set()
    for y in range(h):
        for x in range(w):
            for dx, dy in ((1, 0), (0, 1)):
                nx, ny = x + dx, y + dy
                if nx >= w or ny >= h:
                    continue
                if depth is not None:
                    d0, d1 = read_depth(depth, x, y), read_depth(depth, nx, ny)
                    slope = 1.0
                    if normal is not None:
                        slope = max(0.06, abs(read_normal(normal, x, y)[2]))
                    if abs(d0 - d1) > dt / slope:
                        edges.add((x, y) if d0 < d1 else (nx, ny))
                        continue
                if normal is not None:
                    a, b = read_normal(normal, x, y), read_normal(normal, nx, ny)
                    if sum(p * q for p, q in zip(a, b)) < nt:
                        edges.add((x, y))
    return edges


def snap(img, matcher, look, edges=()):
    """Every opaque pixel onto the palette; edge pixels a step darker first."""
    q = look["quantize"]
    thr = q.get("alpha_threshold", 128)
    dither = q.get("dither", "none")
    strength = q.get("dither_strength", 0.25)
    bands = q.get("posterize_levels", 0)
    prange = q.get("posterize_range", [0.0, 1.0])
    stylize = look.get("stylize", {})
    darken = look.get("outline", {}).get("darken_L", 0.18)
    reserved = {tuple(int(h.lstrip("#")[i:i + 2], 16) for i in (0, 2, 4))
                for h in q.get("reserved", [])}
    edges = set(edges)

    out = png.Image(img.w, img.h)
    for y in range(img.h):
        for x in range(img.w):
            i = (y * img.w + x) * 4
            if img.px[i + 3] < thr:
                continue
            rgb = (img.px[i], img.px[i + 1], img.px[i + 2])
            if rgb in reserved:
                out.px[i:i + 4] = bytes(rgb + (255,))
                continue
            if bands or stylize or (x, y) in edges or dither == "bayer4":
                L, A, B = hue_shift(srgb_to_oklab(rgb), stylize)
                if dither == "bayer4":
                    L += (BAYER4[y & 3][x & 3] / 15.0 - 0.5) * strength / max(1, bands)
                if bands:
                    # Cut the shading into flat bands BEFORE matching. Free
                    # nearest-match across a smooth gradient is chaotic: two
                    # neighbouring pixels a hair apart in lightness fall either
                    # side of a decision boundary and land on different palette
                    # entries, so a sphere comes out speckled rather than
                    # shaded. Banding first makes neighbours agree, and agreeing
                    # neighbours are what "crisp" actually means.
                    #
                    # Spent across the range the image occupies, not across all
                    # possible lightness -- see _range_note in the look file.
                    lo, hi = prange[0], max(prange[1], prange[0] + 0.001)
                    t = min(1.0, max(0.0, (L - lo) / (hi - lo)))
                    L = lo + (round(t * bands) / bands) * (hi - lo)
                if (x, y) in edges:
                    L = max(0.0, L - darken)
                rgb = oklab_to_srgb((L, A, B))
            c = matcher.nearest(rgb)
            out.px[i:i + 4] = bytes((c[0], c[1], c[2], 255))
    return out


def process(look, diffuse, depth=None, normal=None):
    ss = look["render"].get("supersample", 1)
    img = downsample(diffuse, ss)
    if depth is not None and depth.w != img.w:
        depth = downsample(depth, ss)
    if normal is not None and normal.w != img.w:
        normal = downsample(normal, ss)

    edges = ()
    oc = look.get("outline", {})
    if oc.get("enabled") and (depth is not None or normal is not None):
        edges = find_edges(depth, normal, oc, img.w, img.h)

    return snap(img, Matcher(look["_palette"]), look, edges)


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--look", default="look/default.json")
    ap.add_argument("--diffuse", required=True)
    ap.add_argument("--depth")
    ap.add_argument("--normal")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    look = load_look(args.look)
    result = process(look,
                     png.read(args.diffuse),
                     png.read(args.depth, keep16=True) if args.depth else None,
                     png.read(args.normal) if args.normal else None)
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    png.write(args.out, result)
    print("%s  %dx%d  palette %d" % (args.out, result.w, result.h, len(look["_palette"])))
    return 0


if __name__ == "__main__":
    sys.exit(main())
