# pixel_forge

A Godot 4 render pipeline that makes a **3D game look like pixel art**, in real
time. Build in 3D — real geometry, real lights, real shadows, real collision —
and photograph it through a fixed look on the way to the screen.

Built after `greenhouse_idle`, where hand-drawn art was the bottleneck.

```
   3D scene ──► rendered at 320x180 ──► pixel_post.gdshader ──► screen
   Forward+     ortho, pixel-snapped     outline  (depth + normals)
   real lights  MSAA/TAA/AA all off      posterize (Oklab bands)
   real shadows                          palette   (nearest in Oklab)
                                         ▲
                                  look/default.json
                    read by the shader, the reference and the checker
```

## What this buys over drawing sprites

- **Coherence by construction.** One palette, one light rig, one set of render
  rules, in one file, applied to everything on screen. `greenhouse_idle`'s 84
  hand-drawn sprites contain **24,611 distinct colours**, 48% of pixels outside
  the top 16 — measured with `./check.sh palette`. Not a criticism of the
  drawings; it is what happens to any hand-drawn set with no palette to answer
  to.
- **Lighting and shadows for free, and correct.** Move a light at runtime and
  every object agrees about where the shade falls. No sprite can do that.
- **Motion that is crisp and still smooth.** The camera snaps to the pixel
  grid, and the sub-pixel remainder is applied to the final blit instead of
  being thrown away. `./check.sh motion` measures it: without the offset only
  **2 of 8** quarter-pixel steps change what is on screen, so the camera
  visibly steps; with it, **8 of 8**.
- **Perspective as a flag.** `--rig isometric` renders the same scene from a
  different camera at a different resolution. Changing your mind about the
  camera stops costing a redraw.
- **Per-asset art direction.** Outlines are enabled per object, at runtime, via
  a render layer — `PixelPost.set_outlined(node, false)`. A distant backdrop
  can opt out of an outline that would drag it forward.
- **Surface detail with no UVs.** `pixel_surface.gdshader` projects procedural
  patterns from world space at a texel density locked to the pixel grid, so
  one texel is one screen pixel and stays there. A surface is a primitive plus
  a material name from `look/materials.json` -- grass, brick, planks, plates,
  thatch. Nothing is unwrapped, nothing is imported, and mortar lines come out
  exactly one pixel wide.
- **Motion that reads as drawn, not simulated.** Everything that moves reads
  `PixelClock` instead of `delta`, so motion happens in 12 visible steps a
  second rather than 60 invisible ones. `./check.sh anim` measures it: one
  second of motion produces **60** distinct frames with the clock off and
  **13** with it on. Smooth motion reads as three-dimensional however good the
  individual frames are, and this is probably a bigger stylistic lever than
  any of the colour work.
- **Water, on both grids.** `pixel_water.gdshader` reads the depth buffer to
  get shallow-to-deep colour and a foam line along every shore for free,
  ripples and refracts in whole texels, and drifts on the stepped clock so it
  never slides. Authored as a volume, so one material covers the top face a
  tilted camera looks down on and the vertical cross-section a side-on game
  cuts through. About 0.56 ms.
- **One knob for how pixely the game is.** `authoring.scale` multiplies the
  pixel density and the frame together, so the camera frames the same world
  and only the number of pixels describing it changes. `./check.sh scales`
  renders 0.5x, 1x and 2x side by side at matched display size.
- **A look that outlives the game.** `look/default.json` is not a project
  asset. Two games sharing it look related with no asset in common.

## Two hard constraints

**Forward+ only.** `hint_normal_roughness_texture` does not compile under the
Mobile or Compatibility renderers — it resolves to a buffer they never write.
Without normals there is no crease detection, so outlines degrade to silhouette
only. `greenhouse_idle` runs on GL Compatibility; this cannot.

**The post-process must be a spatial shader on a full-screen quad**, not a
`canvas_item` shader on a `ColorRect`. Depth and normals exist only in the 3D
pass. A 2D shader can quantize but can never draw an outline.

## What it costs

Measured on an M5, Metal, Forward+, with `./check.sh bench`.

| | 320x180 | 1920x1080 |
|---|---|---|
| whole frame, everything on | **2.54 ms** (394 fps) | 2.65 ms (378 fps) |
| the look (quantize + outline + mask) | below the noise floor | 0.79 ms |
| mask viewport, 6 objects | +0.70 ms | |
| mask viewport, 1200 objects | +1.51 ms | |

At the resolution this is built for, the entire look is unmeasurable against
frame-to-frame noise, and a whole frame uses about 15% of a 60fps budget.

The one thing that scales badly is the palette search — a loop over every entry,
per pixel. Precomputing the palette in Oklab on the CPU instead of converting
all 32 entries inside the loop cut the look's cost at 1080p from 2.37ms to
0.79ms, **3x**, with no change to the output: the oracle check still reports
99.92%. The remaining cost is proportional to palette size and to pixels, so a
much larger palette at a much higher resolution is the case to re-measure.

The mask viewport re-renders the scene, so its cost follows geometry rather
than pixels. 1200 extra objects roughly doubled it, which is survivable but is
the number to watch in a real level.

## Two showcase scenes

```sh
./check.sh view grove     # open it in a window and look at it
./check.sh view mare
./check.sh showcase       # rebuild both and write renders/
```

`view` opens the scene under **its own look** and holds the window open, with
the same keys as the demo. `showcase` rebuilds the geometry in Blender,
renders both, checks each against the palette it was authored for, and writes
`renders/grove.png`, `renders/mare.png` and a side-by-side `renders/showcase.png`.

**grove** — golden hour on a lake. Built on one complementary pair, warm gold
against cool teal, because a palette with an argument in it reads as designed
and a palette of pleasant greens reads as a screenshot.

**mare** — a cold body lit by a cold star. The shadow and light hues are both
cool, violet down and cyan up, which is what makes it read as not-Earth before
a single object is recognised. The only warm thing in the whole palette is the
rocket, so the eye goes there and stays.

They share every line of code and every shader. The entire difference is two
look files, two ramp specs and two material libraries — which is the claim the
whole repo is built on, now with something to point at.

The geometry is generated by `blender/scenes.py` and exported as glTF carrying
**no materials at all, only names**. Every object is called `thing__material`;
the Godot side splits on the double underscore and looks the rest up in the
library. No UVs, no textures, nothing to re-export when the art direction
changes.

## Using it

```sh
./check.sh run                     # play the demo, and LOOK at it -- the
                                   #   window stays open:
                                   #   1-6 debug views   R rig      O outlines
                                   #   Q quantize        S snap     P sub-pixel
                                   #   arrows pan        Esc quit
./check.sh shot /tmp/a.png         # a picture of it, checked against the look
./check.sh shot /tmp/a.png --rig isometric
./check.sh rigs                    # every rig, ONE window, one contact sheet
./check.sh bench                   # what the look costs, pass by pass
./check.sh bench --res 1920x1080   # ...where the per-pixel cost is visible
./check.sh motion                  # does sub-pixel offset actually do anything
./check.sh anim                    # does the stepped clock actually step
./check.sh debug edges             # what the outline pass is finding
./check.sh debug mask              # which objects are allowed one
./check.sh oracle                  # does the GLSL still agree with the python
./check.sh zoom /tmp/a.png 160 60 100 70    # look at a detail, nearest-neighbour
```

`./check.sh debug` is the one to reach for when a frame looks wrong. An outline
that fails to appear has four candidate causes — no depth, no normals, no mask,
or a threshold — and each view rules out one of them in one screenshot.

## The look is written twice, on purpose

`tools/quantize.py` and `godot/shaders/pixel_post.gdshader` implement the same
rules in two languages. The Python one is slow and testable; the GLSL one is
fast and runs where nothing can be asserted about it.

`./check.sh oracle` renders the unquantized frame, pushes it through the Python
chain, and diffs the result against the shader's own output. Currently
**99.92% of pixels identical** — the rest are band-boundary rounding, where the
GPU rounds in float and the reference rounds an 8-bit screenshot.

Two implementations of one rule drift, and drift here is invisible: both halves
keep producing plausible pixel art, just not the *same* pixel art. That check
is the only thing standing between you and finding out months later.

## Layout

`HANDOVER.md` is the state of play and what the next run of work is.

| path | what |
|---|---|
| `look/default.json` | the look. Resolution, palette, posterize, outline, light rig |
| `look/rigs/*.json` | camera rigs. `side_on` is the Noita view |
| `look/palettes/*` | palettes as JSON, plus a strip to look at |
| `godot/` | the Godot 4 project: shaders, runtime scripts, demo scene |
| `godot/shaders/pixel_post.gdshader` | the look, applied to the frame |
| `godot/shaders/pixel_surface.gdshader` | texel-locked triplanar surface patterns |
| `godot/shaders/pixel_water.gdshader` | depth-aware water that quantizes itself |
| `look/materials.json` | the material library. Per-game data |
| `look/palettes/*.ramps.json` | the ramp definitions. Per-game art direction |
| `godot/src/pixel_post.gd` | the full-screen quad and the outline mask pass |
| `godot/src/pixel_stage.gd` | the low-res SubViewport and the upscaled blit that carries the sub-pixel offset |
| `godot/src/pixel_clock.gd` | the stepped animation clock, and position snapping |
| `godot/src/pixel_camera.gd` | orthographic, snapped to the pixel grid, keeps the remainder |
| `tools/*.py` | the reference chain and the checkers. Stdlib only, no pip |
| `godot/look/` | **generated** by `./check.sh sync`. Never edit |

Nothing in `tools/` imports outside the standard library — no `pip install`
stands between you and checking a PNG.
