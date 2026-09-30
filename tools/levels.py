#!/usr/bin/env python3
"""Where does a frame actually live, in lightness? Pick posterize_range from this.

The posterize step spends a fixed number of flat bands across a range of Oklab
lightness. Choose that range by eye and most of the bands land where the image
is not, which collapses every object onto one or two colours and looks exactly
like a bad palette.

  python3 tools/levels.py /tmp/lit.png        # the UNQUANTIZED frame (debug 5)
"""

import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import png
from color import srgb_to_oklab


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("frame")
    ap.add_argument("--levels", type=int, default=8)
    args = ap.parse_args()

    img = png.read(args.frame)
    ls = sorted(srgb_to_oklab(tuple(img.px[i:i + 3]))[0]
                for i in range(0, len(img.px), 4) if img.px[i + 3])
    n = len(ls)
    lo, hi = ls[n // 50], ls[-n // 50 - 1]      # 2nd and 98th percentile
    print("%s  %dx%d" % (os.path.basename(args.frame), img.w, img.h))
    print("  lightness  min %.3f  p02 %.3f  median %.3f  p98 %.3f  max %.3f"
          % (ls[0], lo, ls[n // 2], hi, ls[-1]))
    print("  across 0..1, %d bands are %.3f wide and this frame spans %.1f of them"
          % (args.levels, 1.0 / args.levels, (hi - lo) * args.levels))
    pad = (hi - lo) * 0.08
    print('  suggested: "posterize_range": [%.2f, %.2f]'
          % (max(0.0, lo - pad), min(1.0, hi + pad)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
