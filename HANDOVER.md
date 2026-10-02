# Handover — the state of pixel_forge, and what the next run of work is

Written for the session that continues this one.

**Start here: build a level by hand in Blender.** Everything else waits on it,
and the reason is in the Decisions section — `grove` and `mare` are generated
from a noise function, and every threshold in the look file was tuned against
them, so the art direction has been set by scenes nobody would build. The first
hand-authored level is what the numbers get re-judged against. Nothing blocks
it: `PixelLevel` loads a level as an ordinary `.tscn` and `./check.sh level`
round-trips one byte-exactly.

**Then recalibrate**, against that level and in motion — the list of what to
re-judge is under "The numbers, and what they were judged against" below.

The sweep the previous handover asked for is done, and so is a round of
features. `VERIFY.md` has the measurements. Read `README.md` for what the thing
IS and `docs/modelling.md` before making any art for it — including the asset
pack recipe, which is four lines of JSON and the difference between a KayKit
character arriving as a two-colour blob and arriving whole.

This file is only about what to do next and what not to re-decide.

---

## Where it stands

A real-time render pipeline that makes a 3D Godot game look like pixel art,
packaged as a Godot addon. The hard rendering problems are solved, it is
installable, and it has been driven through two levels of a throwaway demo
built on downloaded asset packs — which is where most of the recent bugs came
from.

**It is ready to start a game on.** Install the addon, enable it, drop a
PixelStage. What it does not give you, by design: collision and physics (it is
a renderer), UI (a per-project decision, below), and a palette — a new game
wants its own ramps via `tools/ramp.py` rather than the showcase's.

Since that was first written it has also had a production sweep and a round of
features. The sweep found that the benchmark had been reporting impossible
numbers, that a colour-space answer measured and written down in four files was
never wired into the code, and that four `assert()` calls were doing data
validation in an addon — which a release export deletes. The features added
lights that can change a colour rather than only brighten it, contact shading,
palette cycling, discrete highlights and emissive surfaces. All of it is in
`VERIFY.md` with its measurements.

- the look — palette ramps, hue rotation, banding, dithering, atmosphere — in
  one file per game, read by the shader, the reference implementation and the
  checker
- texel-locked triplanar surfaces, so a material is a NAME and nothing has UVs
- materials read off glTF **slots**, so one object can carry several colours,
  with nearest-by-colour as the fallback for art from an asset pack
- an authored-image path for motifs that have to be drawn rather than projected
- levels saved and loaded as ordinary `.tscn` scenes
- shading that snaps within a material's own ramp rather than across the whole
  palette
- outlines from depth and normals, enabled per asset through a mask viewport,
  dark into shadow and a bright rim into the light
- a pixel-snapped orthographic camera with the sub-pixel remainder applied to
  the blit, so motion is crisp AND smooth
- a stepped animation clock, 12fps, which is what makes motion read as drawn
- lights that name a ramp, so a torch warms the stone it falls on instead of
  only brightening it; point and spot, plus emissive surfaces
- contact shading, discrete highlights and palette cycling — all of which move
  a palette INDEX rather than a colour, which is why they compose
- depth-aware water that quantizes itself
- two showcase scenes sharing every line of code and differing only in data

`./check.sh` fronts the whole toolbox; `./check.sh oracle` is the one that
matters most, and `./check.sh newproject` is the one that says it is an addon.

What is left is art direction, one genuine research problem (web), and the
sweep.

---

## How it got here, in two passes

The first list is the session that made it an addon and solved the rendering
problems. The second is the sweep. Both are kept because the FINDINGS outlive
the work -- several of these cost a day each and none of them is guessable.

### 1. It is an addon

`godot/addons/pixel_forge/` — `plugin.cfg`, the six runtime scripts, every
shader, and a `defaults/` folder carrying a look, a palette, a material library
and three camera rigs so it works in a project that contains nothing else.

The drop-in model: add a **PixelStage** node, put your 3D world under it as
children, done. It reads the look, builds the SubViewport, the camera and the
lights, moves your children into the render world, and blits the result.
**PixelMesh** is a MeshInstance3D with the material library as a dropdown and
an `outlined` checkbox.

`./check.sh newproject` is the acceptance test and it passes: a brand-new
project in `/tmp` containing three files plus the addon folder renders a
palette-exact 480x270 frame with outlines, flat bands, texel-locked brick, a
cast shadow, and the ground opted out of outlining.

`plugin.gd` checks the project settings the look depends on when the addon is
enabled, and reports what is wrong and why without changing anything.

The nine pieces of non-guessable wiring are tabulated in
`godot/addons/pixel_forge/README.md`. Three of them are new this session and
every one cost real time:

- **include guards, never `#pragma once`.** Godot's shader preprocessor knows
  exactly one pragma. On any other it abandons preprocessing for the whole
  shader, and the error is `Tokenizer: Unknown character '#'` pointing at the
  first directive of the *including* file — a syntax error reported in a file
  with nothing wrong with it.
- **`screen_is_linear` and `albedo_is_linear` are two different questions.**
  Forward+ answers yes to both. Compatibility does not, and not symmetrically.
- **The roughness channel is only free once reflections are off.** It is where
  the ramp id rides, and `specular_disabled` is not enough: reflection blur is
  driven by roughness, so writing an id into it moved the lit frame on 31% of
  pixels until `reflected_light_source` was disabled.

### 2. The web question is answered, and the answer is half yes

Full account and every number in `docs/web-export.md`. In short:

**Normals from depth: solved.** The outline pass no longer needs the
normal-roughness buffer. The reconstruction that works takes five depth taps
and picks, per axis, whichever neighbour is nearer in depth — the obvious
forward-difference version keeps every edge and *invents 699 more*, drawing
every outline twice. The screen-space-derivative version named in the old
handover cannot be used at all: `dFdx` is a property of the fragment quad, not
a function of a coordinate, so it can never report a neighbour's normal, which
is exactly what the outline test needs.

What it costs on flat-shaded geometry: silhouettes come back almost exactly
(93.5% kept, 1.4% spurious), interior creases do not (~20% of all edges lost).
That is structural — a crease is a normal discontinuity across a surface that
is *continuous in depth*, so there is no step for a depth-derived normal to
see. Three defensible options are laid out in the doc; choosing between them is
an art decision nobody has made yet.

**The renderer is not solved.** The post shader is split into a core include
plus two thin variants, and the whole pipeline now *compiles and runs* under
Compatibility — which it could not before. But the frame is not the same frame:
the lit render differs between renderers by a mean of 33/255 *before any look
math runs*, and outlines are not visible in the Compatibility frame at all.
That is a lighting-parity problem, and it is bigger than the normals problem
was. `./check.sh compat` measures it and is expected to fail.

### 3. Transparency is documented properly

`docs/transparency.md`, plus
`godot/addons/pixel_forge/shaders/pixel_transparent.gdshaderinc` carrying the
four rules as code — `pf_screen_read`, `pf_screen_write`, `pf_snap_to_palette`,
`pf_posterize`, `pf_dither`. The post pass and the water shader both use them
now, so there is one implementation of the snap instead of two that could
drift. `pixel_water.gdshader` is referenced throughout as the worked example.

### 4. All four polish items

- **Dithering** is implemented in the shader and verified against the python
  reference: with `dither: bayer4` on both sides the oracle reports 99.50%.
  Off by default. Visibly does what it should — a stippled transition between
  two ramp steps instead of a hard band.
- **A sky backdrop** exists as a mechanism: `light.sky_gradient` in the look
  file drives a procedural sky, and both directional lights are set to
  `SKY_MODE_LIGHT_ONLY` so they do not paint a sun disk into it. It is wired
  into the showcase looks — but see below, because it is not finished.
- **Per-material ramp selection.** A material names the run of palette entries
  it shades along, and the post pass snaps within that run. The id reaches the
  post pass through the roughness channel of the normal buffer, so it costs no
  extra pass — but only after disabling environment reflections, whose blur is
  driven by roughness and which were silently perturbing the lit frame on 31%
  of pixels. An outline is now one real step along the ramp, which is what
  `darken_L = 0.34` was a workaround for.
- **Light-aware outlines.** Dark where the form turns from the key light, a
  bright rim where it catches it, and skipped where the lit frame already
  separates the two surfaces by more than `outline.skip_contrast`.
  `./check.sh debug edges` now shows drawn in white and skipped in grey,
  because an outline deliberately thrown away and an outline the pass failed
  to find are two completely different bugs and looked identical before.

---

### 5. Everything since, in one list

Recorded because several of these were found by building a demo on downloaded
asset packs and throwing it away, and the findings are worth more than the
demo was.

- **Materials come off glTF slots.** One object can carry several colours;
  a surface resolves by its material's NAME, then by nearest colour in Oklab.
  The `thing__material` object-name convention is **gone** — see the decision
  below for why. `./check.sh slots`.
- **An authored-image path**, for motifs that must be drawn rather than
  projected. `look/textures/sign.png`, the `sign` material, `./check.sh
  texture` with a counter-test that fails if switching the texture off changes
  nothing.
- **Per-material band ranges.** `posterize_range` was global; a bright motif
  in a scene banded for darker geometry was clamped away. The ramp lookup
  texture is a per-material profile table now.
- **Levels as ordinary `.tscn` scenes.** `PixelLevel` saves and loads them;
  `./check.sh level` round-trips grove to a byte-identical frame.
- **The sky was rendering in lake and rock colours** — the background carried
  no ramp and fell through to a whole-palette search. Fixed, and
  `./check.sh pairing` now verifies a look only aims at colours its palette
  contains.
- **The addon was shipping a stale look.** `defaults/` is generated and had not
  been regenerated for weeks, so several features were absent from any
  installed project. `tools/sync_defaults.py --check` now blocks it.
- **Water snaps within a ramp**, and **the blit follows the window** so
  fullscreen works.

## The sweep, done. Decisions below; what is left is art direction.

The sweep the last handover asked for has been run. Its findings are in
`VERIFY.md` under "The sweep, and what measuring the measurer found" and "What
the shader was paying for twice"; the decisions it produced are in the
Decisions section at the bottom of this file. In short:

**The four things it changed that were not features at all.** The bench was
measuring the machine and had been all along — one contiguous block per
configuration, mean reported, so a single transient landed on one row and
nothing said so. It reported the outline pass at -2.93 ms and then +1.84 ms on
two runs of one command. Rewritten to interleave and report minima, it now
repeats to ±0.02 ms. The colour-space answer this repo measured and wrote down
in four places was never wired up — both uniforms came off one function, which
ran the second-worst of the four rows under Compatibility. Four `assert()`
calls were doing data validation in an addon, and a release export deletes
`assert()`. And `plugin.gd` had a branch that could not fire, defended by a
comment describing engine behaviour that does not exist.

**What the shader was paying for twice.** Four exact redundancies in the post
pass, the largest being a whole-palette search that ran on every ramped pixel
and was discarded on almost all of them — the ramp feature exists to avoid
that search and was doing it anyway. All four removed, output byte-identical on
three scenes, the look 27% cheaper at 1080p.

**What was removed.** `look/palettes/greenhouse_32` (median-cut seed from the
previous game, no ramps, referenced by no look). `Materials._shader`, a Shader
loaded on every construction and never read. `PixelPost.mask_viewport_rid()`,
built to feed `viewport_get_measured_render_time_gpu` — re-probed on 4.7.2,
still returns a flat zero, so the function had nothing to be called by.
`Materials.textured_count()`. `pf_oklab_to_srgb`, an unused copy of a formula
that had to stay in step with `tools/color.py`.

**What was kept, and why.** `blender/` and the showcase scenes stay, as
deterministic test fixtures and nothing more — see the decision below.
`godot/src/demo.gd` stays whole: `bench`, `anim`, `motion`, `horizon` and the
oracle all live there and none of it ships. `tools/levels.py` stays and is now
reachable as `./check.sh bands`; the look file's own `_range_note` tells you to
run it, and the front door did not have it. `Look.ramp_names()`,
`Look.tile_px()` and `PixelClock.step()` are uncalled but are API surface a
game would reasonably ask for, not demo residue.

**What is left is the art direction**, unchanged from the list below: the sky
and the ridge, the two numbers judged by eye in motion, and web — which is a
lighting-parity project, not a shader one, and is no closer. The sweep did not
touch any of it, deliberately.

---

## Four features the look gained after the sweep

Built in response to "features that improve the product -- a stylized, nice
looking and distinct game and art style", and they share one idea. Every one of
them moves a PALETTE INDEX rather than a colour, which is what the outline pass
already did and what makes them compose: a pixel lands on its material's ramp
entry, minus contact steps, minus an outline, plus a highlight, plus a lit rim,
clamped to the ramp. So each is a colour somebody chose by construction and no
combination of them can take a frame off-palette.

**A light can change a colour.** The one that matters most for a side-on game
underground. A surface snaps within the run of entries its material named, so a
warm torch on green grass could only make BRIGHTER GREEN -- measured, 7144
pixels added to the foliage ramp and 183 taken away from the warm accent ramp.
A light now names a ramp and that ramp joins the set the post pass always
searches; the lighting decides per pixel which surfaces are near enough to land
there. No light knows about any other, so two overlapping coloured lights simply
both compete. `PixelLight` is the point light and `PixelSpotLight` the cone; `./check.sh
torch` is the proof. A cone is its own node rather than a flag because it is a
different art decision: a lantern or a shaft through a grate draws a SHAPE on
what it lands on, and at this resolution a shape reads as geometry rather than
as lighting.

**Emissive materials.** `emission` on a material makes a surface its own light
source: it lands on the bright end of its own ramp, so a lamp is a flat shape
in the lightest two or three entries with no halo -- which is how a drawn light
source looks, since a halo in pixel art is drawn as a shape too. It lights
NOTHING but itself, because an emissive surface needs real GI to illuminate its
surroundings and this pipeline has that off. So a glowing lamp is a `lamp`
material plus a PixelLight beside it, and keeping them apart is right anyway:
the colour a lamp IS and the colour it CASTS are often different.
`./check.sh emissive`, which counter-tests by switching emission off -- the
failure to catch is a lamp rendering its flat albedo, which passes the palette
check perfectly while glowing not at all.

**Contact shading.** `./check.sh contact`. See the decision below for why this
rather than more lights.

**Palette cycling.** `./check.sh cycle`. Off by default and must stay so: a ramp
that cycles has to be ORDERED for it. A dark-to-light ramp reads as a wave
travelling through a surface; a ramp of unrelated colours reads as flicker.

**Discrete highlights.** `./check.sh highlight`. Off for every material except
`clay` in the demo library, and that is the right default -- a highlight on
stone, earth or bark reads as a mistake. It is for what is wet, polished, metal
or alive.

### What this did NOT fix, and what would

The walker is still one flat mass of its material, which is the thing
`./check.sh character` found and the reason the rim light was wired at all. None
of the four fixes it and none of them could, because the cause is geometric: a
flat-shaded box has ONE normal per face, so the torso is a single plane and
there is nothing for any light to vary across. The three candidates, none of
them tried:

- **Bevel the geometry.** A torso with three faces instead of one has three
  values. Cheapest in code, most expensive in modelling, and it is what the
  `docs/modelling.md` guidance would have to say.
- **Interior form lines.** `is_edge` already finds normal discontinuities inside
  a silhouette; `outline.skip_contrast` throws many of them away. Drawing the
  interior ones with a different rule from the silhouette ones is a small change
  to a pass that already exists.
- **Curvature from the depth buffer**, shading by it rather than by the normal.
  The most general and the least predictable.

This is an art decision before it is a code one, and it wants a real character
to judge against rather than the test walker.

## The numbers, and what they were judged against

Every one of these is in a look file precisely so it is cheap to re-choose, and
not one has been seen in motion or on art nobody here generated. They are
listed together because they share a flaw: **all of them were chosen from
stills of a procedurally generated scene**, which is the thing the Decisions
section now says must not set art direction.

| | | |
|---|---|---|
| `outline.skip_contrast` | 0.40 | swept on grove, chosen from one still |
| `quantize.ramp_tolerance` | 0.005 | same |
| `contact.radius_px` | 2.0 | chosen from one still of the demo scene |
| `contact.range` | 1.5 | same |
| `contact.bias` | 0.02 | same |
| `contact.threshold` / `threshold2` | 0.30 / 0.70 | same |
| `contact.darken_L` | 0.10 | same, and only reached by materials with no ramp |
| `lamp.specular` / `specular_tight` | 0.6 / 40 | same, on one sphere |
| `light.rim.energy` / angles | 1.1, -8°, 168° | never judged at all — the block was unread until this session, and its azimuth faces away from a side-on camera |

The specific thing no still can answer, unchanged from the last handover: a rim
that depends on the dot product of a normal and the key light will POP as an
object turns, and nothing has been looked at with anything rotating. Contact
shading has the same exposure — an occlusion test is a per-frame decision, and a
contact that appears and disappears between two steps of a 12fps clock will
read as flicker rather than as shade. Turn something.

## Scaffolding worth having before the level, none of it built

Offered and declined in favour of stopping; written down so it is not
rediscovered.

- **A material entry per asset pack atlas.** The Knight recipe in
  `docs/modelling.md` generalised to the Restaurant and Space Base kits — one
  entry each. Without them anything built from those kits arrives grey, and the
  hour that costs is spent on confusion rather than on the level.
- **One command to render an exported level.** `--asset` loads a glTF but does
  not go through `PixelLevel`, so there is no single "show me my .blend through
  the look". `./check.sh level <file>` is the obvious shape.
- **The Space Base kit is the natural lighting testbed** when one is wanted:
  modular walls and floors, a dark interior, and `lights.gltf` — which is the
  only lamp-like asset in any of the three packs, and is a sci-fi light panel
  rather than a lantern. Worth knowing before planning a cosy torchlit scene.

## The art direction still to do

The owner's instruction, and it is the right one to start from:

> Keep a feature because it makes this a solid, flexible, standalone renderer
> for future projects. Do not keep one because some demo scene was built on it.

That lens was applied once, to the `thing__material` object-name convention,
and it removed it — the convention existed only because this repo's own scenes
used it, and keeping it meant those scenes exercised a path no installed
project would ever take. **The same question has not been asked of the rest of
the repo, and asking it is the next job.**

### 0. The sweep — DONE, see above. The items it was pointed at:

- **`blender/` and the showcase scenes.** SUPERSEDED -- new test content is
  authored in Blender rather than generated; see the decision below.
  `scenes.py` generates grove and mare
  and is pure demo scaffolding — no installed project will ever call it. It
  earns its keep as a deterministic test fixture (several checks need assets
  that do not change), and that is a different justification from being part
  of the pipeline. Worth being explicit about which it is, and making sure no
  design decision is shaped by it.
- **`look/palettes/greenhouse_32`.** A median-cut seed from the previous game.
  It has no ramps, which is why `outline.darken_L` ever needed raising. If the
  next game gets its own ramps this is dead weight.
- **`godot/src/demo.gd`.** 600 lines of measurement harness that is not part of
  the addon. Much of it is load-bearing (bench, anim, motion, oracle all live
  there); some of it may only exist to drive scenes nobody will keep.
- **The rigs.** `side_on`, `three_quarter`, `isometric` are generic and belong
  in the addon's defaults. `grove`, `mare`, `walker`, `kitchen` are scene
  framings. The split is already made in `tools/sync_defaults.py` via
  `SCENE_RIGS`; check it is still the right split.
- **`tools/`.** `quantize.py` is load-bearing — it is the reference half of the
  oracle. `palette.py`, `ramp.py`, `levels.py`, `sheet.py`, `crop.py` are
  authoring aids a project would genuinely want. `make_atlas.py` and
  `make_chair.py` exist to feed checks. Worth confirming each is one of those
  three and not something else.
- **What the addon ships.** `defaults/` carries a look, a palette, materials
  and three rigs so an empty project renders. Is that the right default — or
  is a project better served by being made to supply its own, loudly, on the
  first run?

### 1. Finish the sky, which is an art decision and not a code one

The mechanism is in and it is invisible, because at the grove rig's 16° the
terrain fills the entire frame. Two tools exist for choosing better, and the
rigs were left alone because choosing the angle is art direction, not code:

- `./check.sh horizon grove` renders several framings from ONE launch, puts
  them in one picture, prints which panel is which, and opens it.
- `./check.sh view grove` then dials it in live: `[` and `]` move the
  elevation a degree at a time, `-` and `=` move the camera target, the HUD
  shows both, and every change prints the pair so the numbers can be written
  into `look/rigs/grove.json` and `look/scenes.json`.

At 10°/target 5.5 there is sky.

What the sweep also shows is that angle alone is not enough: grove's ridge
plateaus at y=34 while the terrain grid runs to y=48, so the far edge arrives
as a dead-straight horizontal cut that reads as a plane ending rather than as a
horizon. The ridge in `blender/scenes.py` needs to keep rising to the grid edge
— `7.5 * smoothstep(14.0, 34.0, y)` is the line. Same question for mare.

Do this first because it is cheap, it is the most visible thing wrong with both
showcase scenes, and it needs an eye rather than a measurement.

### 2. Judge the two new numbers by eye, in motion

`outline.skip_contrast` (0.40) and `quantize.ramp_tolerance` (0.005) were both
swept, and both chosen by looking at one still of one scene. They are art
decisions sitting in the look file for exactly that reason, and the sweeps that
produced them are recorded in `VERIFY.md` so re-choosing is cheap.

The specific thing neither sweep could answer: a rim that depends on the dot
product of a normal and the key light will pop as an object turns, and nothing
has been looked at with anything rotating. That is the first thing to check
when there is a character to turn.

### 3. Web, if playable demos still matter

This is now a lighting-parity project, not a shader project. Start at
`./check.sh compat` and the `--debug 5` lit frame, which already differs by
33/255 between renderers with no look math involved. Until that is understood
there is no point tuning anything downstream of it. The 1–3 LSB palette
rounding under Compatibility is a separate, smaller thread.

Decide the outline question deliberately when you get there — silhouette-only
is a legitimately different, flatter look and may be the right one for a web
build rather than a degradation to apologise for.

### 4. The open questions, unchanged

- **UI is a per-project choice, and that is the decision.** The structural
  question is whether the HUD lives inside the SubViewport (quantized, pixel
  font, authentic) or outside at native resolution (crisp, visually detached).
  Both are defensible, they are not interchangeable, and the owner has decided
  they should stay that way: one game will want one and another the other, so
  the addon must not pick. Anything added here has to work either way. This is
  no longer an open question to resolve; it is a constraint to respect.
- **Characters: now answered, and the answer is yes.** `./check.sh character`
  builds a rigged humanoid, drives it from the clock and measures it. Skeletal
  animation steps exactly as static geometry does (13 distinct frames a second
  at 12fps, against 49 with the clock off) and a 27px silhouette still reads as
  a walk. What it turned up instead is that a character needs more tonal
  separation than a landscape: the figure is one flat mass of its material and
  the light rim is doing all the limb separation. That is art direction, and it
  is the thing to know before modelling one.
  The second test is a real character pack -- `PixelAnimator` will drive
  anything with an AnimationPlayer -- and the thing to watch there is that such
  a pack arrives with UVs and textures this pipeline ignores by design.
- **Performance at real scale: half answered, and the half that is answered is
  "it is free".** At 320x180 the look, the outline pass and the mask pass are
  all within the noise floor of doing nothing -- including with 800 extra
  objects in the scene, which was the mask-pass worry, since it renders the
  scene a second time. Every configuration lands on the same 1.84 ms floor, and
  that floor is CPU, not shading. The cost only becomes visible at
  `--res 1920x1080`, where the look is 0.69 ms and the mask pass 0.41 ms.
  What is still unanswered is the half that was always the real question:
  every number is still from small scenes with no physics, no scripts and no
  audio, on one M5. The floor those numbers sit on is exactly where a game's
  own CPU work goes, so the next useful measurement is not of this renderer --
  it is of a game with something in it. Take it with `./check.sh bench --load`,
  which is now trustworthy, and distrust any reading whose `settled` column is
  not small.
- **Level authoring: answered.** A level is a Node3D of instanced sub-scenes,
  and `PixelLevel` saves and loads one as an ordinary `.tscn` that opens in the
  editor. `./check.sh level` round-trips grove and gets back a byte-identical
  frame. Two things make it work and both failed silently first:
  owners are set on the DIRECT CHILDREN only (give a glTF instance's children
  owners and it stops being an instance), and materials are re-applied from
  names on load rather than serialised (a `material_override` inside an
  instanced sub-scene is not saved at all, and baking it in would freeze the
  very thing the asset contract exists to keep loose).
  Python-in-Blender remains how the showcase GEOMETRY is generated, which is a
  different job and still the right one for it.

---

## Decisions already made, with reasons. Do not re-litigate without one.

- **Real-time, not baked.** The game is a real 3D Godot project and the look is
  applied on the way to the screen. An earlier version of this repo baked
  sprites in Blender and was deleted; baking cannot give per-asset art
  direction at runtime, which is the whole reason for the approach.
- **Forward+ for the desktop build.** The Compatibility variant exists and is
  honest about what it cannot do yet.
- **The post-process is a spatial shader on a full-screen quad**, not a
  canvas_item shader on a ColorRect. Depth and normals exist only in the 3D
  pass; a 2D shader can quantize but can never draw an outline.
- **The look is implemented twice**, in GLSL and in python, and
  `./check.sh oracle` diffs them. Two implementations of one rule drift, and
  drift here is invisible — both halves go on producing plausible pixel art,
  just not the same pixel art. Keep the python one in step.
- **PixelStage is not a `@tool` script.** It builds a SubViewport, reparents
  nodes and drives a second camera every frame, none of which wants to happen
  while somebody is editing — and the thing being verified is the rendered
  frame, which only a running project has.
- **The addon ships defaults rather than requiring data files.** A pipeline
  that only works in the project it was developed in is not an addon, it is a
  folder.
- **JSON, not Godot resources.** It has worked well, the sync step is honest,
  and the same files are read by Blender, by the python reference and by the
  checker. Changing it needs a reason.
- **Blender is a modelling tool, not a renderer.** The glTF carries materials
  for their NAMES and nothing else -- no colour, roughness or texture is read.
  One object can have a slot per colour, which is how modelling actually
  works; a name the library lacks falls back to the nearest library material
  by colour. No UVs anywhere.
- **Nothing reads a node's NAME to decide how it renders.** The
  `thing__material` convention is gone. A node name is the first thing
  somebody renames in an editor and Godot mangles it on duplicate -- and
  keeping it meant this repo's own assets took a path no imported asset would,
  so the showcase scenes stopped being a test of anything a game does.
- **Procedural patterns for surface, authored images only for motifs.**
  Patterns are pixel-locked by construction and have no import settings to get
  wrong, so brick courses, plank seams and gravel are a `pattern` in the
  material library and are never modelled or painted. The image path the old
  version of this decision predicted is now built, and it is for exactly what
  it predicted: a thing with MEANING rather than surface — a sign, a face, a
  decal. A textured material must not name a ramp unless it maps to a single
  flat region, because a ramp constrains it to one run and a motif's job is to
  carry several.
- **The camera does not use the stepped clock.** Scrolling wants to be smooth
  and the sub-pixel blit keeps it so; stepped characters against a smoothly
  scrolling background is what hand-drawn games have always done.
- **UI is not the addon's business.** Whether the HUD is inside the SubViewport
  or outside it is a per-project art decision, and both answers are legitimate.
  The addon renders a frame and blits it; anything it adds has to leave that
  choice open.
- **A level stores what things ARE, not what they look like.** `PixelLevel`
  saves geometry and names; materials are re-applied from the look on load.
  That is what lets one level be re-art-directed by swapping a palette, and it
  is why baking material overrides into a level file would be a regression
  even where Godot allows it.
- **Stdlib-only python in `tools/`.** The same files run inside Blender's
  bundled interpreter, and a pipeline needing `pip install` before it can check
  a PNG is a pipeline nobody runs.

### Decisions about how showcase and test content is made

- **Test levels are AUTHORED IN BLENDER, not generated by a script.** The
  owner's decision, 2026-10-02, and it changes what the showcase is for: a
  level somebody arranged by hand shows how the pipeline will actually look and
  work in a finished game, and a level emitted by `blender/scenes.py` shows how
  it looks on terrain generated by a noise function. The second one has been
  quietly setting the art direction -- grove and mare are what every threshold
  in the look file was tuned against, and neither is a scene anybody would
  build. `blender/scenes.py` stays for now because several checks need a
  fixture that does not change (`level` round-trips grove, `oracle` and
  `compat` both need one scene that is identical every run), but new showcase
  and test content is a `.blend` from here on. `PixelLevel` already loads a
  level as an ordinary `.tscn`, so the path from a hand-built scene to a
  running one exists and is tested.
- **Asset packs are not vendored into this repo.** `KayKit_Adventurers_2.0_FREE`
  lives in `~/Downloads` and a Knight was rendered through the pipeline from
  there. Copying a third-party pack into the repo is a licensing decision
  nobody has made, so what is recorded is the RECIPE -- see "Using a downloaded
  asset pack" in `docs/modelling.md` -- rather than the files. The finding is
  worth more than the asset: one material entry naming the pack's own atlas
  takes a KayKit character from a two-colour blob to a fully readable figure,
  and both halves of that are measured.

### Decisions the features made

- **A light names a RAMP, and that is the whole mechanism.** Not a light mask,
  not a per-light pass, not a position handed to the shader. The lit colour
  already encodes which lights reached a pixel; all the ramp does is give that
  colour somewhere legal to go. This falls straight out of the sky ramp, which
  exists for the identical reason -- haze also needed somewhere legal to land --
  and it means two overlapping coloured lights need no rule for combining,
  because the nearest-in-Oklab contest already decides. Four open ramps, shared
  across every light that names one, because each is searched on every ramped
  pixel.
- **A light's colour comes from its ramp by default.** `color_from_ramp` is on,
  and it is the point rather than a convenience: a light whose colour is an
  entry of the ramp it paints with cannot aim the frame at a colour the palette
  does not contain, which is the failure `./check.sh pairing` exists to catch.
- **Contact shading rather than more lights, for form.** Measured before
  deciding: a rim light swept from 1.1 to 16.0 energy moved 12 pixels on the
  walker and then stopped moving any, because flat-shaded geometry has one
  normal per face and there is nothing to graze. Occlusion does not care about
  normals, which is exactly why it works here and why a pixel artist reaches for
  it first.
- **Occlusion is measured against the TANGENT PLANE, never against depth.** The
  depth version is not merely cruder, it is qualitatively wrong: on a plane
  tilted away from the camera half of any sample ring is genuinely nearer, so
  every receding surface reads as a crevice whatever the bias. It fired on 32%
  of the demo frame. This is the one place in the post pass where the obvious
  comparison cannot be rescued by tuning.
- **The rim light is wired, and it is not the answer to anything.** Every look
  file had described one since the light rig was written and nothing read it, so
  consuming it is right. But its authored angle -- azimuth 168 -- is behind a
  camera that sits at azimuth 0, so it lit faces the camera cannot see, and even
  aimed at 30-60 it reaches 0.35% of a frame. Keep it for a three-quarter rig,
  do not expect it to separate limbs, and see the geometric note above for what
  would.

### Decisions the sweep made

- **`godot/project.godot` cannot hold documentation, and `plugin.gd` is the
  record.** Godot rewrites that file from its own settings whenever it saves
  them -- opening the editor does it -- and writes only values that differ from
  the engine default. During this sweep one headless run stripped its entire
  explanatory comment block and deleted six of the settings it was explaining,
  every one of which happened to match a default and so changed nothing. It was
  restored from git with a warning at the top. The copy that survives is
  `REQUIRED` in `addons/pixel_forge/plugin.gd`: the same seven settings, each
  with its reason, checked when the addon is enabled, in a file nothing
  rewrites.

- **`blender/` and the showcase scenes are test FIXTURES, not pipeline.** They
  stay, and the justification is only ever that several checks need assets that
  do not change -- `./check.sh level` round-trips grove, `oracle` and `compat`
  both need one scene that is the same scene every run. No installed project
  will ever call `scenes.py`. The consequence is the part worth holding onto:
  **no design decision may be shaped by them.** That is the lens that removed
  the `thing__material` convention, and the one to apply the next time a
  showcase scene wants something.
- **A benchmark reports a minimum, never a mean.** Wall clock is the only
  instrument available -- `viewport_get_measured_render_time_gpu` returns zero
  on this Metal backend, re-probed on 4.7.2 -- and interference on a wall clock
  is strictly additive. So the fastest round observed is the closest estimate
  of the real cost and the only one a bad round cannot move. A mean over one
  contiguous block is the opposite: it absorbs every transient and reports the
  result as a measurement. It produced a negative cost for the outline pass,
  which is how it was found.
- **A measurement that is not wired up is not a measurement.** The colour-space
  sweep was run, tabulated and quoted in four files while the code ran a
  different row of it. Anything swept from now on gets the winning value put
  into the code in the same commit as the table, or the table says plainly that
  it has not been.
- **`assert()` is for invariants, never for data.** A release export deletes
  it. Every file this addon reads can be absent in an installed project, so
  every read goes through `Look.read_json` and reports with `push_error`, which
  survives. `demo.gd` may keep its asserts: it is the harness, it only ever
  runs from `check.sh`, and a debug build is the only thing it will ever be.
- **The addon keeps shipping defaults.** Asked again in the sweep -- would a
  project be better served by being made to supply its own, loudly, on the
  first run? No. `./check.sh newproject` renders a palette-exact frame from
  three files plus the addon folder, and that test is the difference between an
  addon and a folder. What makes the defaults safe is that
  `tools/sync_defaults.py --check` blocks a stale one, which is the failure
  that actually happened.
- **`greenhouse_32` is gone.** A median-cut seed from the previous game, with
  no ramps, which is why `outline.darken_L` ever needed raising to 0.34. No
  look referenced it. `tools/palette.py` still reduces real art to a palette
  when a new game wants a seed of its own, which is the part worth keeping.
- **An uncalled accessor is not automatically dead.** `Look.ramp_names()`,
  `Look.tile_px()` and `PixelClock.step()` are called by nothing and stay: they
  are the addon's API surface, and the sweep's question is whether a GAME would
  want a thing, not whether this repo currently calls it. A Shader loaded and
  never read, or a function built for an engine API that does not work, is a
  different thing and went.

---

## How to get your bearings in ten minutes

```sh
./check.sh view grove        # look at it; Q toggles the whole look off
./check.sh view mare
./check.sh oracle            # the two implementations still agree
./check.sh newproject        # the addon works with nothing else copied in
./check.sh bench             # what it costs -- and read the `settled` column,
                             #   not just the milliseconds
./check.sh bench --res 1920x1080   # ...where per-pixel cost clears the floor
./check.sh bands             # where the frame lives in lightness
./check.sh normals           # the web spike, re-measured
./check.sh compat            # ...and how far the web still is
./check.sh horizon grove     # the sky decision, as one picture
./check.sh debug ramps       # which ramp each pixel snapped within
./check.sh debug edges       # outlines drawn (white) vs skipped (grey)
./check.sh character         # the rigged walker, stepped and measured
./check.sh torch             # a coloured light that can CHANGE a colour
./check.sh contact           # darkening where forms meet
./check.sh cycle             # palette cycling, four steps
./check.sh highlight         # discrete speculars
./check.sh debug contact     # what the occlusion pass found -- lines, not slabs
./check.sh slots             # one object, several material slots
./check.sh pairing           # does each look aim at colours it HAS
./check.sh level            # a level survives being saved and reloaded
./check.sh texture          # the authored-image path still reaches the frame
```

`docs/modelling.md` is what to read before making any art for this.

`VERIFY.md` lists everything that has actually been run, and — more usefully —
the measurements that were wrong before they were right, and the scene bugs
that were never in a shader.
