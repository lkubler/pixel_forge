# What has been run, and what has not

Kept honestly, because half of this repo was written against a machine with no
Blender on it.

## Run, and passing

| what | how it was checked |
|---|---|
| `tools/png.py` read | all 84 PNGs in `greenhouse_idle/sprites`, 84/84 decoded |
| `tools/png.py` write | byte-exact round trip on a 608x880 RGBA sprite |
| `png.read(keep16=)` | synthetic 16-bit greyscale, values `[0, 4096, 32768, 65535]` recovered exactly |
| Oklab conversions | sRGB round trip within 1/255 on black, white and three mid tones |
| `tools/palette.py` | 24,611 colours off real art, reduced to a 32-entry palette |
| `tools/quantize.py` | full chain via `selftest`: 320x180 out, 19 colours, all on-palette |
| outline pass | isolated by disabling it — confirmed the speckle was the depth test, not the snap |
| `tools/normalmap.py` | side-on: world-up → screen-up, camera-facing → +Z. Isometric: world-up → (0, .866, .5), which is 30° |
| `tools/check_look.py` | passes the pipeline's own output; fails hand-drawn art with correct nearest-legal suggestions |
| reserved colours | `#ff00f7` (greenhouse's "held by" anchor) survives the check untouched |

`./check.sh selftest` runs all of the arithmetic half in about 3 seconds and
needs nothing installed.

## Written, never executed

**`blender/bake.py`.** There is no Blender on this machine. It parses, and its
argument handling and error path work, but no render has come out of it. The
things most likely to be wrong, in the order I would check them:

1. **Camera orientation.** `forward_vector` assumes Blender XYZ euler and a
   camera looking down its own -Z, so elevation 0 is `rotation_euler.x = 90°`.
   If the first render is of the floor or the ceiling, it is this.
2. **Sun orientation.** Same convention applied to lamps, and the sign of the
   key light's azimuth is a coin flip until something has been rendered. If
   the light comes from the wrong side, negate `azimuth_deg`.
3. **`ortho_scale`.** Blender applies it to the longer side of the frame. The
   code uses `max(w, h)`, which is right for landscape and untested for
   portrait.
4. **Compositor slot names.** `rl.outputs["Depth"]` is called `Depth` in recent
   Blender and was `Z` in older ones. Cheap to fix, easy to misread as a
   pipeline failure.

**`godot/*.gdshader`.** No Godot project has been made for them. `#include` in
a `.gdshaderinc` needs Godot 4.x, and `hint_screen_texture` needs the post
shader to sit on a `CanvasLayer` above the viewport it reads — see
`godot/README.md`. The Oklab arithmetic in `oklab.gdshaderinc` is a direct
transcription of `tools/color.py`, which is tested, but the transcription
itself is not.

## Known sharp edges

- **The seeded palette is a seed, not a palette.** `greenhouse_32` is median
  cut over `greenhouse_idle`'s art. It is coherent and it is not hand-tuned:
  it has no structured ramps, so a shading band may jump hue between steps.
  Real pixel art palettes are built as ramps — see the roadmap.
- **`posterize_levels` is global.** One band count for the whole frame. A
  scene mixing a large flat wall with a small detailed prop wants different
  values, and there is no way to say so.
- **`quantize.py` is pure Python and not fast.** 320x180 at 3x supersample is
  about 3 seconds. Fine for baking sprites, far too slow for anything per
  frame. Deliberate — the runtime half is the shader.
