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
// One texel per ramp: r = first palette entry, g = how many. ramp_count 0
// means the palette has no ramps and every pixel snaps across all of it.
uniform sampler2D ramp_tex : filter_nearest;
uniform int ramp_count = 0;
// One texel per MATERIAL: r = first palette entry of its ramp, g = how many
// (0 for none), b and a = the lightness range its bands are spent across, with
// a of 0 meaning "use the global range".
uniform sampler2D profile_tex : filter_nearest;
uniform int profile_count = 0;
// How far outside its own ramp a pixel is allowed to be dragged before the
// ramp is abandoned and the whole palette is searched again. In SQUARED Oklab
// distance, so 0.02 is about 0.14 apart.
//
// This exists because of the atmosphere. Haze pulls a distant surface toward
// the sky colour, and a wheat ramp contains no sky colours at all -- so
// constraining the search to the ramp quietly deleted the distance fade and
// left the far field as flat as the near one. Comparing the two distances
// says what a depth threshold could not: this pixel has genuinely stopped
// being the colour of its material, so stop insisting that it is.
uniform float ramp_tolerance = 0.02;
// The ramp the sky and the haze belong to, or -1 for none.
//
// The background is not geometry, so it writes no ramp id, and before this it
// fell through to a search of the whole palette and landed on whatever was
// nearest in Oklab. On grove that was the water ramp and the stone ramp: the
// sky rendered in lake and rock colours while the palette's own four-entry sky
// ramp went entirely unused.
//
// It is also added to the search for every ramped surface, which is what makes
// the atmosphere work. Haze moves a distant surface toward the sky colour, and
// the sky ramp is where that colour actually lives -- so a hazed pixel can
// reach it without any threshold, any depth test or any contour. On a near
// surface the sky entries are far away in Oklab and never win, so it costs
// those pixels nothing but the search.
uniform int sky_ramp = -1;

uniform int palette_size = 32;
uniform int posterize_levels = 8;
uniform vec2 posterize_range = vec2(0.0, 1.0);
uniform bool quantize_enabled = true;
uniform bool outlines_enabled = true;
uniform bool mask_enabled = true;
uniform float depth_threshold = 0.05;
uniform float normal_threshold = 0.55;
uniform float outline_darken = 0.18;
// Which way the key light points, in VIEW space, because the normal buffer is.
// Pushed every frame by pixel_post.gd, since the camera moves.
uniform vec3 key_dir_view = vec3(0.0, 0.0, 1.0);
// A light rim on the lit side of an edge instead of the same dark line all the
// way round. One darkness for every edge is the flattest possible choice:
// a drawn outline is dark where the form turns away from the light and bright
// where it catches it, and that single difference does more for volume than
// any amount of extra shading band.
uniform bool outline_lit_rim = false;
// Skip the outline where the picture already has this much lightness
// difference across the edge, in Oklab L. An outline between a bright sky and
// a dark tree is drawing a line that was already there, and at this resolution
// it reads as a thickened silhouette rather than as definition. 0 never skips.
uniform float outline_skip_contrast = 0.0;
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

uniform float dither_strength = 0.0;  // 0 turns ordered dithering off
// Where the final image starts inside the padded viewport, so the dither
// pattern lines up with the cropped frame. See pf_dither.
uniform vec2 dither_offset = vec2(1.0, 1.0);

// Where the outline pass gets its normals.
//   0  the normal-roughness buffer. Forward+ only.
//   1  rebuilt from depth, nearer neighbour per axis. The candidate for a
//      renderer-agnostic build, and what a Compatibility variant would use.
//   2  rebuilt by screen-space derivatives. Cannot drive the outline pass at
//      all; reachable only in the normals debug view, to be measured.
//   3  rebuilt from depth by plain forward differences. Doubles every
//      outline, and is here so that stays reproducible rather than remembered.
// `./check.sh normals` renders and diffs all of them.
uniform int normals_source = 0;

uniform int debug_mode = 0;  // 0 look, 1 edges, 2 depth, 3 normals, 4 mask, 5 lit, 6 ramps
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

int read_profile(vec2 uv) {
	// Decoded from the roughness channel the surface shader wrote. Rounding
	// rather than truncating is the point of encoding in steps of 1/32: an
	// 8-bit round trip moves the value a little, and a truncate would drop a
	// ramp to its neighbour on exactly the pixels where it mattered.
	if (profile_count <= 0) {
		return -1;
	}
#ifdef PF_NORMAL_BUFFER
	int id = int(round(texture(normal_tex, uv).w * 32.0)) - 1;
	return (id >= 0 && id < profile_count) ? id : -1;
#else
	// No normal buffer means no roughness channel to have smuggled it through.
	// Under Compatibility every pixel snaps across the whole palette with the
	// global band range, exactly as it did before any of this. See
	// docs/web-export.md.
	return -1;
#endif
}

ivec2 ramp_span(int id) {
	// (start, count) for a ramp id, straight out of the lookup texture.
	vec2 span = texelFetch(ramp_tex, ivec2(id, 0), 0).rg;
	return ivec2(int(span.x * 255.0 + 0.5), int(span.y * 255.0 + 0.5));
}

int nearest_in_span(vec3 lab, int start, int count, out float best) {
	best = 1e9;
	int chosen = start;
	for (int i = 0; i < count; i++) {
		vec3 d = texelFetch(palette_oklab_tex, ivec2(start + i, 0), 0).rgb - lab;
		float dd = dot(d, d);
		if (dd < best) {
			best = dd;
			chosen = start + i;
		}
	}
	return chosen;
}

float edge_contrast(vec2 uv, float l_here) {
	// The biggest lightness step to any of the four neighbours, measured on the
	// LIT frame rather than on the quantized one -- the question is whether the
	// picture already separates these two surfaces, and after banding it would
	// be the quantizer's answer rather than the image's.
	//
	// Four taps, and they only happen on pixels the edge test already marked,
	// which is around 1% of a frame.
	float worst = 0.0;
	vec2 offs[4] = {vec2(texel.x, 0.0), vec2(-texel.x, 0.0),
					vec2(0.0, texel.y), vec2(0.0, -texel.y)};
	for (int i = 0; i < 4; i++) {
		float l = pf_srgb_to_oklab(pf_screen_read(screen_tex, uv + offs[i])).x;
		worst = max(worst, abs(l_here - l));
	}
	return worst;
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

bool is_edge(vec2 uv, mat4 inv_proj, float d0, vec3 n0) {
	// d0 and n0 are handed in rather than read here. fragment() needs both for
	// the atmosphere, the background test and the lit rim, and a normal
	// rebuilt from depth is five taps and five inverse-projection multiplies
	// -- so recomputing them per caller meant paying for the centre pixel
	// three times over to arrive at the same number.

	// Scale the depth threshold by how square-on the surface faces the camera.
	// A bare depth difference measures nothing: on a surface slanting away,
	// neighbouring pixels are genuinely far apart in depth with no edge there,
	// so a fixed threshold fires across every curved object and the result is
	// speckle rather than an outline.
	float slope = max(0.06, abs(n0.z));

	float step_limit = depth_threshold / slope;

	vec2 offs[2] = {vec2(texel.x, 0.0), vec2(0.0, texel.y)};
	for (int i = 0; i < 2; i++) {
		vec2 uv1 = uv + offs[i];
		float d1 = view_depth(uv1, inv_proj);
		// Only the NEARER side of a step is marked, so a silhouette is one
		// pixel thick. Marking both sides draws every outline double, which at
		// this resolution is the difference between a drawing and a smudge.
		if (abs(d0 - d1) > step_limit && d0 < d1) {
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

	// The centre pixel's depth, normal and profile, read ONCE.
	//
	// Each of the three used to be fetched by every consumer that wanted it:
	// the depth three times (is_edge, the atmosphere, the background test),
	// the normal twice (is_edge and the lit rim) and the profile twice (the
	// band range and the ramp span). Under normals_source 1 a single normal is
	// five depth taps and five inverse-projection multiplies, so this was the
	// most expensive arithmetic in the shader being repeated to arrive at a
	// number already in hand.
	float d_here = view_depth(SCREEN_UV, INV_PROJECTION_MATRIX);
	vec3 n_here = view_normal(SCREEN_UV, INV_PROJECTION_MATRIX);
	int pid = read_profile(SCREEN_UV);

	bool edge_found = outlines_enabled
		&& is_edge(SCREEN_UV, INV_PROJECTION_MATRIX, d_here, n_here)
		&& (!mask_enabled || texture(mask_tex, SCREEN_UV).a > 0.5);

	// An outline that knows about the light. Decided on the LIT frame, before
	// any of the look has moved the colours around.
	//
	//   skipped   where the picture already separates the two surfaces
	//   rim up    where the surface faces the key light
	//   step down everywhere else, which is the old behaviour
	bool edge = edge_found;
	if (edge && outline_skip_contrast > 0.0
			&& edge_contrast(SCREEN_UV, pf_srgb_to_oklab(srgb).x) > outline_skip_contrast) {
		edge = false;
	}
	bool rim_up = false;
	if (edge && outline_lit_rim) {
		rim_up = dot(normalize(n_here), normalize(key_dir_view)) > 0.0;
	}

	if (debug_mode == 1) {
		// White is an outline that gets drawn, GREY is one the edge test found
		// and skip_contrast threw away. Showing only the first would make a
		// deliberately-skipped outline look like an outline the pass failed to
		// find, which are two completely different bugs.
		srgb = edge ? vec3(1.0) : (edge_found ? vec3(0.45) : vec3(0.0));
	} else if (debug_mode == 2) {
		srgb = vec3(fract(d_here));
	} else if (debug_mode == 3) {
		// The one place the derivative variant can be evaluated: it is a
		// property of this fragment's quad and cannot be asked about a
		// neighbour, which is why it cannot drive is_edge.
		vec3 n = normals_source == 2
			? pf_normal_from_depth_deriv(pf_view_pos(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX))
			: n_here;
		srgb = n * 0.5 + 0.5;
	} else if (debug_mode == 6) {
		// Which ramp each pixel was snapped within. Black is "no ramp", and a
		// surface showing black that should not is the first thing to check
		// when a material refuses to shade the way its ramp says it should.
		srgb = pid < 0 ? vec3(0.0) : vec3(float(pid + 1) / float(max(1, profile_count)));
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
			float f = smoothstep(atmosphere_start, atmosphere_end,
								 d_here / depth_range) * atmosphere_strength;
			lab = mix(lab, atmosphere_lab, f);
		}
		// Before the bands, exactly as the reference does it: the dither
		// perturbs which band a pixel falls into, so applying it afterwards
		// would move pixels off the bands instead of between them.
		lab = pf_dither(lab, FRAGCOORD.xy - dither_offset, dither_strength, posterize_levels);

		// The band range can be overridden per material. One range for a whole
		// frame is listed in VERIFY.md as a sharp edge and the sign is what
		// made it concrete: the demo spends its bands across L 0.10..0.60,
		// where its geometry lives, and an authored motif at L 0.76 was
		// clamped into the top band and snapped back onto the board behind it.
		vec2 band_range = posterize_range;
		if (pid >= 0) {
			vec4 prof = texelFetch(profile_tex, ivec2(pid, 0), 0);
			if (prof.a > 0.0) {
				band_range = vec2(prof.b, prof.a);
			}
		}
		// Flat bands BEFORE the palette match. Free nearest-match across a
		// smooth gradient is chaotic -- two neighbours a hair apart fall
		// either side of a decision boundary and land on different entries,
		// so a curved surface comes out speckled instead of shaded.
		lab = pf_posterize(lab, posterize_levels, band_range);
		// Snap WITHIN this surface's ramp when it has one.
		//
		// Searching the whole palette for the nearest entry lets a shading band
		// wander between ramps: two neighbouring steps on one material can land
		// on colours belonging to two different materials, which is where the
		// last of the chatter comes from. Constraining the search to the ramp
		// the surface declared makes a shading band a run along one ramp, which
		// is what a pixel artist would have drawn.
		//
		// It also fixes outlines properly. outline.darken_L steps down in Oklab
		// and re-snaps, so on an already-dark object the darkened colour can
		// land on the entry it started from and the outline simply disappears
		// -- which is why darken_L had to be raised to 0.34, a workaround for
		// not having ramps. With a ramp there is an INDEX to move, so an
		// outline is one real step down it and cannot land on itself.
		bool on_ramp = false;
		int idx = 0;
		int start = 0;
		int count = 0;
		// Whether `idx` already holds the answer for this exact `lab`, so the
		// off-ramp path can use it instead of searching the palette again.
		bool idx_settled = false;

		// The background is sky, and the sky has a ramp of its own. Nothing
		// was drawn here, so there is no profile to read -- the depth buffer
		// is the only thing that knows.
		bool background = sky_ramp >= 0 && d_here >= depth_range * 0.99;

		if (background) {
			ivec2 sky = ramp_span(sky_ramp);
			start = sky.x;
			count = sky.y;
		} else if (pid >= 0) {
			vec4 prof = texelFetch(profile_tex, ivec2(pid, 0), 0);
			start = int(prof.r * 255.0 + 0.5);
			count = int(prof.g * 255.0 + 0.5);
		}

		if (count > 0) {
			float d_ramp;
			int in_ramp = nearest_in_span(lab, start, count, d_ramp);

			// The sky ramp is always in the running for a ramped surface, so
			// haze has somewhere legal to land. No threshold and no contour:
			// as the atmosphere pulls a pixel toward the sky colour, the sky
			// entries simply start winning the same nearest-in-Oklab contest
			// everything else is decided by.
			if (sky_ramp >= 0 && !background) {
				ivec2 sky = ramp_span(sky_ramp);
				float d_sky;
				int in_sky = nearest_in_span(lab, sky.x, sky.y, d_sky);
				if (d_sky < d_ramp) {
					start = sky.x;
					count = sky.y;
					d_ramp = d_sky;
					in_ramp = in_sky;
				}
			}

			// The escape hatch -- "is every ramp in the running markedly worse
			// than the palette at large" -- needs a search of the whole
			// palette to answer, and that search used to run on EVERY ramped
			// pixel. Which made the ramp feature cost more than it saved: its
			// entire purpose is to avoid searching the palette, and it was
			// doing that search anyway and then discarding the answer on the
			// 99% of pixels that stayed on their ramp.
			//
			// It can be skipped outright, exactly, on the pixels that matter.
			// A ramp is a SUBSET of the palette, so d_all <= d_ramp always and
			// the difference can never be negative. If d_ramp is already
			// within tolerance of zero then d_ramp - d_all <= d_ramp <= the
			// tolerance whatever d_all turns out to be, so the surface stays
			// on its ramp and nothing about the frame can change. That is most
			// pixels: a surface whose colour has not left its own art
			// direction sits close to its own ramp by construction.
			if (d_ramp <= ramp_tolerance) {
				on_ramp = true;
				idx = in_ramp;
			} else {
				float d_all;
				int anywhere = nearest_in_span(lab, 0, palette_size, d_all);
				on_ramp = (d_ramp - d_all) <= ramp_tolerance;
				idx = on_ramp ? in_ramp : anywhere;
				idx_settled = !on_ramp;
			}
		}
		if (on_ramp) {
			// An outline is one real step along the ramp -- down into shadow,
			// or up for a lit rim. darken_L steps in Oklab and re-snaps, which
			// on an already-dark object can land on the entry it started from
			// and make the outline disappear -- the reason darken_L had to be
			// raised to 0.34. With an index to move there is nothing to tune
			// and nothing to land back on, in either direction.
			if (edge) {
				idx = rim_up ? min(start + count - 1, idx + 1) : max(start, idx - 1);
			}
			srgb = texelFetch(palette_tex, ivec2(idx, 0), 0).rgb;
		} else if (idx_settled && !edge) {
			// The whole-palette search above already answered this, for this
			// same lab. Only an outline moves the lightness afterwards and so
			// forces a second search; without one there is nothing left to
			// ask.
			srgb = texelFetch(palette_tex, ivec2(idx, 0), 0).rgb;
		} else {
			if (edge) {
				lab.x = rim_up
					? min(1.0, lab.x + outline_darken)
					: max(0.0, lab.x - outline_darken);
			}
			// No trip back through sRGB: the match is an Oklab comparison and
			// the answer is a palette entry, so converting lab->srgb->lab in
			// between was two conversions to arrive at the number already in
			// hand.
			srgb = pf_snap_to_palette(palette_tex, palette_oklab_tex, palette_size, lab);
		}
	}

	ALBEDO = pf_screen_write(srgb);
	ALPHA = 1.0;
}
