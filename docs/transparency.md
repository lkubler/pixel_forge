# Transparency

Everything transparent in this pipeline has to carry the look itself. This is
the single hardest-won constraint in the repo, it took six isolation runs to
pin down, and every one of its failure modes is **silent** — nothing errors,
nothing warns, and the picture usually still looks plausible.

The rules live as code in
`godot/addons/pixel_forge/shaders/pixel_transparent.gdshaderinc`, so the next
transparent shader starts correct instead of starting over.
`pixel_water.gdshader` is the worked example of all four.

---

## Why: the post pass cannot see you

**Godot copies the screen once, after the opaque pass and before the
transparent one.**

That one sentence causes all of it. The post-process quad reads
`hint_screen_texture`, so the copy it gets is a picture of the opaque scene and
nothing else. There is no sorting that fixes this — the copy is taken before
any transparent surface has been drawn, whatever order the transparent
surfaces are then drawn in.

The first version of the post pass sorted the quad LAST among transparents,
which is the obvious choice: apply the look after everything else. The result
was that every transparent object in the scene disappeared. Not drawn over:
gone, with no error anywhere, because the quad covered the whole frame with a
copy taken at a moment when the water did not exist yet.

The fix is the opposite of the obvious one. The quad sorts **first** among
transparent surfaces (`render_priority = -128`): it finishes the opaque frame,
quantizes it, and gets out of the way. Transparent surfaces then draw on top of
an already-quantized picture — and because the post pass can never reach them,
each one has to apply the look to itself.

One scene render, and transparency works.

---

## The four rules

### 1. You quantize yourself

The post quad cannot see you, so snap to the palette in your own fragment
shader, with the same posterize step the post pass uses.
`pf_snap_to_palette` and `pf_posterize` in the shared include are exactly those
two steps, so there is one implementation and not a second one to drift.

### 2. Blend in the shader, then snap, and keep ALPHA at 1

**The average of two palette entries is not a palette entry.**

Hardware alpha blending averages your colour with the frame behind it, after
your shader has finished. So every snapped, legal colour you produce gets
mixed into something that is not on the palette, and the blend happens where no
shader can reach it.

This is the one that cost the most. Handing the water to the hardware blender
put 137 off-palette colours into the frame and took the look check from 3/3 to
0/3 **with nothing visibly wrong in the picture** — every colour was a hair off
a legal one, which is invisible to the eye and fatal to the guarantee.

Instead: sample what is behind you with `pf_screen_read`, mix in the shader,
snap the result, and write `ALPHA = 1.0`. You are opaque as far as the hardware
is concerned; the transparency is something you computed.

### 3. Be `unshaded`

You computed and snapped a final colour. Letting the lighting multiply it
afterwards lands every entry a hair off the palette — the same failure as rule
2, arriving by a different route.

### 4. `depth_draw_never`, if you read depth

Only if you need the depth buffer to keep holding what is behind you — which
you do if you read thickness, as water does to get its shallow-to-deep ramp and
its shoreline foam from one subtraction. Write depth and you occlude yourself,
and the difference comes out zero everywhere.

---

## Two more silent failures worth knowing

**A `hint_depth_texture` sampler in an OPAQUE material makes the object
vanish.** No error. Water has to be transparent for its depth read to work at
all, which is not a stylistic choice.

**The screen texture is not the same colour space on every renderer.** Under
Forward+ it arrives linear and `ALBEDO` is expected linear. Under
Compatibility neither is true, and the two directions do not even have the
same answer. That is why the shared include has `screen_is_linear` and
`albedo_is_linear` as separate uniforms, set from GDScript off the live
renderer rather than guessed at. Conflating them shifts every colour in the
frame; see `docs/web-export.md`.

---

## The shape of a transparent shader here

```glsl
shader_type spatial;
render_mode blend_mix, unshaded, depth_draw_never;

#include "res://addons/pixel_forge/shaders/oklab.gdshaderinc"
#include "res://addons/pixel_forge/shaders/pixel_transparent.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform sampler2D palette_tex : filter_nearest;
uniform sampler2D palette_oklab_tex : filter_nearest;
uniform int palette_size = 32;
uniform int posterize_levels = 8;
uniform vec2 posterize_range = vec2(0.0, 1.0);

void fragment() {
	vec3 mine = /* whatever this surface is */;
	vec3 behind = pf_screen_read(screen_tex, SCREEN_UV);
	vec3 c = mix(behind, mine, coverage);          // rule 2: blend HERE

	vec3 lab = pf_posterize(pf_srgb_to_oklab(c), posterize_levels, posterize_range);
	ALBEDO = pf_screen_write(
		pf_snap_to_palette(palette_tex, palette_oklab_tex, palette_size, lab));
	ALPHA = 1.0;                                    // rule 2: never blend
}
```

From GDScript, every transparent material needs the palette, the posterize
settings, and both colour-space flags —
`Materials._build_water` is the example.

## How you find out you got it wrong

`./check.sh look <frame.png>`, or any check that ends in "N/N pass the look".
A frame that breaks any of these rules comes back with a handful of
off-palette colours, each a tiny distance from a legal one, and looks
completely fine on screen. That is the whole reason the palette check exists.
