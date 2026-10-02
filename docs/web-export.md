# Web export, and how far away it actually is

itch web builds use the **Compatibility** renderer. The pipeline was Forward+
only, for one specific reason, and this is the record of testing whether that
had to be true.

**Short answer: the shader problem is solved and measured. The renderer
problem is not, and it is bigger than the shader problem was.**

Reproduce any of this with `./check.sh normals` and `./check.sh compat`.

---

## The original blocker

`hint_normal_roughness_texture` does not merely return garbage outside
Forward+ — it **fails to compile**:

```
SHADER ERROR: 'hint_normal_roughness_texture' is only available when using
the Forward+ renderer.
```

It fails whether or not the sampler is ever read, so the declaration itself has
to be absent. `hint_depth_texture` **is** implemented under Compatibility.

So the question was: can the outline pass get its normals from the depth
buffer instead?

---

## Normals from depth: measured

The hypothesis was that it should work here specifically, because everything
in this pipeline is **flat shaded** — `blender/common.py` forces it
deliberately, since smooth normals round off the creases the outline pass looks
for. On flat geometry a reconstructed normal is the true face normal rather
than an approximation of one.

That turned out to be right about the normals and wrong about what follows from
them.

### Three reconstructions, and why only one of them is usable

**Screen-space derivatives** — `normalize(cross(dFdx(p), dFdy(p)))`, the
textbook approach and the one the original hypothesis named. It cannot be used
here at all. `dFdx` and `dFdy` are properties of the 2x2 fragment quad the GPU
happens to be shading, not functions of a coordinate, so they can only ever
report the normal at the **current** fragment. The outline pass has to compare a
pixel's normal against its neighbour's, and there is no way to ask this for the
neighbour. It also makes the answer constant across each 2x2 block, which at
320x180 is a two-pixel quantization of exactly the quantity a one-pixel outline
is detected from.

**Plain forward differences** — sample depth at `uv`, `uv+dx`, `uv+dy`, cross
the two differences. Excellent on flat interiors and catastrophic at
silhouettes, where the neighbour belongs to a surface metres away and the cross
product describes a plane that is not in the scene. Measured against the
buffer, on the side-on demo:

| | |
|---|---|
| median angle | 0.00° |
| 90th percentile | 2.04° |
| 99th percentile | 124.95° |

94.1% of the frame within 5°, which sounds like a pass and is not. The outline
pass found a normal discontinuity on *both* sides of every silhouette and drew
every outline twice: **691 real edges kept, 699 invented.** At this resolution
that is the difference between a drawing and a smudge.

**Nearer neighbour per axis** — five taps, and along each axis take whichever
neighbour is closer to this pixel in depth. This is the same reasoning the
depth test in `is_edge` already uses: at a silhouette one of the two neighbours
is on this surface and the other is far behind it, so measuring the gradient
against the far one describes a plane spanning the gap. Choosing the nearer one
keeps the gradient on this surface right up to its own edge.

That is what the addon ships, as `pf_normal_from_depth`.

### What it costs

On the side-on demo, swapping the buffer for the reconstruction:

| | buffer | reconstructed |
|---|---|---|
| edges kept | — | 689 / 691 (99.7%) |
| edges invented | — | 0 |
| finished frame | — | 57,598 / 57,600 pixels identical |

Which looked like a complete success, and was not representative. The demo
scene is built from Godot's own primitives, which are **smooth shaded** — the
opposite of the premise. On the flat-shaded showcase scene the picture is
honest:

**grove, 640x360, flat-shaded geometry from Blender:**

| | nearer neighbour | plain forward |
|---|---|---|
| edges kept | 2635 / 3316 (79.5%) | 2580 (77.8%) |
| edges invented | 307 (9.3%) | 2417 (72.9%) |
| finished frame | 229,412 / 230,400 identical (99.57%) | — |

So ~20% of outlines are lost. Decomposing that by disabling the normal test, so
only depth discontinuities can fire:

| grove, silhouettes only | |
|---|---|
| edges kept | 1172 / 1253 (93.5%) |
| edges invented | 17 (1.4%) |

**The loss is concentrated entirely in interior creases, and the reason is
structural.** A silhouette is a discontinuity in depth, and depth is exactly
what the reconstruction has. A crease is a discontinuity in *normal* across a
surface that is *continuous in depth* — there is no step for the reconstruction
to see, so it blurs the normal across the crease over a pixel or two and the
dot product never drops far enough to fire. Depth-derived normals cannot see a
crease sharply, by construction.

### What that means for art direction

Three options, and this is a deliberate choice rather than a bug to fix later:

- **Desktop keeps the buffer.** Interior creases are exact. Nothing changes.
- **Web takes silhouette-only outlines.** Turn the normal test off entirely
  under Compatibility: 93.5% of silhouettes, 1.4% spurious, and no half-missing
  creases. Predictable and clean, and a legitimately different, flatter look.
- **Web takes the reconstruction as-is.** 79.5% of all edges including most
  creases, 9.3% spurious. More detail, less consistency.

Nothing picks between these but an eye, and they have not been judged side by
side in motion.

An unexplored fourth option: a crease is a discontinuity in the *gradient* of
depth, so a second-derivative test on depth could in principle find creases
without normals at all. That is research, and it was not attempted.

---

## The renderer problem, which is not solved

With the post shader split into a core include plus two thin variants —
`pixel_post.gdshader` declaring the normal buffer, `pixel_post_compat.gdshader`
not — **the whole pipeline compiles and runs under Compatibility**:

```
$ godot --path godot --rendering-method gl_compatibility -- --scene grove
OpenGL API 4.1 Metal - Compatibility - Using Device: Apple - Apple M5
[scene] grove: 69 meshes materialised
```

No shader errors. That is real progress and it is as far as it goes, because
the frame that comes out is not the frame Forward+ produces.

### Colour space

Under Compatibility the screen texture and the `ALBEDO` write are not the same
colour space as Forward+, and — this is the part that cost time — **the two
directions do not have the same answer**. Sweeping all four combinations on
grove, against the addon's palette:

| screen linear | albedo linear | off-palette pixels |
|---|---|---|
| no | no | 61,458 |
| no | yes | 228,795 |
| **yes** | **no** | **8,114** |
| yes | yes | 228,795 |

Hence `screen_is_linear` and `albedo_is_linear` as two separate uniforms in
`pixel_transparent.gdshaderinc`, set from the live renderer. The remaining
8,114 are each 1–3 least-significant-bits off their palette entry, which is a
framebuffer precision question that has not been chased down.

### …and for a long time the table was not wired up

Both uniforms were being set from one function, `PixelPost.screen_is_linear()`,
in `pixel_post.gd` and again in `materials.gd`. Under Compatibility that
returned false for both, which is the **(no, no)** row — the second-worst of
the four. So the sweep above was run, the answer was written down here, in
`docs/transparency.md`, in the addon README and in the handover, and the code
went on running the wrong row for weeks.

Nothing caught it because nothing could. Under Forward+ both answers are true,
so every desktop frame and every check in this repo was unaffected; the only
build that saw it was the one nobody runs. And its symptom is every colour in
the frame sitting a hair off its palette entry, which looks like nothing.

Re-run on today's code, the sweep reproduces:

| screen linear | albedo linear | off-palette pixels |
|---|---|---|
| no | no | 60,234 ← what the code was doing |
| no | yes | 228,795 |
| **yes** | **no** | **6,663** ← what it does now |
| yes | yes | 228,795 |

`screen_is_linear()` now returns true unconditionally and `albedo_is_linear()`
carries the renderer test. The remaining 6,663 are the 1–3 LSB question above:
six colours, each 0.001–0.007 from its nearest allowed entry.

This does **not** move picture parity, and it was never going to — the
paragraph below is still the whole story. It closes the colour-space row and
nothing else.

### The part that makes this a project rather than a fix

Palette conformance was the wrong thing to optimise. Measured against the
Forward+ **picture**, every one of those four combinations is 51/255 or worse
in mean channel difference, and the best is 14% of pixels identical. The frame
is mostly on-palette and it is a different picture: brighter, flatter, the
tree canopies broken, and **no outlines visible at all**.

The lit frame — `--debug 5`, before any look math runs — already differs
between the two renderers by a mean of 33/255. So the gap is in the lighting
and the scene render itself, not in the post-process. That is where a web port
would have to start, and it is a bigger job than the normals question was.

### Status

| | |
|---|---|
| normals without the buffer | **solved**, measured, shipped |
| shaders compile under Compatibility | **yes** |
| colour-space handling | the right row is now actually wired up; 1–3 LSB outstanding |
| lighting parity | **no** — 33/255 mean on the lit frame |
| outlines under Compatibility | **no** — not visible in the frame at all |
| a web build that looks like the desktop build | **not yet** |

`./check.sh compat` runs the same scene under both renderers, reports the gap,
and writes a side-by-side to `/tmp/pf_compat_sheet.png`. It is expected to fail
today; the failure is the measurement.
