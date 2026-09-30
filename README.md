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
- **Perspective as a flag.** `--rig isometric` renders the same scene from a
  different camera at a different resolution. Changing your mind about the
  camera stops costing a redraw.
- **Per-asset art direction.** Outlines are enabled per object, at runtime, via
  a render layer — `PixelPost.set_outlined(node, false)`. A distant backdrop
  can opt out of an outline that would drag it forward.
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

## Using it

```sh
./check.sh run                     # play the demo
./check.sh shot /tmp/a.png         # a picture of it, checked against the look
./check.sh shot /tmp/a.png --rig isometric
./check.sh rigs                    # every rig, one shot each, all checked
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

| path | what |
|---|---|
| `look/default.json` | the look. Resolution, palette, posterize, outline, light rig |
| `look/rigs/*.json` | camera rigs. `side_on` is the Noita view |
| `look/palettes/*` | palettes as JSON, plus a strip to look at |
| `godot/` | the Godot 4 project: shaders, runtime scripts, demo scene |
| `godot/shaders/pixel_post.gdshader` | the look, applied to the frame |
| `godot/src/pixel_post.gd` | the full-screen quad and the outline mask pass |
| `godot/src/pixel_camera.gd` | orthographic, snapped to the pixel grid |
| `tools/*.py` | the reference chain and the checkers. Stdlib only, no pip |
| `godot/look/` | **generated** by `./check.sh sync`. Never edit |

Nothing in `tools/` imports outside the standard library — no `pip install`
stands between you and checking a PNG.
