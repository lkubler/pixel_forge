# Handover — the state of pixel_forge, and what the next run of work is

Written for the session that continues this one, whose first job is a sweep —
see "The next run of work" below. Read `README.md` for what the thing IS,
`VERIFY.md` for what has actually been run, and `docs/modelling.md` before
making any art for it. This file is only about what to do next and what not to
re-decide.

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
- depth-aware water that quantizes itself
- two showcase scenes sharing every line of code and differing only in data

`./check.sh` fronts the whole toolbox; `./check.sh oracle` is the one that
matters most, and `./check.sh newproject` is the one that says it is an addon.

What is left is art direction, one genuine research problem (web), and the
sweep.

---

## What the last session did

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

## The next run of work: a sweep, first

The owner's instruction, and it is the right one to start from:

> Keep a feature because it makes this a solid, flexible, standalone renderer
> for future projects. Do not keep one because some demo scene was built on it.

That lens was applied once, to the `thing__material` object-name convention,
and it removed it — the convention existed only because this repo's own scenes
used it, and keeping it meant those scenes exercised a path no installed
project would ever take. **The same question has not been asked of the rest of
the repo, and asking it is the next job.**

### 0. The sweep

Go through the repo asking of each piece: *is this here because a game needs
it, or because a demo was built on it?* Things already known to be worth
pointing it at, none of them decided:

- **`blender/` and the showcase scenes.** `scenes.py` generates grove and mare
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

The output of the sweep should be a decision per item, written into the
Decisions section below with its reason, so it does not get re-litigated.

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
- **Performance at real scale.** Every number is from small scenes with no
  physics, no scripts and no audio, on one M5. The mask pass renders the scene
  a second time; that is the thing to watch first.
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

---

## How to get your bearings in ten minutes

```sh
./check.sh view grove        # look at it; Q toggles the whole look off
./check.sh view mare
./check.sh oracle            # the two implementations still agree
./check.sh newproject        # the addon works with nothing else copied in
./check.sh bench             # what it costs
./check.sh normals           # the web spike, re-measured
./check.sh compat            # ...and how far the web still is
./check.sh horizon grove     # the sky decision, as one picture
./check.sh debug ramps       # which ramp each pixel snapped within
./check.sh debug edges       # outlines drawn (white) vs skipped (grey)
./check.sh character         # the rigged walker, stepped and measured
./check.sh slots             # one object, several material slots
./check.sh pairing           # does each look aim at colours it HAS
./check.sh level            # a level survives being saved and reloaded
./check.sh texture          # the authored-image path still reaches the frame
```

`docs/modelling.md` is what to read before making any art for this.

`VERIFY.md` lists everything that has actually been run, and — more usefully —
the measurements that were wrong before they were right, and the scene bugs
that were never in a shader.
