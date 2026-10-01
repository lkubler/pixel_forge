# Roadmap

**See `HANDOVER.md` for the prioritised next run of work.** This file is the
longer list it draws from.


## Phase 1 — prove it moves

The pipeline is verified on still frames only, and the two things most likely
to be wrong are both motion artefacts.

- [ ] A moving-camera test scene. Compare snapped against `--no-snap` while
      panning — the shimmer that `pixel_camera.gd` exists to prevent has never
      actually been observed, so neither has the fix
- [ ] **Sub-pixel camera offset.** Snapping buys crispness and costs smooth
      motion. The fix is to snap the camera, keep the sub-pixel remainder, and
      offset the final upscale by it — smooth motion at a locked pixel grid.
      This is the "crisp" technique the reference videos are built around and
      the single biggest visual win left
- [ ] Animated geometry through the outline pass. A rotating object crossing
      the normal threshold may pop its creases on and off between frames

## Phase 2 — stylisation

Done: **ramps** (`tools/ramp.py` + `look/palettes/*.ramps.json`), **hue shift**
on the frame, **depth atmosphere**, **rim light**, and **posterize_range** so
the bands land where the image actually is.

Still open, roughly in order of what they would buy:

- [ ] **Per-material ramp selection.** Right now the snap is free across the
      whole palette. Picking the *ramp* from the surface and only the *step*
      from the shading would remove the last of the chatter and let an outline
      be a real step down a ramp instead of an Oklab nudge that sometimes
      lands on the same colour. Needs a per-object id in a buffer — the same
      mechanism as the outline mask
- [ ] **Dithering.** `dither: bayer4` is in the look file and implemented in
      the reference, not in the shader. Ordered dithering between two ramp
      steps is what gives a gradient its pixel-art texture instead of a hard
      band
- [ ] **Light-aware outlines.** One darkness for every edge is the flattest
      possible choice. Dark on the shadow side, a light rim on the lit side,
      none at all where contrast is already high
- [ ] **Auto posterize_range.** `tools/levels.py` measures a frame and prints
      the range; nothing yet reads it back automatically per scene
- [ ] **Colour grading by depth beyond haze** — a slight hue rotation with
      distance, not just a fade

## Phase 3 — scenes, fast

Surface detail is done: `pixel_surface.gdshader` projects procedural patterns
from world space at a locked texel density, and `look/materials.json` is the
library. A surface is a primitive plus a material name -- no UVs, no texture
imports, no per-object setup. That is the foundation for building scenes
quickly; what is missing is everything around it.

- [ ] **A prop library.** Kitbashed groups of primitives saved as scenes --
      a crate, a fence, a doorway, a tree. Composition gets fast when the unit
      of placement is a prop rather than a box
- [ ] **A material picker in the editor.** Right now materials are named in
      code. An inspector-exposed enum on a `PixelMesh` node would make
      dressing a scene a mouse job
- [ ] **Image-based patterns alongside procedural ones.** The procedural set
      covers ground, masonry, planks and cloth. Anything with a specific motif
      -- a painted sign, a face, a logo -- needs a real texture, sampled at
      the same locked texel density so it stays crisp
- [ ] **Blender for anything that is not a primitive**, exported as glTF. The
      triplanar projection means those models still need no UVs, which is the
      part that usually makes 3D assets slow
- [ ] **A colour-script check.** The ramps and the atmosphere already force
      coherence; a tool that reports which ramps a scene actually uses, and
      how much of the frame each occupies, would turn "does this scene read"
      into a measurement

## Phase 4 — water

Done: texel-locked ripples cut by a threshold, two drifting layers, shoreline
foam and shallow-to-deep colour from the depth buffer, drifting on the stepped
clock, quantized in its own shader.

Still open:

- [ ] **Refraction.** The shader already samples what is behind it; offsetting
      that sample by the ripple pattern is a few lines and was left out to
      keep the first version legible
- [ ] **Per-entity smooth motion.** Deliberately breaking the stepped clock
      for some things -- a smoothly gliding entity against stepped scenery --
      as a styling choice rather than a bug. `PixelClock.raw` is already there
      next to `now()`, so an entity opts out by reading the other one
- [ ] **A vertical water face for the side-on rig.** The shader is triplanar
      so it already works on one; the demo pond is horizontal and the Noita
      case has never been looked at
- [ ] Reflection, which is a second camera and a flipped frustum, and may not
      be worth it at this resolution
- [x] **Temporal quantisation.** Done -- `PixelClock`, `animation.fps` in the
      look file, measured by `./check.sh anim`. Water inherits it for free
- [ ] **Expose the stepped clock to shaders.** `PixelClock.now()` is available
      to scripts; `pixel_surface.gdshader` has no animated patterns yet and so
      takes no time uniform. Water is the first thing that needs one, and
      every animated pattern after it -- foliage sway, flickering light --
      wants the same stepped value rather than `TIME`

## Phase 5 — web export, which is now a real constraint

Publishing playable demos on itch is part of the plan, and itch web builds use
the Compatibility renderer, which cannot compile
`hint_normal_roughness_texture`.

- [ ] **Spike: reconstruct normals from depth.** `hint_depth_texture` IS
      implemented in Compatibility; only the normal buffer is missing. Every
      surface here is flat shaded on purpose, so
      `normalize(cross(dFdx(view_pos), dFdy(view_pos)))` should land very close
      to the buffer normals. Render both ways under Forward+ and diff them
- [ ] If the difference is small, make it the default path everywhere and the
      pipeline stops caring which renderer it is on
- [ ] If it is large, decide deliberately: desktop-only fidelity, or a reduced
      web mode with silhouette-only outlines

## Phase 6 — make it a pipeline rather than a demo

- [ ] Split the demo scene from the pipeline. `PixelPost` and `PixelCamera`
      should be a drop-in addon a new project adds, not scripts in a demo
- [ ] **Blender → glTF asset flow.** Model, export, import, done — this repo
      never renders in Blender, so Blender is just a modelling tool now
- [ ] Texture and material conventions: what makes a model read well at 32px
      per unit. Almost certainly flat colours and no texture detail below the
      pixel grid, but worth establishing with real assets
- [ ] Per-object look overrides. `posterize_levels` is global; a way to mark
      one object as "more bands" or "no quantize" would be the same mechanism
      as the outline mask

## Phase 4 — the open questions

- **How much geometry does a good-looking prop need?** The pipeline's value
  rests on rough blockouts rendering well. Find the floor early: if a
  convincing prop takes an hour to model, the bottleneck moved rather than
  went away. This is the one that decides whether the whole approach pays off,
  and six primitives is not enough evidence
- **Characters.** Everything here suits scenery. Animated characters at 32px
  per unit is a much harder problem — silhouette readability, rigging, frame
  counts — and may be better hand-drawn against backgrounds this produces.
  Worth deciding deliberately rather than by drift
- **Does the mask pass scale?** It renders the scene a second time to build
  the outline mask. In a scene with real geometry counts that may need to
  become a depth-only pass, or a stencil trick
