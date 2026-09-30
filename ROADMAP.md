# Roadmap

Ordered by what unblocks the most. Phase 1 is the only phase that has to
happen before the next game can start using this.

## Phase 1 — make the Blender half real

Everything after the render is tested. The render is not. Nothing else on this
list matters until a real `.blend` has come out the far end looking right.

- [ ] Install Blender; work through the four suspects in `VERIFY.md`
- [ ] Build one throwaway test scene: a box, a sphere, a sloped roof. Enough
      to see whether outlines land on silhouettes and creases and nowhere else
- [ ] Bake it at all three rigs. Same scene, same look, three perspectives —
      this is the claim the whole repo rests on, and one command proves or
      breaks it
- [ ] Decide Cycles vs EEVEE Next. Cycles for correctness, EEVEE for speed;
      at 6 posterize bands the difference may be invisible, which would settle
      it in EEVEE's favour permanently

## Phase 2 — make the Godot half real

- [ ] A throwaway Godot 4 project with a `SubViewport` at authoring
      resolution, one baked sprite, one `PointLight2D`, and the post shader
      over the top
- [ ] Confirm a light moved around the sprite shades it in the direction the
      normal map says. This is the payoff for baking normals and the thing
      most likely to be subtly wrong
- [ ] Measure the post shader. The palette search is a loop over 32 entries
      per pixel; at 320x180 that is ~1.8M comparisons a frame, which is
      nothing on a desktop GPU and worth confirming anyway
- [ ] If it is slow: bake the palette into a 3D LUT texture and make the
      search a single texture fetch

## Phase 3 — the palette becomes a real palette

The seeded palette works and is not how pixel artists build one.

- [ ] Restructure `look/palettes/*` into **ramps**: ordered runs of 4–6
      colours that shade one material, with hue shifting along the run (warm
      into the light, cool into the shadow). This is the single biggest
      quality jump available
- [ ] Teach `quantize.py` to snap within a ramp rather than freely: pick the
      ramp from the surface's albedo, pick the entry within it from the
      shading band. Removes the last source of chatter, and makes an outline a
      real step down a ramp rather than an Oklab nudge
- [ ] Hand-tune a palette for the next game. `greenhouse_32` is the previous
      game's colours and should not be the next one's

## Phase 4 — the things that make it a pipeline rather than a script

- [ ] **Sprite sheets.** Bake an animation or a turnaround into one sheet with
      a JSON manifest, instead of one PNG per call
- [ ] **A manifest.** One file per scene saying which objects bake to which
      sprites at which rig, so a re-bake is one command over everything and
      not a shell loop somebody has to remember
- [ ] **Material ID pass.** A fourth pass giving each material a flat colour,
      so recolouring at runtime works by mask — `greenhouse_idle` already does
      this by hand in `mask_check`, and the bake could produce it for free
- [ ] **Godot importer.** An `EditorImportPlugin` that takes the bake output
      folder and produces the texture, the normal map and the material, so
      nothing is wired by hand

## Open questions, to decide with a real scene in front of you

- **Frame or object?** `side_on.json` bakes a 320x180 *frame*. A Noita-style
  game more likely wants individual *props* baked to their own bounds, with
  the level assembled in Godot. Both work; the rig format currently assumes
  the first, and per-object bounds would need an `--object` mode.
- **How much geometry is actually needed?** The pipeline's value depends on a
  rough blockout rendering well. Worth finding the floor early: if a
  convincing prop needs an hour of modelling, the bottleneck moved rather than
  went away.
- **Where do characters come from?** Everything here suits static scenery.
  Animated characters through a 3D pipeline is a much harder problem
  (silhouette readability at 32px, rigging, frame counts) and may be better
  hand-drawn against backgrounds this produces. Worth deciding deliberately
  rather than by drift.
