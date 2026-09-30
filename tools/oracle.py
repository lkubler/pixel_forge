#!/usr/bin/env python3
"""Does the shader agree with the reference implementation?

The look is written twice: once in tools/quantize.py, which is testable and
slow, and once in shaders/pixel_post.gdshader, which is fast and runs on a GPU
where nothing can be asserted about it. Two implementations of one rule drift,
and drift here is invisible -- both halves keep producing plausible pixel art,
just not the SAME pixel art, and the day that matters is the day a baked
reference frame stops matching the game.

Given the lit frame (debug 5) and the shader's own output, this runs the lit
frame through the python chain and reports how many pixels agree.

A handful of disagreements is expected and is not drift: the posterize step
rounds at band boundaries, the GPU rounds in float and the reference rounds an
8-bit screenshot, so pixels sitting exactly on a boundary can fall either way.
Whole regions disagreeing is drift.
"""

import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import png
import quantize

THRESHOLD = 0.995


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--look", default="look/default.json")
    ap.add_argument("--lit", required=True, help="the unquantized frame (debug 5)")
    ap.add_argument("--gpu", required=True, help="the shader's output, outlines off")
    args = ap.parse_args()

    look = quantize.load_look(args.look)
    look["render"]["supersample"] = 1      # the captured frame is already 1:1
    look["outline"]["enabled"] = False     # compare the SNAP, not the outline
    look.pop("atmosphere", None)           # needs depth; the frame has none

    cpu = quantize.process(look, png.read(args.lit))
    gpu = png.read(args.gpu)
    if (cpu.w, cpu.h) != (gpu.w, gpu.h):
        sys.exit("size mismatch: reference %dx%d, shader %dx%d"
                 % (cpu.w, cpu.h, gpu.w, gpu.h))

    n = gpu.w * gpu.h
    same = sum(1 for i in range(0, len(gpu.px), 4) if gpu.px[i:i + 3] == cpu.px[i:i + 3])
    frac = float(same) / n
    print("GLSL vs python reference: %d/%d pixels identical (%.2f%%)" % (same, n, 100.0 * frac))
    if frac < THRESHOLD:
        print("DRIFT: below %.1f%%. The two implementations of the look disagree."
              % (THRESHOLD * 100))
        return 1
    print("ok -- the runtime and the reference implement the same look")
    return 0


if __name__ == "__main__":
    sys.exit(main())
