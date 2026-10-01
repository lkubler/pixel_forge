# Handover — the state of pixel_forge, and what the next run of work is

Written at the end of the session that built it, for the session that
continues it. Read `README.md` for what the thing IS and `VERIFY.md` for what
has actually been run; this file is only about what to do next and what not to
re-decide.

---

## Where it stands

A real-time render pipeline that makes a 3D Godot game look like pixel art.
It works, end to end, and the hard rendering problems are solved:

- the look — palette ramps, hue rotation, banding, atmosphere — in one file
  per game, read by the shader, the reference implementation and the checker
- texel-locked triplanar surfaces, so a material is a NAME and nothing has UVs
- outlines from depth and normals, enabled per asset through a mask viewport
- a pixel-snapped orthographic camera with the sub-pixel remainder applied to
  the blit, so motion is crisp AND smooth
- a stepped animation clock, 12fps, which is what makes motion read as drawn
- depth-aware water that quantizes itself
- two showcase scenes sharing every line of code and differing only in data

About 1.2ms of a 16.67ms frame at 320x180. `./check.sh` fronts the whole
toolbox; `./check.sh oracle` is the one that matters most.

**It is roughly 60% of the way to something a game can be built on.** The
remaining 40% is integration work, and almost none of it is research.

---

## The next run of work, in priority order

### 1. Make it an addon (the whole point of the next session)

Everything lives in a demo project. Starting the next game today means
copy-pasting five scripts and re-deriving wiring that has several non-obvious
parts. It should be `addons/pixel_forge/`, enabled in project settings.

What has to move: `pixel_stage.gd`, `pixel_post.gd`, `pixel_camera.gd`,
`pixel_clock.gd`, `look.gd`, `materials.gd`, all four shaders.

What has to become editor-facing rather than code-facing:

- a **PixelStage node** you drop into a scene, with the look file, the rig and
  the scale as inspector properties
- a **PixelMesh node** (or a MeshInstance3D plugin) with the material as a
  dropdown of the library's names, and an `outlined` checkbox
- the look and material files as Godot resources, or kept as JSON with an
  import plugin — JSON has worked well and the sync step is honest, so
  changing it needs a reason

The non-obvious wiring the addon must encapsulate, because every one of these
was found the hard way and none of them is guessable:

| thing | why |
|---|---|
| post material `render_priority = -128` | Godot copies the screen once, after opaque and before transparent. Sorted last the quad covers the frame with a copy taken before transparent geometry existed, and every transparent surface vanishes with no error |
| outline mask on visual layer 2 | the mask SubViewport's camera culls to it, and its ALPHA is the mask |
| `content_scale_size`, not `Window.size` | the root viewport reports the WINDOW size, not the 3D render size |
| the class-cache reimport in `check.sh` | a new `class_name` without it fails as "could not find type", which reads as a code error and is not one |
| Forward+ in project settings | see the decision below |
| MSAA, screen-space AA and TAA all off | each averages neighbouring samples, which is the one thing a pixel must never do |

**Done when:** a brand-new empty Godot project can enable the addon, drop in a
PixelStage, add one mesh, and get a correctly quantized frame — without
copying a file or reading this table.

### 2. Settle the web-export question BEFORE the addon hardens

This is now urgent rather than academic, because publishing playable demos on
itch is part of the plan, and itch web builds use the **Compatibility**
renderer, which cannot compile `hint_normal_roughness_texture`.

It is probably solvable, and the hypothesis is specific:

- `hint_depth_texture` **is** implemented in Compatibility. Only the
  normal-roughness buffer is missing.
- Everything in this pipeline is **flat shaded** — `common.add()` forces it,
  deliberately, because smooth normals soften the creases the outline pass
  looks for.
- So normals can be **reconstructed from depth** with screen-space
  derivatives: `normalize(cross(dFdx(view_pos), dFdy(view_pos)))`. On flat
  geometry that should be very close to the buffer normals it replaces.

**The spike:** add a `normals_from_depth` path to `pixel_post.gdshader`,
render the same frame both ways under Forward+, and diff them. If the
difference is small, the whole pipeline becomes renderer-agnostic and web
export is back on the table. If it is large, decide deliberately between
desktop-only fidelity and a reduced web mode with silhouette-only outlines.

Do this before the addon's architecture assumes Forward+ everywhere.

### 3. Document the transparency rule properly

Right now the hardest-won lesson in the repo lives in one shader's comment
block and a paragraph of `VERIFY.md`. Every future transparent thing —
particles, glass, fades, fog, a health bar in world space — will hit it.

It should become a short `docs/transparency.md` AND a shared
`godot/shaders/pixel_transparent.gdshaderinc` carrying the three rules as
code, so the next transparent shader starts correct instead of starting over:

1. the post quad cannot see you; you quantize yourself
2. blend against what is behind you IN THE SHADER and snap the result —
   hardware alpha blending averages two palette entries into a colour that is
   not one, and took the look check from 3/3 to 0/3 with nothing visibly wrong
3. be `unshaded`, or the lighting multiplies your snapped colour off-palette
4. `depth_draw_never` if you need the depth buffer to keep holding what is
   behind you

`pixel_water.gdshader` is the worked example and should be referenced as one.

### 4. The polish list, in order of visible payoff

- **Per-material ramp selection.** Snap within a ramp rather than freely
  across the palette: pick the ramp from the surface, the step from the
  shading band. Removes the last chatter and makes an outline a real step down
  a ramp instead of an Oklab nudge that sometimes lands on the same colour.
  Needs a per-object id in a buffer — the same mechanism as the outline mask.
- **Dithering.** `dither: bayer4` is in the look file and implemented in the
  python reference, not in the shader. Ordered dithering between two ramp
  steps is what gives a gradient pixel-art texture instead of a hard band.
- **Light-aware outlines.** One darkness for every edge is the flattest
  possible choice. Dark on the shadow side, a light rim on the lit side, none
  where contrast is already high.
- **A sky backdrop for the showcase scenes.** Neither has sky above its
  horizon; a gradient plane behind the far ridge would fix both and is the
  cheapest visual win left.

---

## Decisions already made, with reasons. Do not re-litigate without one.

- **Real-time, not baked.** The game is a real 3D Godot project and the look
  is applied on the way to the screen. An earlier version of this repo baked
  sprites in Blender and was deleted; baking cannot give per-asset art
  direction at runtime, which is the whole reason for the approach.
- **Forward+** (pending the spike above).
- **The post-process is a spatial shader on a full-screen quad**, not a
  canvas_item shader on a ColorRect. Depth and normals exist only in the 3D
  pass; a 2D shader can quantize but can never draw an outline.
- **The look is implemented twice**, in GLSL and in python, and
  `./check.sh oracle` diffs them. Two implementations of one rule drift, and
  drift here is invisible — both halves go on producing plausible pixel art,
  just not the same pixel art. Keep the python one in step.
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
  bundled interpreter, and a pipeline needing `pip install` before it can
  check a PNG is a pipeline nobody runs.

---

## Open questions, for the session after next

- **UI at 640x360.** Deliberately left open — the owner considers it a
  per-project design choice. The structural question is whether the HUD lives
  inside the SubViewport (quantized, pixel font, authentic) or outside at
  native resolution (crisp, visually detached). Both are defensible; they are
  not interchangeable.
- **Characters.** Considered low-risk: Red Giraffe's TowerKeep shows animated
  characters working well in an equivalent pipeline. The specific things to
  check when it comes up are skeletal animation driven by the stepped clock
  rather than by delta, and silhouette readability at roughly 30px tall.
- **Performance at real scale.** Every number is from 69 meshes with no
  physics, no scripts and no audio, on one M5. The mask pass renders the scene
  a second time; that is the thing to watch first.
- **Level authoring.** Scenes are python in Blender. Fine for showcases, not
  for a game.

---

## How to get your bearings in ten minutes

```sh
./check.sh view grove        # look at it; Q toggles the whole look off
./check.sh view mare
./check.sh oracle            # the two implementations still agree
./check.sh bench             # what it costs
./check.sh anim              # 60 distinct frames a second vs 13
./check.sh debug edges       # what the outline pass finds
```

`VERIFY.md` lists everything that has actually been run, and — more usefully —
the measurements that were wrong before they were right, and the four scene
bugs that were never in a shader.
