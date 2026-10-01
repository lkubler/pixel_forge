# Handover — the state of pixel_forge, and what the next run of work is

Written at the end of the session that packaged it, for the session that
continues it. Read `README.md` for what the thing IS and `VERIFY.md` for what
has actually been run; this file is only about what to do next and what not to
re-decide.

---

## Where it stands

A real-time render pipeline that makes a 3D Godot game look like pixel art,
**now packaged as an addon**. The hard rendering problems were already solved;
this session made them installable and answered the web question.

- the look — palette ramps, hue rotation, banding, dithering, atmosphere — in
  one file per game, read by the shader, the reference implementation and the
  checker
- texel-locked triplanar surfaces, so a material is a NAME and nothing has UVs
- outlines from depth and normals, enabled per asset through a mask viewport
- a pixel-snapped orthographic camera with the sub-pixel remainder applied to
  the blit, so motion is crisp AND smooth
- a stepped animation clock, 12fps, which is what makes motion read as drawn
- depth-aware water that quantizes itself
- two showcase scenes sharing every line of code and differing only in data

`./check.sh` fronts the whole toolbox; `./check.sh oracle` is the one that
matters most, and `./check.sh newproject` is the one that says it is an addon.

**It is roughly 75% of the way to something a game can be built on.** What is
left is art direction and one genuine research problem (web).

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

The eight pieces of non-guessable wiring are tabulated in
`godot/addons/pixel_forge/README.md`. Two of them are new this session and both
cost real time:

- **include guards, never `#pragma once`.** Godot's shader preprocessor knows
  exactly one pragma. On any other it abandons preprocessing for the whole
  shader, and the error is `Tokenizer: Unknown character '#'` pointing at the
  first directive of the *including* file — a syntax error reported in a file
  with nothing wrong with it.
- **`screen_is_linear` and `albedo_is_linear` are two different questions.**
  Forward+ answers yes to both. Compatibility does not, and not symmetrically.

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

### 4. Two of the four polish items

- **Dithering** is implemented in the shader and verified against the python
  reference: with `dither: bayer4` on both sides the oracle reports 99.50%.
  Off by default. Visibly does what it should — a stippled transition between
  two ramp steps instead of a hard band.
- **A sky backdrop** exists as a mechanism: `light.sky_gradient` in the look
  file drives a procedural sky, and both directional lights are set to
  `SKY_MODE_LIGHT_ONLY` so they do not paint a sun disk into it. It is wired
  into the showcase looks — but see below, because it is not finished.

---

## The next run of work, in priority order

### 1. Finish the sky, which is an art decision and not a code one

The mechanism is in and it is invisible, because at the grove rig's 16° the
terrain fills the entire frame. `./check.sh horizon grove` renders the scene at
several angles with the target raised to compensate and writes one contact
sheet to choose from; at 10°/target 5.5 there is sky, and the rigs were left
alone because choosing the angle is art direction.

What the sweep also shows is that angle alone is not enough: grove's ridge
plateaus at y=34 while the terrain grid runs to y=48, so the far edge arrives
as a dead-straight horizontal cut that reads as a plane ending rather than as a
horizon. The ridge in `blender/scenes.py` needs to keep rising to the grid edge
— `7.5 * smoothstep(14.0, 34.0, y)` is the line. Same question for mare.

Do this first because it is cheap, it is the most visible thing wrong with both
showcase scenes, and it needs an eye rather than a measurement.

### 2. The remaining two polish items

- **Per-material ramp selection.** Snap within a ramp rather than freely across
  the palette: pick the ramp from the surface, the step from the shading band.
  Removes the last chatter and makes an outline a real step down a ramp instead
  of an Oklab nudge that sometimes lands on the same colour. Needs a per-object
  id in a buffer — the same mechanism as the outline mask.
- **Light-aware outlines.** One darkness for every edge is the flattest
  possible choice. Dark on the shadow side, a light rim on the lit side, none
  where contrast is already high.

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

- **UI at 640x360.** Deliberately left open — a per-project design choice. The
  structural question is whether the HUD lives inside the SubViewport
  (quantized, pixel font, authentic) or outside at native resolution (crisp,
  visually detached). Both are defensible; they are not interchangeable.
- **Characters.** Considered low-risk. The specific things to check are
  skeletal animation driven by the stepped clock rather than by delta, and
  silhouette readability at roughly 30px tall.
- **Performance at real scale.** Every number is from small scenes with no
  physics, no scripts and no audio, on one M5. The mask pass renders the scene
  a second time; that is the thing to watch first.
- **Level authoring.** Scenes are python in Blender. Fine for showcases, not
  for a game.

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
- **Blender is a modelling tool, not a renderer.** The glTF carries no
  materials, only names: `thing__material`, split on the double underscore and
  looked up in the library. No UVs anywhere.
- **Procedural patterns, not texture files.** They are pixel-locked by
  construction and have no import settings to get wrong. An image-based path
  will be needed eventually for specific motifs — a sign, a face — sampled at
  the same locked density.
- **The camera does not use the stepped clock.** Scrolling wants to be smooth
  and the sub-pixel blit keeps it so; stepped characters against a smoothly
  scrolling background is what hand-drawn games have always done.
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
```

`VERIFY.md` lists everything that has actually been run, and — more usefully —
the measurements that were wrong before they were right, and the scene bugs
that were never in a shader.
