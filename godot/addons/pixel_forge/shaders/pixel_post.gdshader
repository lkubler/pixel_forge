shader_type spatial;
render_mode blend_mix, unshaded, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled;

// Writing ALPHA at the end is what classifies this as TRANSPARENT, and that
// classification is load-bearing. Left opaque, the quad renders in the opaque
// pass and every transparent surface in the scene disappears -- not drawn
// over, gone, with no error anywhere. Godot copies the screen just before
// drawing whatever asked for the copy, so an opaque quad is handed a frame
// that predates the transparent pass and then presents it as the final image.
// Transparent, with render_priority pinned to the maximum, it sorts after the
// water and the copy contains it.

// The whole look, applied once to the composited frame.
//
// It has to be a SPATIAL shader on a full-screen quad, not a canvas_item
// shader on a ColorRect, and that is not a style preference: depth and normals
// exist only in the 3D pass. A canvas_item shader cannot read either, so the
// 2D version of this file can quantize but can never draw an outline.
//
// Forward+ only. hint_normal_roughness_texture does not compile under Mobile
// or Compatibility -- it resolves to a buffer those renderers never write.

#include "res://shaders/oklab.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D normal_tex : hint_normal_roughness_texture, filter_nearest;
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

vec3 view_normal(vec2 uv) {
	return texture(normal_tex, uv).xyz * 2.0 - 1.0;
}

bool is_edge(vec2 uv, mat4 inv_proj) {
	float d0 = view_depth(uv, inv_proj);
	vec3 n0 = view_normal(uv);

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
		if (dot(n0, view_normal(uv1)) < normal_threshold) {
			return true;
		}
	}
	return false;
}

vec3 snap_to_palette(vec3 lab) {
	// Takes Oklab, not sRGB, and reads the palette already in Oklab. The
	// previous version converted all 32 entries on every pixel -- the same
	// table, recomputed 57,600 times a frame, for something that changes only
	// when the artist edits the look. Two cube roots per entry per pixel was
	// the single most expensive thing in the shader.
	float best = 1e9;
	int chosen = 0;
	for (int i = 0; i < palette_size; i++) {
		vec3 d = texelFetch(palette_oklab_tex, ivec2(i, 0), 0).rgb - lab;
		float dd = dot(d, d);
		if (dd < best) {
			best = dd;
			chosen = i;
		}
	}
	return texelFetch(palette_tex, ivec2(chosen, 0), 0).rgb;
}

void fragment() {
	// SCREEN_TEXTURE is linear in the 3D pass; every step below is defined on
	// sRGB values, and ALBEDO is converted back on the way out. Skip either
	// conversion and the palette match is done against numbers that look
	// nothing like the colours anybody chose.
	vec3 srgb = pf_linear_to_srgb(texture(screen_tex, SCREEN_UV).rgb);
	bool edge = outlines_enabled && is_edge(SCREEN_UV, INV_PROJECTION_MATRIX)
		&& (!mask_enabled || texture(mask_tex, SCREEN_UV).a > 0.5);

	if (debug_mode == 1) {
		srgb = edge ? vec3(1.0) : vec3(0.0);
	} else if (debug_mode == 2) {
		srgb = vec3(fract(view_depth(SCREEN_UV, INV_PROJECTION_MATRIX)));
	} else if (debug_mode == 3) {
		srgb = view_normal(SCREEN_UV) * 0.5 + 0.5;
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
		if (posterize_levels > 0) {
			// Flat bands BEFORE the palette match. Free nearest-match across a
			// smooth gradient is chaotic -- two neighbours a hair apart fall
			// either side of a decision boundary and land on different entries,
			// so a curved surface comes out speckled instead of shaded.
			// Bands spent across the range the IMAGE occupies, not across all
			// possible lightness. Cutting 0..1 when the frame lives in
			// 0.42..0.53 puts almost every band where there is nothing to
			// separate, and the result is one flat colour per object.
			float n = float(posterize_levels);
			float lo = posterize_range.x;
			float hi = max(posterize_range.y, lo + 0.001);
			float t = clamp((lab.x - lo) / (hi - lo), 0.0, 1.0);
			lab.x = lo + (round(t * n) / n) * (hi - lo);
		}
		if (edge) {
			lab.x = max(0.0, lab.x - outline_darken);
		}
		// No trip back through sRGB: the match is an Oklab comparison and the
		// answer is a palette entry, so converting lab->srgb->lab in between
		// was two conversions to arrive at the number already in hand.
		srgb = snap_to_palette(lab);
	}

	ALBEDO = pf_srgb_to_linear(srgb);
	ALPHA = 1.0;
}
