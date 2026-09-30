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

## Phase 2 — the palette becomes a real palette

`greenhouse_32` works and is not how pixel artists build one.

- [ ] Restructure into **ramps**: ordered runs of 4–6 colours shading one
      material, hue shifting along the run (warm into light, cool into shadow)
- [ ] Snap *within* a ramp rather than freely — pick the ramp from the
      surface, the entry from the shading band. Removes the last chatter, and
      makes an outline a real step down a ramp instead of an Oklab nudge that
      sometimes lands on the same colour
- [ ] Hand-tune a palette for the next game. The previous game's colours
      should not be the next one's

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
