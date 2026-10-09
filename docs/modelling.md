# How to model for this

Written for somebody who would rather not be modelling at all.

The whole point of this pipeline is that it does the parts of art that are
hardest to do consistently — colour, shading, outlines, surface detail — and
leaves you only the part a computer cannot do: **form**. So the short version
is:

> Model the shape. Name a material. Stop.

Everything below is the long version of knowing when to stop.

---

## The one thing you have to get right

**The silhouette.**

At the resolutions this renders at, the outline is most of what a viewer
actually reads. The character test measured it: a figure **27 pixels tall**
still read as a walking person, and what made it read was its outline, not its
shading. A shape that is unclear in silhouette cannot be rescued by any amount
of detail, colour or lighting, because none of those survive at that size.

So the test for any piece of geometry is: **does this change the outline at the
size it will be drawn?** If not, it is not in the picture.

You can check that directly instead of guessing:

```sh
./check.sh debug edges      # exactly what the outline pass finds
```

White is an outline that gets drawn, grey is one deliberately skipped. If the
detail you just modelled is not in that view, it is not in the frame either.

---

## Sizes, so you know when to stop

The default is **32 pixels per world unit**. That gives you:

| in the world | on screen |
|---|---|
| 1 unit | 32 px |
| a 1.8-unit person | 58 px |
| a 2-unit crate | 64 px |
| 1/16 unit | 2 px |

**Two pixels is the smallest thing that reads.** Below about 1/16 of a unit you
are modelling something nobody will ever see. Decide how big a thing is on
screen *before* you model it, and let that set your detail budget.

`python3 tools/figure.py <frame.png>` measures how many pixels tall the subject
actually came out, because "about 30 pixels" is worth checking rather than
estimating off a magnified screenshot where everything looks legible.

If a thing needs more detail than its size allows, the answer is usually to
draw the camera closer (a rig with a bigger `frame_px`), not to model finer.

---

## The ladder

Work down this list and stop at the first rung that gets you what you need.
Most objects stop at rung 1.

### 1. A primitive and a material name

A box, a cylinder, a prism, a lathe. Give it a material name from the library.
Done.

This is not a shortcut — it is the authoring model. Both showcase scenes are
built almost entirely this way, and `pixel_surface.gdshader` projects the
material's pattern from world space, so there is nothing to unwrap and nothing
to import.

### 2. Shape it until the silhouette reads

Add geometry only where it changes the outline: a chimney, a notch, an
overhang, a lean. The tree canopies in `grove` are three overlapping blobs
rather than one sphere for exactly this reason — the overlaps give the
silhouette irregular notches, and the notches are what the outline pass draws.

**Make it angular, not smooth.** Flat shading is forced throughout, because
smooth normals average across a face boundary and soften the creases the
outline pass is looking for. A chamfer gives you a drawn line for free; a
rounded bevel gives you nothing and costs polygons. A smooth-shaded low-poly
model loses most of its own outlines and reads as a blob.

### 3. Give it a material per colour

Model the whole chair as **one object** and give it a **material slot per
colour**, named after a library material:

```
chair          one object
  slot "wood"    the legs
  slot "cloth"   the seat
```

That is it. The runtime reads the material NAME off each surface and looks it
up, so one mesh can carry as many colours as it has slots. Do not paint it, do
not vertex-colour it, do not pick shades: the name is the whole instruction and
the look decides what it means.

#### How a surface finds its material

Two answers, tried in order:

1. **The surface material's name.** Name a slot `wood` and it takes the
   library's `wood`. This is the path to use.
2. **The nearest library material by colour**, in Oklab. A slot called
   `some_metal_thing` coloured grey lands on the library's grey. This is what
   makes art from an asset pack usable without a mapping table written by
   hand: make it roughly the right colour and the project's palette supplies
   the exact one.

A surface with no material at all resolves to nothing, keeps whatever the
importer gave it, renders obviously wrong and warns. That is deliberate — a
surface quietly defaulting to `stone` is a mistake nobody ever finds.

Name before colour, and that order matters. A name survives a change of
palette and a colour does not — `bark` still means bark when the forest becomes
a moon, while `#8B5A2B` just finds whatever is least unlike it. A name also
carries what a colour cannot: a material here is a colour AND a pattern AND a
ramp, and no shade of brown says whether you meant planks or earth.

So use colour matching as what it is — a fallback that gets borrowed art
working in one step — and name your own slots.

There used to be a third route: the object's own name, as `thing__material`.
It is gone. A node name is the first thing somebody renames in an editor and
Godot mangles it on duplicate, and keeping it meant this repo's own assets
took a path no imported asset ever would — so the showcase scenes were
exercising something no project would use.

`./check.sh slots` builds `blender/make_chair.py`, one object with three slots,
and asserts that two resolve by name and one by colour.

#### Objects with lots of colours: buttons, panels, furniture

A slot per colour is cheap, but it is not free: each one is a separate surface
and a separate draw call. The question is still whether the colour region is
worth having at all.

| the region is | do this |
|---|---|
| its own shape, ~4px or more | a material slot of its own |
| several small marks on one flat face | one quad with a motif texture |
| under ~2px | leave it out |

A chair with wooden legs and a fabric seat is one object with two slots. A
control panel with eight buttons and a readout is **not** nine slots — at 32
pixels per unit those buttons are one or two pixels each. Make the panel face a
quad with an authored texture instead; that is the motif case, and it is what
the asset packs do for every panel line, stripe and warning light they have.

The test is the same as everywhere else: **does it change the silhouette?** A
handle that sticks out is geometry. A painted stripe is a texture. A button
flush with a panel is a texture. A button that protrudes far enough to break
the outline is geometry again.

### 4. Let the material do the surface

Brick courses, plank seams, gravel, weave, panel lines: all of these are a
`pattern` in the material library, locked to the texel grid. **Never model
them.** A modelled mortar line is a line that will land between pixels; a
procedural one is exactly one pixel wide by construction.

### 5. A texture, only for a motif

Reach for an authored image only when the thing has **meaning rather than
surface**: a sign, a face, a logo, a decal. Something that has to be *drawn*
because no pattern can generate it.

When you do:

- author it at the texel density — 32 px across for a 1-unit quad
- give the material **no ramp** (see below)
- it still gets quantized like everything else: the texture decides which
  colour a face is, not what colours exist

`look/textures/sign.png` and the `sign` material are the worked example, and
`tools/make_atlas.py` draws it.

---

## Colour, without being a colourist

You mostly do not choose colours. You choose a **ramp** — the run of palette
entries a material shades along — and the look does the rest.

Three rules, all learned by getting them wrong:

- **A character wants a ramp nothing else in the scene is using.** The demo
  walker was put on the same ramp as the ground and became invisible: a figure
  the colour of the floor it stands on. At 30 pixels the silhouette is doing
  all the work and it can only do that against something.
- **Ground wants a ramp *and* a pattern.** It is one flat colour over a large
  area, so it needs a ramp to stay coherent and a procedural pattern to stop
  reading as paper.
- **Check a material against what is BEHIND it, not against the palette
  strip.** This mistake has now been made three times here: a character put on
  the ground's ramp and vanished into the floor, water put on the sky's, and a
  chair's seat put on the sky's so it came out the colour of the background it
  stood against. Every one of them passed the palette check while being
  invisible, because landing on the wrong palette entry is still landing on a
  palette entry.
- **A motif wants no ramp at all.** A ramp constrains a surface to one coherent
  run, which is right for a material that *is* one colour and exactly wrong for
  a texture whose job is to carry several. The sign was first given the `wood`
  ramp and its gold arrow vanished into the wood run — a blank plank that
  passed every check.

`./check.sh pairing` verifies a look aims only at colours its own palette
contains, and will tell you if a material names a ramp that is not there.

---

## Form, and the one thing geometry still has to do

Everything above is about colour, and colour is most of it. There is exactly
one thing left that only the MESH can supply, and it is worth knowing before
you model a character.

**A flat-shaded face has one normal, so it takes one colour.** A torso modelled
as a single box is a single flat shape in the final frame, and no amount of
lighting changes that — measured on the test walker, a rim light swept from 1.1
to 16.0 energy moved twelve pixels and then stopped moving any, because there
is no curvature anywhere for a light to graze. Everything here is deliberately
flat-shaded (smooth normals round off the creases the outline pass looks for),
so this is structural rather than a setting.

Two things give a form volume, and neither is lighting:

- **Contact shading**, which is free and automatic. It darkens where forms MEET
  — the neck, the armpit, the gap between two legs, where an arm crosses a
  torso — by stepping down the material's own ramp. It needs no normals, which
  is exactly why it works on flat geometry. You get it by *having* contacts:
  an arm modelled flush against a torso has none, and an arm that overlaps it
  in depth has several.
- **More faces where you want more values.** A bevel, a chamfer or one extra
  loop is the only way to make a single surface carry two shades. This is the
  one place where adding geometry buys something the look cannot.

So: keep the primitive count low everywhere it does not matter, and spend it on
the few forms that have to read as round — a head, a shoulder, a helmet.
`./check.sh debug contact` shows what the contact pass found; thin lines mean it
is working, and a form with none of them is a form with nothing to grip.

---

## Materials can do three more things

All three are fields in `look/materials.json` and none of them touches the
mesh.

- **`specular`** gives a material a highlight: a hard little shape at the top
  of a form, in a palette colour, not a gloss. For what is wet, polished, metal
  or alive — an eye, a blade, a helmet, a puddle. Leave it off for stone, earth
  and bark, where a highlight reads as a mistake. `specular_tight` controls how
  small it is; raise it if the highlight is a region rather than a glint.
  `./check.sh highlight`.
- **`emission`** makes a surface its own light source. It lands on the bright
  end of its own ramp, so a lamp is a flat shape in the lightest two or three
  entries with no halo — which is how a drawn light source looks, because a
  halo in pixel art is drawn as a shape too. **It lights nothing but itself.**
  A glowing lamp is this material for the object *plus* a `PixelLight` beside
  it for the light it casts, and keeping them apart is right anyway: the colour
  a lamp IS and the colour it CASTS are often different.
  `./check.sh emissive`.
- **`cycle`**, in the look rather than the material, rotates the colours within
  one ramp on the stepped clock. Water, lava, a rune that pulses. The ramp has
  to be ORDERED for it — dark to light reads as a wave travelling through the
  surface, and a ramp of unrelated colours reads as flicker.
  `./check.sh cycle`.

---

## How many materials, and names that mean one you have

Two more fields, at the top of `look/materials.json` rather than per material.

- **`max_materials`** (32 by default) is how many materials the project can
  have. Each surface's material rides to the post pass as a code in the
  8-bit roughness channel, one of that many (0 means none, so 32 holds 31),
  and the bold-border flag doubles the count. Raise it per project when the
  art needs it: at 64 that's 128 codes of two levels each, and an 8-bit round
  trip still lands within a quarter of a code (half would misread). The addon
  caps it at 64 and warns when the library outgrows it.
- **`aliases`** map a slot name to a material the library already has:
  `"boot": "leather"`. A model can name its parts for what they are without
  every name costing a material, and without falling through to the nearest
  colour, which knows nothing of patterns or ramps (boots that land on "loose
  rock" get its gravel and its ramp).

**More materials is not more look.** Every material is another colour family,
pattern and ramp choice on screen, and a frame reads as one place because
there are few of them. So a new material wants a reason the ones you have
can't give: a surface that behaves differently in light (glows, glints, has a
pattern none has), not just a slightly different hue. A hue is an alias. A
different world is a different palette, swapped in whole, not added to.

## Lights are art direction too

A light in this pipeline can name a **ramp**, and it changes what a light is
able to do.

Without one, a coloured light can only change a surface's LIGHTNESS: a warm
torch on green grass makes brighter green, because every surface is confined to
the run of entries its own material declared. Naming a ramp puts that ramp in
the running for every surface the light reaches, so the torch can warm the
stone instead of just brightening it.

- `PixelLight` is a point light, `PixelSpotLight` a cone.
- `color_from_ramp` is on by default and should usually stay on: it takes the
  light's colour from the brightest entry of the ramp it paints with, so a
  light physically cannot aim the frame at a colour the palette lacks.
- **Give every light that shares an art direction the same ramp.** Four open
  ramps exist in total, and each is searched on every ramped pixel, so twenty
  torches on one warm ramp cost what one does.

`./check.sh torch` shows the difference between a light that names a ramp and
one that does not.

---

## Using a downloaded asset pack

Most art you did not make keeps all of its colour in a TEXTURE ATLAS, and this
pipeline ignores textures by design. So the first render of a pack asset is
usually a shock, and the fix is one line.

Measured on KayKit Adventurers (`Knight.glb`, 9 meshes, 23 joints, one material
named `knight`):

- **Straight in, it is a two-colour blob.** All 9 surfaces resolve by
  nearest-colour, and nearest-colour has almost nothing to go on because the
  pack's `albedo_color` is a flat base under a texture. Helmet and tunic both
  land on the same library entry. It is on-palette and it is unusable.
- **Add ONE material to the library named after the pack's material, pointing
  at the pack's own atlas, and it comes back entirely.** Helmet, visor, face,
  armour, belt, gauntlets and sword grip all read, inside the 32-colour
  palette, at 90 pixels tall. All 9 surfaces then resolve BY NAME.

```json
"knight": {
  "albedo": "#8a8a8a",
  "pattern": 0,
  "contrast": 0.05,
  "texture": "look/textures/knight_texture.png"
}
```

Three things about that entry, each of which costs a render to discover:

- **The key is the NAME.** It has to match the material name inside the glTF —
  `tools/gltf.py <file>` prints them. Match it and the fallback never runs.
- **The path is REPO-RELATIVE, not `res://`.** `sync_look.py` copies the file
  into the Godot project and rewrites the path; a path that already starts with
  `res://` is taken to mean "already in the project" and is skipped, and the
  material then silently falls back to its flat albedo.
- **No `ramp`.** An atlas spans the whole palette on purpose, and a ramp
  confines a surface to one run — which would undo exactly the per-face colour
  the texture was brought in for. This is the one case where a material should
  name no ramp at all.

`contrast` near zero is usually right too: the procedural pattern still
modulates lightness, and on a figure that reads as dirt.

What you do NOT get from a pack this way is a ramp per part, so a character is
as coherent as its atlas already was. Splitting it — a `knight_armour` material
on some surfaces and `knight_cloth` on others — is a modelling job, and only
worth it when a part has to be re-art-directed independently.

---

## The order to actually work in

1. **Block it out** with primitives at the right *size*. Check the size with
   `tools/figure.py`.
2. **Look at `./check.sh debug edges`.** Does the silhouette read? Fix the
   shape until it does.
3. **Name materials.** Split meshes only where the colour has to change.
4. **Look at it quantized** — `./check.sh shot` or `./check.sh view <scene>`.
   This is the only view that matters, because it is the one the game shows.
5. **Check the contacts** — `./check.sh debug contact`. A form that reads as
   flat usually has nothing touching anything.
6. **Texture last, and rarely.**

---

## Things you never have to do

Worth stating explicitly, because they are most of what modelling usually
costs and none of them apply here:

- unwrap UVs
- split a model into one object per colour
- paint or bake textures
- bake ambient occlusion, lightmaps or normal maps
- smooth-shade or set up smoothing groups
- pick colours per object
- model surface detail
- bake or place a light where something glows — `emission` on the material
- re-export when the art direction changes

The one exception to "never model detail" is the note on form above: add faces
where a surface has to carry more than one shade, and nowhere else.

The glTF carries materials for **nothing but their names**: no colour, no
roughness, no texture of theirs is ever read. Each surface's material name is
looked up in the library, and the look decides what it means. That is the
whole asset contract.
