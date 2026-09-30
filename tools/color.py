"""Colour maths for the look: sRGB in, Oklab for anything that compares.

Nearest-colour in plain RGB is the classic way to ruin a palette snap. It
measures a distance the eye does not have, so it will happily pull a mid green
onto a blue that is numerically close and visibly wrong -- and in pixel art,
where one wrong pixel is a visible defect, that is not a rounding error.
Oklab is perceptually uniform enough that nearest-in-Oklab is nearest-to-look,
and it is about twenty lines of arithmetic.
"""

from math import copysign


def _to_linear(c):
    c /= 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def _from_linear(c):
    c = 12.92 * c if c <= 0.0031308 else 1.055 * (c ** (1 / 2.4)) - 0.055
    return max(0, min(255, int(round(c * 255))))


def _cbrt(x):
    return copysign(abs(x) ** (1 / 3), x)


def srgb_to_oklab(rgb):
    r, g, b = (_to_linear(v) for v in rgb[:3])
    l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
    m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
    s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
    l_, m_, s_ = _cbrt(l), _cbrt(m), _cbrt(s)
    return (0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_,
            1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_,
            0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_)


def oklab_to_srgb(lab):
    L, a, b = lab
    l_ = L + 0.3963377774 * a + 0.2158037573 * b
    m_ = L - 0.1055613458 * a - 0.0638541728 * b
    s_ = L - 0.0894841775 * a - 1.2914855480 * b
    l, m, s = l_ ** 3, m_ ** 3, s_ ** 3
    return (_from_linear(+4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
            _from_linear(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
            _from_linear(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))


def luma(rgb):
    """Oklab L. The one number to sort a ramp by."""
    return srgb_to_oklab(rgb)[0]


class Matcher:
    """Nearest palette entry, with the answers remembered.

    A 320x180 frame is 57600 lookups against a 32-entry palette. The cache
    turns that into one lookup per distinct colour, which for a quantized
    render is a few hundred.
    """

    def __init__(self, palette):
        self.palette = [tuple(c) for c in palette]
        self._lab = [srgb_to_oklab(c) for c in self.palette]
        self._cache = {}

    def nearest_index(self, rgb):
        key = rgb[:3]
        hit = self._cache.get(key)
        if hit is not None:
            return hit
        L, A, B = srgb_to_oklab(key)
        best = 0
        bestd = None
        for i, (l, a, b) in enumerate(self._lab):
            d = (L - l) ** 2 + (A - a) ** 2 + (B - b) ** 2
            if bestd is None or d < bestd:
                best, bestd = i, d
        self._cache[key] = best
        return best

    def nearest(self, rgb):
        return self.palette[self.nearest_index(rgb)]

    def distance(self, rgb):
        """Oklab distance to the nearest entry. 0 means already on-palette."""
        lab = srgb_to_oklab(rgb[:3])
        l, a, b = self._lab[self.nearest_index(rgb)]
        return ((lab[0] - l) ** 2 + (lab[1] - a) ** 2 + (lab[2] - b) ** 2) ** 0.5
