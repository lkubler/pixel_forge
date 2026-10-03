# pixel_forge

A 3D Godot game, rendered as pixel art in real time. Not baked sprites — the
game is a real 3D project and the look is applied on the way to the screen,
which is what makes per-asset art direction, dynamic shadows and a moving light
possible at all.

## Install

Copy `addons/pixel_forge/` into your project and enable it in
**Project → Project Settings → Plugins**. Nothing else is copied: the addon
ships its own look, palette, material library and camera rigs, so it produces a
correct frame in a project that contains nothing but the addon.

Enabling it also checks the project settings the look depends on and prints
what is wrong and why. It does not change them for you — they are project-wide
and you may have meant it.

## Use

Drop a **PixelStage** node into a scene and put your 3D world under it as
children. That is the whole integration:

```
Main
└── PixelStage          rig_name "three_quarter", target (0, 0.5, 0)
    ├── Box             PixelMesh, material_name "brick"
    └── Ground          PixelMesh, material_name "grass", outlined off
```

PixelStage reads the look, builds a SubViewport at the authoring resolution,
makes the camera and the lights the look asks for, moves your children into the
render world, and blits the result to the window at a whole-number zoom.

**PixelMesh** is a MeshInstance3D that takes its material from the library by
name — a dropdown of what is actually in the library — and carries an
`outlined` checkbox. There are no UVs anywhere and no textures to import: the
surface shader projects from world space, so a material is a NAME and a
transform. Model an object with a **material slot per colour**, named after a
library material; a slot whose name the library does not have falls back to
the nearest library material by colour, which is what makes an asset pack work
without a mapping table. The same name means a different colour under a different palette,
which is how a scene gets re-art-directed without being re-exported.

A material may also name a **ramp**: the run of palette entries it shades
along. The post pass then snaps within that run rather than across the whole
palette, so a shading band stays on one material's colours and an outline is
one real step down the ramp instead of an Oklab nudge that can land back on the
colour it started from. Palettes built by `tools/ramp.py` carry their ramp
spans already; a median-cut palette has none and everything falls back to
searching the whole thing.

**A bold border** marks what the player can interact with: a constant ring in
one dark palette colour, outside the object's visible silhouette, with no say
from the light. `PixelPost.set_bold(mesh, true)` per object, and the look turns
it on with `"outline": {"bold": {"px": 1, "ramp": "ink"}}` (absent, the loop is
off and costs nothing). The flag is an instance uniform written into the normal
buffer next to the material id, so it needs no material of its own, no extra
render, and is never drawn onto something standing in front of the object.
Forward+ only; `./check.sh debug edges` shows it in magenta.

**Levels** are ordinary Godot scenes. `PixelStage` keeps your geometry under
its own `level` node, separate from the camera and lights, and `PixelLevel`
saves and loads that node as a `.tscn` you can open and arrange in the editor.
A level stores what things ARE -- geometry and material names -- not what they
look like: materials are re-applied from the look on load, which is what lets
the same level be re-art-directed by swapping a palette.

A material may also name an authored **texture**, sampled at the model's own
UVs. That is the exception to "nothing has UVs", and it is for motifs that have
to be drawn rather than projected: a sign, a face, a decal. The post pass
quantizes the result exactly as it does a procedural colour -- the texture
decides which colour a face is, not what colours exist. A textured material
should NOT name a ramp unless it maps to a single flat region, because a ramp
constrains it to one run and a motif's whole job is to carry several.

Supply your own look by putting it at `res://look/look.json` (and materials at
`res://look/materials.json`, rigs in `res://look/rigs/`). Anything you do not
supply falls back to the addon's copy in `defaults/`.

## The wiring that is not guessable

Every row below was found the hard way, and not one of them announces itself.
They are the reason this is an addon rather than a folder of files to copy:
each one is encapsulated now, and this table is here so that nobody has to
rediscover them when something inevitably has to be changed.

| thing | why |
|---|---|
| post material `render_priority = -128` | Godot copies the screen once, after opaque and before transparent. Sorted last, the quad covers the frame with a copy taken before transparent geometry existed, and every transparent surface vanishes with no error. Sorted FIRST it finishes the opaque frame and gets out of the way. |
| outline mask on visual layer 2 | the mask SubViewport's camera culls to that layer, and its ALPHA is the mask. That is what makes an outline a per-asset decision instead of a global one. |
| `content_scale_size`, not `Window.size` | the root viewport reports the WINDOW size, not the 3D render size. |
| the class-cache reimport in `check.sh` | a new `class_name` without it fails as "could not find type", which reads as a code error and is not one. |
| Forward+ in project settings | `hint_normal_roughness_texture` does not compile anywhere else. See `docs/web-export.md` — the addon now ships a Compatibility variant, but the picture is not yet the same picture. |
| MSAA, screen-space AA and TAA all off | each averages neighbouring samples, which is the one thing a pixel must never do. |
| include guards, never `#pragma once` | Godot's shader preprocessor knows exactly one pragma. On any other it abandons preprocessing for the whole shader and the error is `Tokenizer: Unknown character '#'`, pointing at the first directive of the INCLUDING file — a syntax error reported in a file that has nothing wrong with it. |
| profile ids come from the material NAME | they are written into the roughness channel and therefore into anything serialised. Allocated in the order materials were first requested, a level saved as a `.tscn` baked in ids that addressed different profiles next run. |
| a level's materials are re-applied, never saved | a `material_override` set on a node inside an instanced sub-scene is not serialised unless that node has an owner, and giving it one stops the sub-scene being an instance. Levels store names; the look decides what they mean. |
| the ramp id rides the roughness channel | the post pass needs to know which material a pixel came from, and the only buffer it can read that from is normal-roughness. The surface shader is `specular_disabled`, so roughness is written and never read — but only once `Environment.reflected_light_source` is DISABLED. Left on, reflection blur is driven by roughness and writing an id into it moves the lit frame on 31% of pixels. |
| a light names a RAMP, not a colour | a surface snaps within the run of palette entries its material declared, so a coloured light can only change a surface's LIGHTNESS. A `PixelLight` names a ramp, which joins the set the post pass always searches, and the lit colour then decides per pixel whether it has become near enough to land there. Four such ramps, shared across every light that names one, because each is searched on every ramped pixel. |
| an emissive surface lights only ITSELF | Godot needs real GI for emission to illuminate anything around it, and this pipeline has reflections and GI off — deliberately, since the ramp id rides the roughness channel. So a glowing object is an `emission` material for the thing you see plus a `PixelLight` for the light it casts. Two decisions on purpose: the colour a lamp IS and the colour it CASTS are often different. |
| contact shading measures against the TANGENT PLANE | comparing raw depths reports every surface tilted away from the camera as a crevice — half of any sample ring genuinely is nearer on a tilted plane, so no bias rescues it. It fired on 32% of a frame. A sample on the same flat surface sits ON the plane whatever its angle, so the plane test needs no correction at all. |
| contact shading is skipped at the far plane | the background has no geometry, so the normal buffer reads zero there, which decodes to a normal pointing (-1,-1,-1) and makes every neighbour look like an occluder. Left in, it fired on 98.6% of a frame of a character against open sky. |
| specular rides a SECOND ROW of the profile texture | row 0 is full — ramp start, count and both band limits. A second row beats a second texture for one more pair of bytes, and beats a `light()` function in the surface shader, which would mean reimplementing Godot's whole lighting model to add one term to it. |
| the specular half-vector is one uniform for the whole frame | only because the camera is ORTHOGONAL: every ray is parallel, so the view direction is a constant (0,0,1) in view space. Under a perspective camera this has to be computed per fragment from the reconstructed view position. |
| `screen_is_linear` / `albedo_is_linear` | Forward+ hands the post pass linear values and wants linear back. Compatibility does not, and the two directions do not even have the same answer. Getting it wrong shifts every colour in the frame and leaves the palette check failing by a hair on every pixel, with nothing visibly wrong. |

## What is in here

```
plugin.cfg, plugin.gd      the addon, and the project-settings check
src/look.gd                the look file, and the palette as two textures
src/materials.gd           the material library, by name
src/pixel_stage.gd         the SubViewport, the blit, the drop-in node
src/pixel_camera.gd        the pixel-snapped orthographic camera
src/pixel_clock.gd         the 12fps stepped animation clock
src/pixel_post.gd          the post pass and the outline mask viewport
src/pixel_mesh.gd          a mesh that names its material
src/pixel_level.gd         levels saved and loaded as ordinary .tscn scenes
src/pixel_animator.gd      drives an AnimationPlayer from the stepped clock
shaders/pixel_post.gdshader         Forward+ variant
shaders/pixel_post_compat.gdshader  Compatibility variant
shaders/pixel_post_core.gdshaderinc the look itself, shared by both
shaders/pixel_surface.gdshader      texel-locked triplanar surfaces
shaders/pixel_water.gdshader        the worked example of transparency
shaders/pixel_transparent.gdshaderinc  the four transparency rules, as code
shaders/pixel_normals.gdshaderinc   normals rebuilt from the depth buffer
shaders/oklab.gdshaderinc           the colour space everything measures in
defaults/                  look, materials and rigs, so an empty project works
```

## Making art for it

`docs/modelling.md` is the short answer: model the shape, name a material,
stop. The long answer is mostly about knowing when to stop — the silhouette is
what reads at these sizes, two pixels is the smallest detail worth modelling,
surface texture belongs to the material rather than the geometry, and an
authored image is only for a motif that has to be drawn rather than generated.

## Two things to read before changing a shader

- `docs/transparency.md` — the post quad cannot see a transparent surface, so
  every transparent thing carries the look itself. Four rules, all of which
  fail silently.
- `docs/web-export.md` — what the Compatibility renderer can and cannot do, and
  exactly how far a web build currently is from the desktop picture.
