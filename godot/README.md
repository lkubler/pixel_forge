# The runtime half

Two shaders, and the split between them is the whole design.

## Why not one shader

The tempting version puts the palette snap on each sprite. It does not work.
Canvas lights **add**: a sprite under two lights is the sum of two
contributions, and the sum of two on-palette colours is not on the palette.
Quantizing per-sprite produces art that leaves its own palette as soon as two
lights overlap, and the failure is subtle enough to survive to release.

So: `pixel_lit_2d.gdshader` lights, `palette_post.gdshader` quantizes, once,
after everything is composited. Same order as `tools/quantize.py` — snap last.

## Setting it up

```
Main (Node2D)
└── SubViewportContainer          stretch = on, texture_filter = Nearest
    └── SubViewport               size = 320x180  (the authoring frame)
        └── World (Node2D)        the game. Sprites use pixel_lit_2d
            ├── Sprite2D          texture = shed.png, normal_tex = shed_n.png
            └── PointLight2D
    CanvasLayer                   above the viewport
    └── ColorRect                 full rect, material = palette_post
```

The container's scale must be a **whole number**. A 320x180 viewport on a
1280x720 window is 4x and correct; on a 1366x768 window it is 4.27x, and every
pixel in the frame becomes an uneven smear of neighbours. Letterbox to the
nearest integer instead — `greenhouse_idle`'s own notes record this trap
costing a redraw when a watering can got scaled 0.67x and the next drawing was
then sized by eye against it.

## Wiring the shaders

`pixel_lit_2d.gdshader` on each baked sprite:

- `normal_tex` — the output of `tools/normalmap.py`, **not** the raw Blender
  normal pass. Blender's is world space; a 2D light needs camera space.
- import both textures with filter **Nearest** and mipmaps **off**.

`palette_post.gdshader` on the full-rect ColorRect:

- `palette_tex` — `look/palettes/<name>_lut.png`, the Nx1 texture from
  `palette.py --lut`. Import it Nearest, and untick **Fix Alpha Border** or the
  importer will quietly alter edge texels.
- `palette_size` — must match the LUT's width. GLSL cannot ask the texture, so
  a mismatch silently ignores the tail of the palette.
- `posterize_levels` — keep it equal to `look/default.json`'s value, or the
  runtime and the bake will band differently and sprites will not sit in their
  own scenes.
