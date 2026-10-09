shader_type spatial;
render_mode specular_disabled;

// Surface detail that lands on the pixel grid, with no UVs anywhere.
//
// Two things make this work, and both come from the camera being orthographic
// at a fixed scale.
//
// TEXEL LOCK. One world unit is always exactly `texels_per_unit` screen
// pixels, so a pattern evaluated on a world-space grid of that spacing lands
// one texel per pixel and stays there. This is the same idea as snapping the
// camera, applied to surfaces: an ordinary texture minifies and magnifies with
// distance and angle, lands between pixels, and turns to mush that no amount
// of nearest-neighbour filtering recovers.
//
// TRIPLANAR. The pattern is projected from world space along all three axes
// and blended by the surface normal, so a box, a cylinder and a lathe all take
// the same material with no unwrapping and no seams. That is what makes a
// scene buildable out of primitives in minutes: place a shape, name a
// material, done.
//
// The patterns are procedural rather than image files on purpose. They are
// pixel-locked by construction, they need no import settings to get wrong,
// and a material library is then just numbers -- which means it lives in the
// look file with everything else.

uniform vec3 albedo : source_color = vec3(0.5, 0.5, 0.5);
uniform vec3 tint : source_color = vec3(0.4, 0.4, 0.4);
uniform float tint_mix : hint_range(0.0, 1.0) = 0.0;

uniform int pattern = 0;          // 0 flat 1 gravel 2 plates 3 bricks 4 planks 5 weave
uniform float texels_per_unit = 32.0;
uniform float feature = 3.0;      // feature size, in texels
uniform float contrast : hint_range(0.0, 0.5) = 0.10;
uniform float seed = 0.0;
// This surface's entry in the material profile table: which ramp it snaps
// within, and the lightness range its bands are spent across. -1 for both
// from the look.
uniform int profile_id = -1;
// Per OBJECT, not per material: whether this instance gets the bold ink
// border (outline.bold in the look). Set with PixelPost.set_bold(). An instance
// uniform, so a hundred plants share one material and still differ here.
// Compatibility has no normal buffer to carry it, so it is not declared there.
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
instance uniform float pf_bold = 0.0;
#define PF_BOLD pf_bold
#else
#define PF_BOLD 0.0
#endif
// How many materials the id has room for (the library's max_materials,
// Materials.steps()); the channel is cut into twice that, for the bold flag.
uniform float profile_steps = 32.0;

// An authored texture, for art that arrives with its colour in an atlas.
//
// Everything else here projects a pattern from world space precisely so that
// nothing needs UVs. This is the exception, and it exists because a model from
// an asset pack keeps all of its colour in a texture: the panels, the stripes
// and the warning lights are texels, not geometry, so ignoring the atlas turns
// a detailed module into one flat shape.
//
// filter_nearest and no mipmaps, like every other sampler in this pipeline --
// an atlas is a grid of flat regions and interpolating across their borders
// bleeds one region's colour into its neighbour, which at this resolution is
// the difference between a panel line and a smear.
//
// The post pass still quantizes whatever comes out, so a sampled colour lands
// on the palette exactly as a procedural one does. The texture decides WHICH
// colour a face is, not what colours exist.
uniform sampler2D albedo_tex : source_color, filter_nearest, repeat_enable;
uniform bool use_texture = false;

// A surface that is its own light source.
//
// Not a glow and not a bloom: EMISSION is added to the lit colour and the post
// pass then snaps the result like any other pixel, so a lamp lands on the
// BRIGHT END OF ITS OWN RAMP and stays a colour the palette has. That is what a
// drawn light source looks like -- a flat shape in the lightest two or three
// entries of its ramp, with no halo at all, because a halo in pixel art is
// drawn as a shape too and not as a falloff.
//
// It lights nothing but itself. Godot needs real GI for an emissive surface to
// illuminate its surroundings, which this pipeline has off -- so a glowing lamp
// is a `lamp` material for the object and a PixelLight beside it for the light,
// and those are two separate decisions on purpose: the colour a lamp IS and the
// colour it CASTS are not always the same, and a pixel artist picks them apart.
uniform float emission : hint_range(0.0, 4.0) = 0.0;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21) + seed);
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1, 0)), f.x),
			   mix(hash21(i + vec2(0, 1)), hash21(i + vec2(1, 1)), f.x), f.y);
}

float pattern_at(vec2 t) {
	// t is in TEXELS, already whole numbers -- see the note about the lock.
	if (pattern == 1) {
		// gravel / grass: two octaves, the finer one at one texel so there is
		// always something happening at the pixel level
		return value_noise(t / feature) * 0.65 + hash21(t) * 0.35;
	} else if (pattern == 2) {
		// plates: panel seams with a rivet at each corner
		vec2 cell = t / (feature * 4.0);
		vec2 g = abs(fract(cell) - 0.5);
		float seam = step(0.46, max(g.x, g.y));
		float rivet = step(length(fract(cell) - 0.5) * 2.0, 0.12);
		return 0.55 - seam * 0.35 + rivet * 0.3 + hash21(t) * 0.08;
	} else if (pattern == 3) {
		// bricks: every other row offset by half a brick
		vec2 b = vec2(feature * 4.0, feature * 2.0);
		float row = floor(t.y / b.y);
		vec2 c = vec2(t.x + mod(row, 2.0) * b.x * 0.5, t.y) / b;
		vec2 g = abs(fract(c) - 0.5);
		float mortar = step(0.44, max(g.x, g.y));
		return 0.6 - mortar * 0.4 + hash21(floor(c)) * 0.2;
	} else if (pattern == 4) {
		// planks: long grain along x, a dark line between boards
		float board = floor(t.y / (feature * 3.0));
		float edge = step(0.9, fract(t.y / (feature * 3.0)));
		return 0.6 + value_noise(vec2(t.x / (feature * 6.0), board * 7.0)) * 0.3
			 - edge * 0.35;
	} else if (pattern == 5) {
		// weave / thatch: alternating short strokes
		vec2 c = floor(t / feature);
		float dir = mod(c.x + c.y, 2.0);
		float s = mix(fract(t.x / feature), fract(t.y / feature), dir);
		return 0.5 + (s - 0.5) * 0.7;
	}
	return 0.5;
}

void fragment() {
	// Sharpened triplanar weights. A soft blend smears two projections
	// together over a wide band, and a smeared pattern is exactly the mush
	// this whole shader exists to avoid.
	vec3 n = abs(normalize(world_normal));
	n = pow(n, vec3(8.0));
	n /= (n.x + n.y + n.z);

	// THE LOCK: the world position, floored onto the texel grid. Everything
	// downstream reads whole texel coordinates, so a pattern feature can only
	// begin and end on a pixel boundary.
	vec3 t = floor(world_pos * texels_per_unit);

	float v = pattern_at(t.zy) * n.x
			+ pattern_at(t.xz) * n.y
			+ pattern_at(t.xy) * n.z;

	// The pattern moves LIGHTNESS, and mostly lightness. The posterize step
	// downstream cuts lightness into bands, so detail expressed that way
	// becomes real pattern in the final image instead of being averaged off.
	vec3 c = mix(albedo, tint, clamp(v * tint_mix, 0.0, 1.0));
	if (use_texture) {
		// The atlas replaces the colour but NOT the pattern: the procedural
		// value still modulates lightness a little, so a large flat region
		// keeps some surface rather than reading as paper. contrast is the
		// knob, and a textured material usually wants a smaller one.
		c = texture(albedo_tex, UV).rgb;
	}
	ALBEDO = c * (1.0 + (v - 0.5) * 2.0 * contrast);
	if (emission > 0.0) {
		// From the material's own colour rather than from a second one. A lamp
		// whose emission is a different hue from its albedo reads as two
		// objects in the same place once the palette snap has banded both.
		EMISSION = ALBEDO * emission;
	}
	// The profile this surface uses, smuggled out through the roughness
	// channel of the normal buffer so the post pass can snap within one ramp
	// instead of across the whole palette.
	//
	// It costs nothing: this shader is `specular_disabled`, so roughness is
	// written to the buffer and never read by the lighting. The alternative
	// was a second scene render for an id buffer, like the outline mask, and
	// that mask already costs 0.8 ms -- paying it twice for a number that fits
	// in a channel nobody was using would be hard to justify.
	//
	// Encoded in steps of 1/(2 * profile_steps) rather than 1/255. The buffer
	// is 8-bit, and a value that has to survive a round trip through it wants
	// more room than one least-significant bit so the decode can round rather
	// than hope. The low profile_steps codes are the profile (the project's
	// `max_materials`; the code 0 means none), the top half is the
	// bold-border flag, which rides along for free for the same reason the id
	// does. At 32 materials that is 64 codes, four levels each; at 64 it is
	// 128 codes, two levels each, and an 8-bit round trip still lands within a
	// quarter of a code -- half would misread. That is why 64 is the cap.
	ROUGHNESS = (float(profile_id + 1) + (PF_BOLD > 0.5 ? profile_steps : 0.0)) / (2.0 * profile_steps);
	METALLIC = 0.0;
}
