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
- **Shading that stays on one material's ramp.** A material names the run of
  palette entries it shades along, and the post pass snaps within that run
  rather than across the whole palette — so a shading band cannot wander onto
  a neighbouring material's colours, and an outline is one real step down the
  ramp. The id reaches the post pass through the roughness channel of the
  normal buffer, so it costs no extra pass. `./check.sh debug ramps` shows
  which ramp each pixel was snapped within.
- **Outlines that know about the light.** Dark where the form turns away from
  the key light, a bright rim where it catches it, and skipped entirely where
  the picture already separates the two surfaces by more than
  `outline.skip_contrast`. One darkness for every edge is the flattest
  possible choice; `./check.sh debug edges` shows drawn in white and
  deliberately skipped in grey.
- **Light that can change a colour, not just brighten one.** A surface snaps
  within the run of palette entries its material named, so an ordinary warm
  light makes green grass a brighter green and nothing else. A `PixelLight`
  names a RAMP, and that ramp joins the set the post pass always searches -- so
  a torch warms the stone it falls on, using colours the palette already has.
  No light knows about any other, so two overlapping coloured lights simply
  both compete. `PixelSpotLight` is the same thing with a cone.
  `./check.sh torch`.
- **Things that glow.** `emission` on a material makes a surface its own light
  source, landing on the bright end of its own ramp -- a flat shape in the
  lightest entries with no halo, which is how a drawn light source looks. It
  lights nothing but itself, so a glowing lamp is an emissive material plus a
  `PixelLight` beside it; the colour a lamp IS and the colour it CASTS are
  often different and this keeps them separate. `./check.sh emissive`.
- **Contact shading, where lighting cannot reach.** A flat-shaded box has one
  normal per face, so no light at any energy gives a torso volume -- measured,
  a rim light from 1.1 to 16.0 energy moved twelve pixels and then stopped.
  What a pixel artist does instead is darken the neck, the armpit and the gap
  between the legs, which is occlusion and does not care about normals. One or
  two steps down the material's own ramp. `./check.sh contact`.
- **Palette cycling.** The index a pixel snapped to stays put and the colour AT
  it rotates within one ramp, on the stepped clock. The oldest animation
  technique there is, available here because this pipeline is genuinely indexed
  all the way to the last instruction: water, lava and a pulsing rune that move
  without anything moving. `./check.sh cycle`.
- **Highlights as a shape, not a gloss.** Everything here is
  `specular_disabled`, so without this every surface is perfectly matte and wet
  stone, metal and an eye all read the same. A highlight is a step UP the
  material's own ramp -- a hard little shape in a palette colour.
  `./check.sh highlight`.

  All four of these, and the outline, move a palette INDEX rather than a
  colour. That is why they compose instead of fighting: a pixel ends at its
  ramp entry, minus contact, minus an outline, plus a highlight, plus a lit
  rim, clamped to the ramp -- so every combination of them is a colour somebody
  chose, by construction.
- **Levels are ordinary Godot scenes.** `PixelLevel` saves the geometry under
  a stage as a `.tscn` you open and arrange in the editor, and reloads it with
  materials re-applied from the look -- so a level stores what things ARE, and
  the same level under a different palette is a different-looking level with
  nothing re-exported. `./check.sh level` round-trips grove and gets a
  byte-identical frame back.
- **A drawn motif where a projection will not do.** Almost nothing here has
  UVs, but a sign or a face has to be authored rather than generated, so a
  material may name a texture sampled at the model's own UVs. It is quantized
  like everything else: the texture decides which colour a face is, not what
  colours exist.
- **A look that outlives the game.** `look/default.json` is not a project
  asset. Two games sharing it look related with no asset in common.

## Install it in a game

It is a Godot addon. Copy `godot/addons/pixel_forge/` into a project, enable it
in **Project Settings → Plugins**, drop a **PixelStage** node into a scene and
put your 3D world under it as children. Nothing else is copied — the addon
ships its own look, palette, material library and camera rigs, so it produces a
correct frame in a project that contains nothing but the addon.

`./check.sh newproject` is the test of exactly that claim: it builds a
brand-new project in `/tmp`, installs only the addon folder, and checks the
frame that comes out against the addon's own default look.

`godot/addons/pixel_forge/README.md` carries the table of wiring that is not
guessable — eight things that each fail silently, and the reason this is an
addon rather than a folder of files to copy.

## Three hard constraints

**Forward+, for now.** `hint_normal_roughness_texture` does not compile under
the Mobile or Compatibility renderers — it resolves to a buffer they never
write. The addon now ships a Compatibility variant of the post shader that
rebuilds normals from the depth buffer instead, and it compiles and runs; but
interior creases are lost (silhouettes survive almost exactly) and the lit
frame itself still differs between renderers by a mean of 33/255, so a web
build does not yet look like the desktop build. All of it is measured in
`docs/web-export.md`; `./check.sh normals` and `./check.sh compat` reproduce
it.

**The post-process must be a spatial shader on a full-screen quad**, not a
`canvas_item` shader on a `ColorRect`. Depth and normals exist only in the 3D
pass. A 2D shader can quantize but can never draw an outline.

**Everything transparent carries the look itself.** The post quad cannot see a
transparent surface, so each one quantizes and blends itself — four rules, all
of which fail silently. `docs/transparency.md`, and
`shaders/pixel_transparent.gdshaderinc` which carries them as code.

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

The geometry is generated by `blender/scenes.py` and exported as glTF whose
materials carry **nothing but their names**. Each surface's material name is
looked up in the library; a name the library does not have falls back to the
nearest library material by colour. No UVs, no textures, nothing to re-export
when the art direction changes.

## Using it

```sh
./check.sh run                     # play the demo, and LOOK at it -- the
                                   #   window stays open:
                                   #   1-7 debug views   R rig      O outlines
                                   #   Q quantize        S snap     P sub-pixel
                                   #   T steps           arrows pan Esc quit
                                   #   [ ] elevation     - = camera target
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
./check.sh pairing                 # does each look aim at colours it HAS
./check.sh character               # the one asset with a skeleton
./check.sh level                   # a level survives a save and reload
./check.sh texture                 # the authored-image path reaches the frame
./check.sh slots                   # one object, several material slots
./check.sh selftest                # the reference chain alone, no GPU needed
./check.sh defaults                # regenerate the addon's shipped look
./check.sh newproject              # the addon in an EMPTY project, nothing else
./check.sh normals                 # can normals come from depth instead
./check.sh compat                  # how far a web build is from the desktop one
./check.sh horizon grove           # how much sky each camera angle gets
./check.sh zoom /tmp/a.png 160 60 100 70    # look at a detail, nearest-neighbour
```

`./check.sh debug` is the one to reach for when a frame looks wrong. An outline
that fails to appear has four candidate causes — no depth, no normals, no mask,
or a threshold — and each view rules out one of them in one screenshot.

## The look is written twice, on purpose

`tools/quantize.py` and
`godot/addons/pixel_forge/shaders/pixel_post_core.gdshaderinc` implement the
same rules in two languages. The Python one is slow and testable; the GLSL one is
fast and runs where nothing can be asserted about it.

`./check.sh oracle` renders the unquantized frame, pushes it through the Python
chain, and diffs the result against the shader's own output. Currently
**99.59% of pixels identical** — the rest are band-boundary rounding, where the
GPU rounds in float and the reference rounds an 8-bit screenshot, and a
gradient sky puts more pixels near a boundary than a flat one did.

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
| `godot/` | the Godot 4 project: the addon, plus the demo that exercises it |
| `godot/addons/pixel_forge/` | **the addon.** This is the part a game installs |
| `godot/addons/pixel_forge/README.md` | how to use it, and the wiring that is not guessable |
| `godot/addons/pixel_forge/shaders/` | every shader: post, surface, water, and the shared includes |
| `godot/addons/pixel_forge/src/` | PixelStage, PixelMesh, the camera, the clock, the post pass |
| `godot/addons/pixel_forge/defaults/` | the look the addon falls back to, so an empty project works |
| `godot/src/demo.gd` | the measurement harness. Not part of the addon |
| `look/materials.json` | the material library. Per-game data, including how many materials it may hold (`max_materials`) and slot-name `aliases` (docs/modelling.md) |
| `look/palettes/*.ramps.json` | the ramp definitions. Per-game art direction |
| `docs/modelling.md` | how to model for this, for somebody who would rather not be modelling |
| `docs/transparency.md` | the four rules every transparent surface has to follow |
| `docs/web-export.md` | what Compatibility can and cannot do, measured |
| `tools/*.py` | the reference chain and the checkers. Stdlib only, no pip |
| `tools/newproject/` | the empty project `./check.sh newproject` builds |
| `godot/look/` | **generated** by `./check.sh sync`. Never edit |

Nothing in `tools/` imports outside the standard library — no `pip install`
stands between you and checking a PNG.
