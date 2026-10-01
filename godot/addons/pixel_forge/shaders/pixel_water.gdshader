shader_type spatial;
render_mode blend_mix, unshaded, depth_draw_never, specular_disabled;

// Back faces culled, unlike the surface shader. Water is authored as a VOLUME
// -- a box whose top face is the waterline and whose sides are the vertical
// cross-section a side-on game cuts through. With culling disabled a box
// blends itself twice, once per face, and the far side shows through as a
// second, darker pass of the same water.

// This is the worked example of all four transparency rules. They are stated
// once, as code, in pixel_transparent.gdshaderinc, and explained in
// docs/transparency.md -- read one of those before writing the next
// transparent shader, because every one of the four fails silently.
//
// `unshaded` is rule 3, and it is not a style choice. This shader computes its
// own colour completely -- depth tint, foam, ripples -- and snaps the result to
// the palette itself. Let the lighting touch it afterwards and every one of
// those snapped colours gets multiplied by a light and lands just off the
// palette: 137 colours that are each a hair away from a legal one, and a look
// check that fails with nothing visibly wrong in the picture.

// Water, on the same two grids as everything else: whole texels in space,
// whole steps in time.
//
// It quantizes ITSELF rather than being quantized by the post pass, and that
// is forced by how Godot works rather than chosen. The screen is copied once,
// after the opaque pass and before the transparent one, so the post quad can
// never see a transparent surface -- it draws first instead, finishes the
// opaque frame, and water lands on top already wearing the same palette.
//
// `depth_draw_never` is deliberate too. The depth buffer must keep holding
// the scene BEHIND the water, because the difference between that depth and
// this fragment's own is how much water a ray passes through -- and that one
// number gives both the shallow-to-deep ramp and the foam along every shore.
// Let the water write depth and it occludes itself, and the difference is
// zero everywhere.

#include "res://addons/pixel_forge/shaders/oklab.gdshaderinc"
#include "res://addons/pixel_forge/shaders/pixel_transparent.gdshaderinc"

uniform sampler2D scene_depth : hint_depth_texture, filter_nearest;
uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform sampler2D palette_tex : filter_nearest;
uniform sampler2D palette_oklab_tex : filter_nearest;
uniform int palette_size = 32;
uniform int posterize_levels = 8;
uniform vec2 posterize_range = vec2(0.0, 1.0);
// The ramp this water snaps within: first palette entry, how many. A count of
// 0 means no ramp and a search of the whole palette, which is what water did
// before -- and it showed, because a surface that blends with everything
// behind it can wander anywhere in the palette as the view through it changes.
uniform ivec2 water_ramp = ivec2(0, 0);

uniform vec3 shallow : source_color = vec3(0.42, 0.63, 0.72);
uniform vec3 deep : source_color = vec3(0.15, 0.27, 0.44);
uniform vec3 foam : source_color = vec3(0.74, 0.85, 0.81);

uniform float texels_per_unit = 32.0;
uniform float anim_time = 0.0;          // the STEPPED clock, never TIME
uniform float depth_fade = 1.4;
uniform float foam_depth = 0.22;
uniform float feature = 5.0;
uniform float stretch = 3.5;   // how much longer a ripple is than it is wide
uniform float refraction = 2.0;   // how far the view through the water bends, in TEXELS
uniform vec2 screen_texel = vec2(0.003125, 0.0055555556);
uniform float speed = 0.5;
uniform float wrinkle_cut = 0.63;
uniform float alpha_shallow : hint_range(0.0, 1.0) = 0.5;
uniform float alpha_deep : hint_range(0.0, 1.0) = 0.93;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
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

void fragment() {
	// How much water lies between the eye and whatever is behind it.
	vec4 behind_view = INV_PROJECTION_MATRIX
		* vec4(vec3(SCREEN_UV * 2.0 - 1.0, texture(scene_depth, SCREEN_UV).x), 1.0);
	float behind = -(behind_view.z / behind_view.w);
	float thickness = max(0.0, behind - (-VERTEX.z));

	// Texel-locked and triplanar, exactly as the surface shader does it, so a
	// horizontal pond and the vertical cross-section a side-on game cuts
	// through one are the same material rather than two.
	vec3 n = abs(normalize(world_normal));
	n = pow(n, vec3(8.0));
	n /= (n.x + n.y + n.z);
	vec3 t = floor(world_pos * texels_per_unit);

	// The drift is floored to whole texels, so wrinkles move in pixel jumps
	// instead of sliding. With the clock stepping time as well this is
	// quantised twice: once in where a ripple can be, once in when it may move.
	vec2 drift = floor(vec2(anim_time * speed * texels_per_unit, 0.0));
	vec2 drift2 = floor(vec2(-anim_time * speed * 0.6 * texels_per_unit,
							  anim_time * speed * 0.25 * texels_per_unit));

	// Stretched along the flow. Isotropic noise thresholds into round blobs
	// and reads as gravel, not water; a ripple is long and thin, and the
	// stretch is what turns the same noise into one.
	// Stretched along X, which is also the axis the drift runs along. Stretch
	// the other way and the ripples elongate INTO the screen, which under any
	// tilted rig draws them as vertical streaks down the water.
	vec2 sq = vec2(1.0 / (feature * stretch), 1.0 / feature);
	float a = value_noise((t.xz + drift) * sq) * n.y
			+ value_noise((t.xy + drift) * sq) * n.z
			+ value_noise((t.zy + drift) * sq) * n.x;
	vec2 sq2 = sq / 2.2;
	float b = value_noise((t.xz + drift2) * sq2) * n.y
			+ value_noise((t.xy + drift2) * sq2) * n.z
			+ value_noise((t.zy + drift2) * sq2) * n.x;

	// A wrinkle is a THRESHOLD, not a gradient. Pixel-art water is made of
	// hard little bands of light that appear and vanish; a smooth highlight
	// quantised afterwards gives soft blobs that crawl instead.
	float wrinkle = step(wrinkle_cut, a * 0.65 + b * 0.35);

	float d = clamp(thickness / depth_fade, 0.0, 1.0);
	vec3 c = mix(shallow, deep, d);

	// A shore is simply where there is almost no water left, which the same
	// depth difference already says. The foam costs nothing extra.
	float shore = 1.0 - smoothstep(0.0, foam_depth, thickness);
	c = mix(c, foam, max(shore, wrinkle * (0.35 + shore * 0.5)));

	// Refraction: shift where we look through the water, by the ripples
	// themselves, in WHOLE texels. A sub-texel shift would reintroduce exactly
	// the sliding the texel lock exists to prevent.
	//
	// The guard matters more than the offset. Shifted blindly, the sample can
	// land on something in FRONT of the water -- the bank, a rock, the sky
	// above the far shore -- and that geometry gets smeared into the pond,
	// which reads as a glitch rather than as refraction. Sampling the depth at
	// the offset point and falling back when it is nearer than the water keeps
	// the bending to things that are genuinely under it.
	vec2 bend = floor(vec2((a - 0.5), (b - 0.5)) * refraction) * screen_texel;
	vec2 look_uv = SCREEN_UV + bend;
	vec4 bent_view = INV_PROJECTION_MATRIX
		* vec4(vec3(look_uv * 2.0 - 1.0, texture(scene_depth, look_uv).x), 1.0);
	if (-(bent_view.z / bent_view.w) < -VERTEX.z) {
		look_uv = SCREEN_UV;
	}

	// Blend HERE, against what is behind, and only then snap -- never by
	// letting the hardware blend an already-snapped colour.
	//
	// Alpha blending is an average of two colours, and the average of two
	// palette entries is not a palette entry. Handing this surface to the
	// hardware blender put every frame off-palette and the look check went
	// from 3/3 to 0/3 with nothing visibly wrong. Mixing first and quantizing
	// the result keeps the guarantee, and ALPHA stays at 1.
	float a_mix = max(mix(alpha_shallow, alpha_deep, d), max(shore, wrinkle * 0.7));
	vec3 behind_rgb = pf_screen_read(screen_tex, look_uv);
	c = mix(behind_rgb, c, a_mix);

	// The same banding and the same palette the post pass uses, applied here
	// because the post pass cannot reach this surface.
	vec3 lab = pf_posterize(pf_srgb_to_oklab(c), posterize_levels, posterize_range);

	vec3 snapped = water_ramp.y > 0
		? pf_snap_in_span(palette_tex, palette_oklab_tex, water_ramp.x, water_ramp.y, lab)
		: pf_snap_to_palette(palette_tex, palette_oklab_tex, palette_size, lab);
	ALBEDO = pf_screen_write(snapped);
	ALPHA = 1.0;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
}
