// The look, applied once to the composited frame. The whole post-process
// lives here so that the two renderer variants that include it --
// pixel_post.gdshader and pixel_post_compat.gdshader -- can differ in exactly
// one thing and nothing else: whether the normal-roughness buffer exists.
//
// It has to be a SPATIAL shader on a full-screen quad, not a canvas_item
// shader on a ColorRect, and that is not a style preference: depth and normals
// exist only in the 3D pass. A canvas_item shader cannot read either, so the
// 2D version of this file can quantize but can never draw an outline.
//
// PF_NORMAL_BUFFER is defined by the includer when the renderer has a
// normal-roughness buffer, which means Forward+ and nothing else.
// hint_normal_roughness_texture does not merely return garbage under Mobile
// and Compatibility -- it fails to COMPILE, so the declaration itself has to
// be absent rather than unused. That is the only reason this is a shader
// include and two files rather than one file with a uniform.
//
// Writing ALPHA at the end is what classifies this as TRANSPARENT, and that
// classification is load-bearing -- see docs/transparency.md, rule 1.

#include "res://addons/pixel_forge/shaders/oklab.gdshaderinc"
#include "res://addons/pixel_forge/shaders/pixel_normals.gdshaderinc"
#include "res://addons/pixel_forge/shaders/pixel_transparent.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
#ifdef PF_NORMAL_BUFFER
uniform sampler2D normal_tex : hint_normal_roughness_texture, filter_nearest;
#endif
uniform sampler2D mask_tex : filter_nearest;
uniform sampler2D palette_tex : filter_nearest;
uniform sampler2D palette_oklab_tex : filter_nearest;

uniform int palette_size = 32;
uniform int posterize_levels = 8;
uniform vec2 posterize_range = vec2(0.0, 1.0);
uniform bool quantize_enabled = true;
uniform bool outlines_enabled = true;
uniform bool mask_enabled = true;
uniform float depth_threshold = 0.05;
uniform float normal_threshold = 0.55;
uniform float outline_darken = 0.18;
uniform float hue_shift = 0.0;
uniform float shadow_hue_rad = 4.85;
uniform float light_hue_rad = 1.43;
uniform float chroma_boost = 1.0;

uniform bool atmosphere_enabled = false;
uniform vec3 atmosphere_lab = vec3(0.55, -0.02, -0.06);
uniform float atmosphere_start = 0.2;
uniform float atmosphere_end = 0.8;
uniform float atmosphere_strength = 0.5;
uniform float depth_range = 64.0;

// Where the outline pass gets its normals.
//   0  the normal-roughness buffer. Forward+ only.
//   1  rebuilt from depth, nearer neighbour per axis. The candidate for a
//      renderer-agnostic build, and what a Compatibility variant would use.
//   2  rebuilt by screen-space derivatives. Cannot drive the outline pass at
//      all; reachable only in the normals debug view, to be measured.
//   3  rebuilt from depth by plain forward differences. Doubles every
//      outline, and is here so that stays reproducible rather than remembered.
// `./check.sh normals` renders and diffs all of them.
uniform float dither_strength = 0.0;  // 0 turns ordered dithering off
// Where the final image starts inside the padded viewport, so the dither
// pattern lines up with the cropped frame. See pf_dither.
uniform vec2 dither_offset = vec2(1.0, 1.0);

uniform int normals_source = 0;

uniform int debug_mode = 0;  // 0 look, 1 edges, 2 depth, 3 normals, 4 mask, 5 lit
uniform vec2 texel = vec2(0.003125, 0.0055555556);  // 1/320, 1/180 -- written out because a uniform default must be a literal, not an expression

void vertex() {
	// Clip space directly, so the quad covers the screen whatever the camera
	// is doing. A 2x2 QuadMesh gives VERTEX.xy in -1..1 already.
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float view_depth(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).x;
	vec4 view = inv_proj * vec4(vec3(uv * 2.0 - 1.0, d), 1.0);
	return -(view.z / view.w);
}

vec3 view_normal(vec2 uv, mat4 inv_proj) {
	if (normals_source == 1) {
		return pf_normal_from_depth(depth_tex, uv, texel, inv_proj);
	}
	if (normals_source == 3) {
		return pf_normal_from_depth_naive(depth_tex, uv, texel, inv_proj);
	}
#ifdef PF_NORMAL_BUFFER
	return texture(normal_tex, uv).xyz * 2.0 - 1.0;
#else
	// There is no buffer to fall back TO here, so source 0 means the same
	// thing as source 1. Reconstructing silently rather than failing is the
	// right behaviour: pixel_post.gd picks the source from the renderer, and a
	// scene saved under Forward+ with an inspector value of 0 still has to
	// open under Compatibility.
	return pf_normal_from_depth(depth_tex, uv, texel, inv_proj);
#endif
}

bool is_edge(vec2 uv, mat4 inv_proj) {
	float d0 = view_depth(uv, inv_proj);
	vec3 n0 = view_normal(uv, inv_proj);

	// Scale the depth threshold by how square-on the surface faces the camera.
	// A bare depth difference measures nothing: on a surface slanting away,
	// neighbouring pixels are genuinely far apart in depth with no edge there,
	// so a fixed threshold fires across every curved object and the result is
	// speckle rather than an outline.
	float slope = max(0.06, abs(n0.z));

	vec2 offs[2] = {vec2(texel.x, 0.0), vec2(0.0, texel.y)};
	for (int i = 0; i < 2; i++) {
		vec2 uv1 = uv + offs[i];
		float d1 = view_depth(uv1, inv_proj);
		// Only the NEARER side of a step is marked, so a silhouette is one
		// pixel thick. Marking both sides draws every outline double, which at
		// this resolution is the difference between a drawing and a smudge.
		if (abs(d0 - d1) > depth_threshold / slope && d0 < d1) {
			return true;
		}
		if (dot(n0, view_normal(uv1, inv_proj)) < normal_threshold) {
			return true;
		}
	}
	return false;
}

void fragment() {
	// SCREEN_TEXTURE is linear in the 3D pass; every step below is defined on
	// sRGB values, and ALBEDO is converted back on the way out. Skip either
	// conversion and the palette match is done against numbers that look
	// nothing like the colours anybody chose.
	vec3 srgb = pf_screen_read(screen_tex, SCREEN_UV);
	bool edge = outlines_enabled && is_edge(SCREEN_UV, INV_PROJECTION_MATRIX)
		&& (!mask_enabled || texture(mask_tex, SCREEN_UV).a > 0.5);

	if (debug_mode == 1) {
		srgb = edge ? vec3(1.0) : vec3(0.0);
	} else if (debug_mode == 2) {
		srgb = vec3(fract(view_depth(SCREEN_UV, INV_PROJECTION_MATRIX)));
	} else if (debug_mode == 3) {
		// The one place the derivative variant can be evaluated: it is a
		// property of this fragment's quad and cannot be asked about a
		// neighbour, which is why it cannot drive is_edge.
		vec3 n = normals_source == 2
			? pf_normal_from_depth_deriv(pf_view_pos(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX))
			: view_normal(SCREEN_UV, INV_PROJECTION_MATRIX);
		srgb = n * 0.5 + 0.5;
	} else if (debug_mode == 4) {
		srgb = vec3(texture(mask_tex, SCREEN_UV).a);
	} else if (debug_mode == 5) {
		// the lit frame, untouched -- what the look is being applied TO
	} else if (quantize_enabled) {
		vec3 lab = pf_srgb_to_oklab(srgb);

		if (hue_shift > 0.0 || chroma_boost != 1.0) {
			lab = pf_hue_shift(lab, shadow_hue_rad, light_hue_rad, hue_shift, chroma_boost);
		}
		if (atmosphere_enabled) {
			// Before the bands are cut, not after. Fading a frame that has
			// already been quantized just lifts whole flat regions onto a
			// different palette entry at once, so the distance reads as a
			// series of paper cutouts instead of as air.
			float d = view_depth(SCREEN_UV, INV_PROJECTION_MATRIX) / depth_range;
			float f = smoothstep(atmosphere_start, atmosphere_end, d) * atmosphere_strength;
			lab = mix(lab, atmosphere_lab, f);
		}
		// Before the bands, exactly as the reference does it: the dither
		// perturbs which band a pixel falls into, so applying it afterwards
		// would move pixels off the bands instead of between them.
		lab = pf_dither(lab, FRAGCOORD.xy - dither_offset, dither_strength, posterize_levels);
		// Flat bands BEFORE the palette match. Free nearest-match across a
		// smooth gradient is chaotic -- two neighbours a hair apart fall
		// either side of a decision boundary and land on different entries,
		// so a curved surface comes out speckled instead of shaded.
		lab = pf_posterize(lab, posterize_levels, posterize_range);
		if (edge) {
			lab.x = max(0.0, lab.x - outline_darken);
		}
		// No trip back through sRGB: the match is an Oklab comparison and the
		// answer is a palette entry, so converting lab->srgb->lab in between
		// was two conversions to arrive at the number already in hand.
		srgb = pf_snap_to_palette(palette_tex, palette_oklab_tex, palette_size, lab);
	}

	ALBEDO = pf_screen_write(srgb);
	ALPHA = 1.0;
}
