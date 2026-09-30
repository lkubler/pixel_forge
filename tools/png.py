"""PNG in and out, standard library only.

Deliberately no Pillow. Two reasons: this has to run inside Blender's bundled
Python, which ships numpy but no PIL, and a pipeline that needs `pip install`
before it can check a file is a pipeline nobody runs.

Everything downstream works on one shape: an Image holding RGBA8, row-major,
four bytes per pixel. 16-bit input is truncated to 8 on the way in -- the
palette snap that follows throws away far more than that ever could.
"""

import struct
import zlib

_SAMPLES = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}


class Image:
    __slots__ = ("w", "h", "px")

    def __init__(self, w, h, px=None):
        self.w = w
        self.h = h
        self.px = px if px is not None else bytearray(w * h * 4)

    def get(self, x, y):
        i = (y * self.w + x) * 4
        return tuple(self.px[i:i + 4])

    def set(self, x, y, rgba):
        i = (y * self.w + x) * 4
        self.px[i:i + 4] = bytes(rgba)

    def copy(self):
        return Image(self.w, self.h, bytearray(self.px))

    def __repr__(self):
        return "Image(%dx%d)" % (self.w, self.h)


def _unfilter(raw, w, h, bpp, stride):
    """Undo the per-scanline filters. bpp is bytes per pixel, rounded up."""
    out = bytearray(h * stride)
    prev = bytearray(stride)
    pos = 0
    for y in range(h):
        ft = raw[pos]
        pos += 1
        line = bytearray(raw[pos:pos + stride])
        pos += stride
        if ft == 1:
            for i in range(bpp, stride):
                line[i] = (line[i] + line[i - bpp]) & 0xFF
        elif ft == 2:
            for i in range(stride):
                line[i] = (line[i] + prev[i]) & 0xFF
        elif ft == 3:
            for i in range(stride):
                a = line[i - bpp] if i >= bpp else 0
                line[i] = (line[i] + ((a + prev[i]) >> 1)) & 0xFF
        elif ft == 4:
            for i in range(stride):
                a = line[i - bpp] if i >= bpp else 0
                b = prev[i]
                c = prev[i - bpp] if i >= bpp else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[i] = (line[i] + pr) & 0xFF
        elif ft != 0:
            raise ValueError("unknown PNG filter type %d on row %d" % (ft, y))
        out[y * stride:(y + 1) * stride] = line
        prev = line
    return out


def _bits(line, depth, count):
    """Pull `count` samples of `depth` bits out of one unfiltered scanline."""
    vals = []
    if depth == 8:
        return list(line[:count])
    per = 8 // depth
    mask = (1 << depth) - 1
    for i in range(count):
        byte = line[i // per]
        shift = 8 - depth * (i % per + 1)
        vals.append((byte >> shift) & mask)
    return vals


def read(path, keep16=False):
    """keep16 matters only for depth.

    Blender writes its Z pass as a 16-bit greyscale PNG. Truncated to 8 bits
    that is one depth step per 1/256 of the camera range -- coarser than the
    edge threshold the outline pass wants to test against, so every outline
    decision would be made on rounding noise. With keep16 a 16-bit grey file
    comes back packed high-byte-in-R, low-byte-in-G, which is the same layout
    the bake uses for depth anyway, so one reader serves both.
    """
    with open(path, "rb") as f:
        data = f.read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("%s is not a PNG" % path)

    pos = 8
    ihdr = None
    plte = None
    trns = None
    idat = bytearray()
    while pos < len(data):
        (length,) = struct.unpack(">I", data[pos:pos + 4])
        kind = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if kind == b"IHDR":
            ihdr = struct.unpack(">IIBBBBB", body)
        elif kind == b"PLTE":
            plte = body
        elif kind == b"tRNS":
            trns = body
        elif kind == b"IDAT":
            idat += body
        elif kind == b"IEND":
            break

    w, h, depth, ctype, comp, filt, interlace = ihdr
    if interlace:
        raise ValueError("%s is interlaced; re-export it without Adam7" % path)
    if ctype not in _SAMPLES:
        raise ValueError("%s has unsupported colour type %d" % (path, ctype))
    if ctype == 3 and plte is None:
        raise ValueError("%s is indexed but carries no PLTE" % path)

    samples = _SAMPLES[ctype]
    stride = (w * samples * depth + 7) // 8
    bpp = max(1, (samples * depth) // 8)
    raw = _unfilter(zlib.decompress(bytes(idat)), w, h, bpp, stride)

    img = Image(w, h)
    step = depth // 8 if depth >= 8 else 0
    for y in range(h):
        line = raw[y * stride:(y + 1) * stride]
        if depth == 16:
            if keep16 and ctype == 0:
                # high byte -> R, low byte -> G, so 16 bits survive in RGBA8
                for x in range(w):
                    img.px[(y * w + x) * 4:(y * w + x) * 4 + 4] = bytes(
                        (line[x * 2], line[x * 2 + 1], 0, 255))
                continue
            # Keep the high byte of each sample, drop the low one.
            vals = [line[i] for i in range(0, w * samples * 2, 2)]
        elif depth == 8:
            vals = line
        else:
            vals = _bits(line, depth, w * samples)
        o = y * w * 4
        for x in range(w):
            s = x * samples
            if ctype == 0:
                g = vals[s]
                img.px[o:o + 4] = bytes((g, g, g, 255))
            elif ctype == 2:
                img.px[o:o + 4] = bytes((vals[s], vals[s + 1], vals[s + 2], 255))
            elif ctype == 3:
                idx = vals[s]
                p = idx * 3
                a = trns[idx] if trns and idx < len(trns) else 255
                img.px[o:o + 4] = bytes((plte[p], plte[p + 1], plte[p + 2], a))
            elif ctype == 4:
                g = vals[s]
                img.px[o:o + 4] = bytes((g, g, g, vals[s + 1]))
            else:
                img.px[o:o + 4] = bytes(vals[s:s + 4])
            o += 4
    return img


def write(path, img):
    """RGBA8, filter 0, one IDAT. Small files, and nothing to get wrong."""
    rows = bytearray()
    stride = img.w * 4
    for y in range(img.h):
        rows.append(0)
        rows += img.px[y * stride:(y + 1) * stride]

    def chunk(kind, body):
        return (struct.pack(">I", len(body)) + kind + body
                + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF))

    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n")
        f.write(chunk(b"IHDR", struct.pack(">IIBBBBB", img.w, img.h, 8, 6, 0, 0, 0)))
        f.write(chunk(b"IDAT", zlib.compress(bytes(rows), 9)))
        f.write(chunk(b"IEND", b""))
