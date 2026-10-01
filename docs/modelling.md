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

### 3. Split the mesh where the colour changes

A material applies to a whole mesh, so **two colours means two meshes.** That
is the only reason to split a model.

Do not paint it, do not vertex-colour it, do not pick colours per object. Name
a material and the look decides what that means — which is what lets the same
model work in two games with different palettes.

#### What "split the mesh" actually means

One Blender **object** becomes one glTF node, becomes one `MeshInstance3D`,
takes exactly **one material**. The material is named in the object's own name,
after a double underscore.

So a model is not a mesh — it is a group of objects, one per colour. A tree in
`grove` is four of them:

```
oak_trunk__bark
oak_canopy0__foliage
oak_canopy1__foliage
oak_canopy2__foliage
```

Export them together, and the Godot side splits each name on the `__` and looks
the second half up in the material library.

**Blender material slots do not work.** The exporter is run with
`export_materials="NONE"`, and the runtime assigns with `material_override`,
which replaces every surface on a mesh at once. Two slots on one object get you
one material, silently. Colour regions have to be separate objects.

#### Objects with lots of colours: buttons, panels, furniture

Three strategies, and the right one is decided by **how big the colour region
is on screen**, not by how it was modelled.

| the region is | do this |
|---|---|
| its own shape, ~4px or more | a separate object with its own material |
| several small marks on one flat face | one quad with a motif texture |
| under ~2px | leave it out |

A chair with wooden legs and a fabric seat is **two objects** —
`chair_frame__wood` and `chair_seat__cloth`. A table with a metal base and a
timber top is two. That is the common case and it is as simple as it sounds.

A control panel with eight buttons and a readout is **not** ten objects. At 32
pixels per unit those buttons are one or two pixels each; modelling them buys
geometry nobody can see and ten draw calls. Make the panel face a quad with an
authored texture instead — that is exactly the motif case, and it is what the
KayKit packs do for every panel line, stripe and warning light they have.

The decision is the same one as everywhere else in this document: **does it
change the silhouette?** A handle that sticks out is an object. A painted
stripe is a texture. A button flush with a panel is a texture. A button that
protrudes far enough to break the outline is an object again.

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
- **A motif wants no ramp at all.** A ramp constrains a surface to one coherent
  run, which is right for a material that *is* one colour and exactly wrong for
  a texture whose job is to carry several. The sign was first given the `wood`
  ramp and its gold arrow vanished into the wood run — a blank plank that
  passed every check.

`./check.sh pairing` verifies a look aims only at colours its own palette
contains, and will tell you if a material names a ramp that is not there.

---

## The order to actually work in

1. **Block it out** with primitives at the right *size*. Check the size with
   `tools/figure.py`.
2. **Look at `./check.sh debug edges`.** Does the silhouette read? Fix the
   shape until it does.
3. **Name materials.** Split meshes only where the colour has to change.
4. **Look at it quantized** — `./check.sh shot` or `./check.sh view <scene>`.
   This is the only view that matters, because it is the one the game shows.
5. **Texture last, and rarely.**

---

## Things you never have to do

Worth stating explicitly, because they are most of what modelling usually
costs and none of them apply here:

- unwrap UVs
- paint or bake textures
- bake ambient occlusion, lightmaps or normal maps
- smooth-shade or set up smoothing groups
- pick colours per object
- model surface detail
- re-export when the art direction changes

The glTF carries **no materials at all, only names**: an object called
`thing__material` is split on the double underscore and looked up in the
library. That is the whole asset contract.
