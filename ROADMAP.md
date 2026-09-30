# Roadmap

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

## Phase 3 — make it a pipeline rather than a demo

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
