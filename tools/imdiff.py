#!/usr/bin/env python3
"""Two frames, and how far apart they are.

Written for the normals-from-depth spike, where the question is not "does this
look plausible" but "is the difference small enough that the pipeline can stop
caring which renderer it is on". A side-by-side screenshot cannot answer that
and a pixel count can.

Three reports, because the three things being compared fail differently:

  --mode colour   a finished frame. What matters is how many pixels are not
                  the same palette entry, because one wrong entry is visible
                  and a one-bit rounding difference is not.
  --mode binary   the edge view, which is black or white. A count of pixels
                  is useless here -- 98% agreement on a frame that is 1.2%
                  outline can mean every outline is wrong. Reports against the
                  marked pixels instead: kept, lost, invented.
  --mode vector   the normals view, where the pixel IS a direction. Reports
                  the angle between them in degrees, which is the only unit
                  that means anything about a normal.

  python3 tools/imdiff.py --a one.png --b two.png --mode colour [--out d.png]
"""

import argparse
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import png


def load_pair(pa, pb):
    a, b = png.read(pa), png.read(pb)
    if (a.w, a.h) != (b.w, b.h):
        sys.exit("size mismatch: %s is %dx%d, %s is %dx%d"
                 % (pa, a.w, a.h, pb, b.w, b.h))
    return a, b


def colour_report(a, b, tol):
    n = a.w * a.h
    same = 0
    near = 0
    worst = 0
    total = 0
    for i in range(0, len(a.px), 4):
        pa, pb = a.px[i:i + 3], b.px[i:i + 3]
        if pa == pb:
            same += 1
            near += 1
            continue
        d = max(abs(x - y) for x, y in zip(pa, pb))
        total += d
        worst = max(worst, d)
        if d <= tol:
            near += 1
    print("identical pixels      %d/%d (%.2f%%)" % (same, n, 100.0 * same / n))
    print("within %d/255          %d/%d (%.2f%%)" % (tol, near, n, 100.0 * near / n))
    print("worst channel delta   %d/255" % worst)
    print("mean delta over all   %.3f/255" % (float(total) / n))
    return float(same) / n


def binary_report(a, b):
    """a is the reference. Marked means any channel above mid."""
    def marked(px, i):
        return px[i] > 127

    both = only_a = only_b = 0
    for i in range(0, len(a.px), 4):
        ma, mb = marked(a.px, i), marked(b.px, i)
        if ma and mb:
            both += 1
        elif ma:
            only_a += 1
        elif mb:
            only_b += 1
    ref = both + only_a
    if ref == 0:
        print("the reference frame marks no pixels at all -- nothing to compare")
        return 0.0
    print("reference marks       %d pixels" % ref)
    print("kept                  %d (%.1f%% of the reference)" % (both, 100.0 * both / ref))
    print("lost                  %d (%.1f%%)" % (only_a, 100.0 * only_a / ref))
    print("invented              %d (%.1f%% of the reference count)"
          % (only_b, 100.0 * only_b / ref))
    # Agreement on the thing being measured, not on the frame. An outline pass
    # that keeps every edge and invents as many again is not 99% correct.
    return float(both) / (ref + only_b)


def vector_report(a, b, background):
    """Each pixel is a normal encoded as n * 0.5 + 0.5."""
    def vec(px, i):
        return tuple((px[i + k] / 255.0) * 2.0 - 1.0 for k in range(3))

    angles = []
    skipped = 0
    for i in range(0, len(a.px), 4):
        va, vb = vec(a.px, i), vec(b.px, i)
        la = math.sqrt(sum(c * c for c in va))
        lb = math.sqrt(sum(c * c for c in vb))
        if la < 0.2 or lb < 0.2:
            # Nothing was written here by one side or the other -- sky, or a
            # fragment the reconstruction had no depth for. Averaging those in
            # would report a difference that is not about normals at all.
            skipped += 1
            continue
        d = sum(x * y for x, y in zip(va, vb)) / (la * lb)
        angles.append(math.degrees(math.acos(max(-1.0, min(1.0, d)))))
    if not angles:
        print("no comparable pixels -- one of the frames has no normals in it")
        return 0.0
    angles.sort()
    n = len(angles)
    print("comparable pixels     %d (%d skipped as empty)" % (n, skipped))
    print("median angle          %.2f deg" % angles[n // 2])
    print("mean angle            %.2f deg" % (sum(angles) / n))
    print("90th percentile       %.2f deg" % angles[int(n * 0.90)])
    print("99th percentile       %.2f deg" % angles[int(n * 0.99)])
    print("worst                 %.2f deg" % angles[-1])
    within = sum(1 for x in angles if x <= background)
    print("within %.0f deg         %d/%d (%.1f%%)"
          % (background, within, n, 100.0 * within / n))
    return float(within) / n


def write_diff(a, b, path, amplify):
    out = png.Image(a.w, a.h)
    for i in range(0, len(a.px), 4):
        d = max(abs(a.px[i + k] - b.px[i + k]) for k in range(3))
        v = min(255, d * amplify)
        out.px[i:i + 4] = bytes((v, v, v, 255))
    png.write(path, out)
    print("diff image            %s (amplified %dx)" % (path, amplify))


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--a", required=True, help="the reference frame")
    ap.add_argument("--b", required=True, help="the frame being judged")
    ap.add_argument("--mode", default="colour", choices=["colour", "binary", "vector"])
    ap.add_argument("--tol", type=int, default=2, help="colour: channel delta still counted as near")
    ap.add_argument("--degrees", type=float, default=5.0, help="vector: angle still counted as agreeing")
    ap.add_argument("--out", help="write an amplified difference image here")
    ap.add_argument("--amplify", type=int, default=8)
    ap.add_argument("--pass-at", type=float, default=None,
                    help="exit nonzero if the agreement fraction is below this")
    ap.add_argument("--label", default=None)
    args = ap.parse_args()

    a, b = load_pair(args.a, args.b)
    if args.label:
        print("== %s ==" % args.label)
    print("%s  vs  %s   (%dx%d)" % (os.path.basename(args.a), os.path.basename(args.b), a.w, a.h))
    if args.mode == "colour":
        frac = colour_report(a, b, args.tol)
    elif args.mode == "binary":
        frac = binary_report(a, b)
    else:
        frac = vector_report(a, b, args.degrees)
    if args.out:
        write_diff(a, b, args.out, args.amplify)
    if args.pass_at is not None and frac < args.pass_at:
        print("BELOW THRESHOLD: %.4f < %.4f" % (frac, args.pass_at))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
