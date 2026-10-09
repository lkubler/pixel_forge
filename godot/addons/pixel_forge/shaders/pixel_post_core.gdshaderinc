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
// One COLUMN per material, two rows.
//   row 0  r = first palette entry of its ramp, g = how many (0 for none),
//          b and a = the lightness range its bands are spent across, with a of
//          0 meaning "use the global range".
//   row 1  r = specular strength, g = tightness. See the highlight note below.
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

// Ramps that are ALWAYS in the running, whatever ramp a surface declared.
//
// This is the sky ramp's mechanism, generalised, because the sky ramp turned
// out not to be a special case -- it was the first instance of one. Its comment
// above already states the whole rule: a hazed pixel "can reach it without any
// threshold, any depth test or any contour", and on a near surface those
// entries "are far away in Oklab and never win, so it costs those pixels
// nothing but the search".
//
// Coloured light needs exactly that and could not have it. A surface snaps
// within the run of palette entries its material named, so a warm torch on
// green grass could only ever make the grass a BRIGHTER GREEN -- measured on
// the demo with a #ff9030 point light, which added 7144 pixels to the foliage
// ramp and took 183 away from the warm accent ramp. With the ramp rule off the
// same light reached accent and wood unprompted, which says the lit colour is
// genuinely warm enough to win the contest; it simply had nowhere legal to
// land. A light names a ramp, that ramp joins this set, and the lighting
// decides per pixel. No light needs to know about any other light, and two
// overlapping lights of different colours just both compete.
const int PF_MAX_OPEN_RAMPS = 4;
uniform int open_ramps[PF_MAX_OPEN_RAMPS];
uniform int open_ramp_count = 0;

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
// The bold border, for objects flagged with PixelPost.set_bold: a constant
// ring, bold_px wide, in bold_color -- a palette entry, so nothing to snap.
// 0 turns it off. See is_bold_border.
uniform int bold_px = 0;
uniform vec3 bold_color = vec3(0.0);
uniform float bold_depth_tol = 0.6;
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

// Contact shading: darken where forms MEET.
//
// The thing a drawn character has that a rendered one does not. A flat-shaded
// box lit by a directional light has exactly ONE value per face -- measured on
// the walker, a rim light from 1.1 to 16.0 energy moved 12 pixels and then
// stopped moving any, because there is no curvature for a light to graze. So
// the torso is a single flat mass of its material and no amount of LIGHT can
// give it volume. A pixel artist does not light that torso either; they darken
// the neck, the armpit, the inside of the elbow and the gap between the legs,
// which is occlusion rather than shading and does not care about normals.
//
// Taken from depth, like everything else here: a neighbour NEARER than this
// pixel by a little is something resting against it. By a lot it is a different
// object entirely and belongs to the outline pass, so ao_range throws it out --
// without that, every silhouette gets a second dark halo inside it.
//
// Applied as a step DOWN THE RAMP INDEX, exactly as an outline is, so it is a
// colour the palette already contains and cannot be a smooth gradient. That is
// the whole difference between contact shading and ambient occlusion: AO is a
// soft multiply, and this is one step darker along a run of colours somebody
// chose.
// Palette cycling: the index stays put and the COLOUR AT IT moves.
//
// The oldest animation technique there is, and one that only exists in an
// indexed pipeline -- which this is, all the way to the last instruction. A
// pixel still snaps to the entry nearest its lit colour, exactly as before, and
// only the final fetch rotates within the cycling ramp. So the image's "index
// data" is static and the palette turns underneath it, which is the actual
// mechanism a 1992 DOS game used for flowing water, lava and torchlight.
//
// It costs one modulo on the pixels inside one ramp, animates on the stepped
// clock like everything else, and moves no geometry. Nothing about the frame
// leaves the palette, because rotating within a ramp can only ever land on
// another entry of that ramp -- `./check.sh look` cannot tell it is happening.
uniform int cycle_ramp = -1;
uniform int cycle_offset = 0;

// A highlight, as a hard shape rather than a gloss.
//
// Nothing in this pipeline had one: the surface shader is `specular_disabled`
// so that the roughness channel is free to carry the ramp id, which means every
// surface is perfectly matte and wet stone, polished metal and an eye all read
// as the same material. A pixel artist draws a highlight as two or three
// deliberate pixels at the top of a form, and that is a SHAPE, not a gloss
// term -- so this steps the palette index UP the material's own ramp exactly as
// a lit rim does, rather than adding light to a colour.
//
// Computed in the post pass, which is the one place that has a normal and the
// key light together and needs no new buffer for either. The camera is
// orthographic, so the view direction is a constant (0,0,1) in view space and
// the half-vector is the same for every pixel in the frame -- it is worked out
// once on the CPU and arrives as a uniform.
uniform vec3 key_half_view = vec3(0.0, 0.0, 1.0);
uniform bool specular_enabled = true;

uniform bool ao_enabled = false;
uniform float ao_radius = 2.0;      // in texels; a contact reads at 1-2 pixels
uniform float ao_range = 1.5;       // view units; beyond this it is a silhouette
uniform float ao_bias = 0.02;       // view units a sample must stand proud by
uniform float ao_threshold = 0.30;  // fraction of taps occluded before 1 step
uniform float ao_threshold2 = 0.70; // ...and before 2
uniform float ao_darken = 0.10;     // Oklab L step, for surfaces with no ramp

// The steps material ids are written in (Materials.steps()); must match the
// surface shader's.
uniform float profile_steps = 32.0;
uniform int debug_mode = 0;  // 0 look, 1 edges, 2 depth, 3 normals, 4 mask, 5 lit, 6 ramps, 7 contact, 8 highlight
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
	// rather than truncating is the point of encoding in coarse steps: an
	// 8-bit round trip moves the value a little, and a truncate would drop a
	// ramp to its neighbour on exactly the pixels where it mattered.
	if (profile_count <= 0) {
		return -1;
	}
#ifdef PF_NORMAL_BUFFER
	// The low half of the 2 * profile_steps codes; the high half is the bold
	// flag, see read_bold.
	int n = int(profile_steps);
	int id = (int(round(texture(normal_tex, uv).w * 2.0 * profile_steps)) % n) - 1;
	return (id >= 0 && id < profile_count) ? id : -1;
#else
	// No normal buffer means no roughness channel to have smuggled it through.
	// Under Compatibility every pixel snaps across the whole palette with the
	// global band range, exactly as it did before any of this. See
	// docs/web-export.md.
	return -1;
#endif
}

bool read_bold(vec2 uv) {
	// Whether the surface VISIBLE at uv belongs to an object flagged bold. Read
	// from the frame's own buffer rather than a mask pass, so a plant behind
	// the bench is not bold where the bench covers it -- and the border can
	// never be drawn onto something standing in front of it.
#ifdef PF_NORMAL_BUFFER
	return int(round(texture(normal_tex, uv).w * 2.0 * profile_steps)) >= int(profile_steps);
#else
	return false;
#endif
}

bool is_bold_border(vec2 uv, mat4 inv_proj, float d0) {
	// A ring bold_px wide OUTSIDE a bold object's visible silhouette, in one
	// constant colour. Outside rather than on it, so the object keeps every
	// pixel of its own shading and the light-aware outline inside it.
	//
	// The depth test is what stops a ring being painted onto something in
	// front: a neighbour that is bold only counts if this pixel is not nearer
	// than it by more than bold_depth_tol. The floor just in front of a pot
	// is a hair nearer and still gets the ring, so the object stays enclosed;
	// a bench a metre in front does not.
	if (read_bold(uv)) {
		return false;
	}
	int r = bold_px;
	for (int y = -r; y <= r; y++) {
		for (int x = -r; x <= r; x++) {
			if ((x == 0 && y == 0) || x * x + y * y > r * r + r) {
				continue;
			}
			vec2 q = uv + vec2(float(x), float(y)) * texel;
			if (read_bold(q) && d0 > view_depth(q, inv_proj) - bold_depth_tol) {
				return true;
			}
		}
	}
	return false;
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

const vec2 PF_AO_RING[8] = {
	vec2(1.0, 0.0), vec2(0.7071, 0.7071), vec2(0.0, 1.0), vec2(-0.7071, 0.7071),
	vec2(-1.0, 0.0), vec2(-0.7071, -0.7071), vec2(0.0, -1.0), vec2(0.7071, -0.7071)
};

float contact_occlusion(vec2 uv, vec3 n0, mat4 inv_proj) {
	// How much of a ring around this pixel stands IN FRONT OF ITS SURFACE.
	//
	// Measured against the pixel's own tangent plane, not against its depth.
	// The first version of this compared raw depths with a bias scaled by how
	// square-on the surface faced the camera -- the same correction is_edge
	// uses -- and it reproduced precisely the failure its own comment claimed
	// to prevent: it reported the entire ground plane, the roof and every step
	// of the demo scene as a crevice, 32% of the frame. `./check.sh debug
	// contact` showed it as solid grey slabs in one look.
	//
	// The reason no bias could have fixed it: on a plane tilted away from the
	// camera the down-screen half of any ring is genuinely nearer, always, with
	// nothing occluding anything. That is not noise to be thresholded out, it
	// is what a tilted plane IS, so roughly half the ring passes however the
	// bias is tuned and every receding surface fires.
	//
	// The tangent plane has no such failure mode and needs no correction. A
	// sample lying on the same flat surface sits ON the plane whatever its
	// angle, so it contributes nothing; only something genuinely standing proud
	// of the surface does. This is the one place in this shader where the
	// obvious depth comparison is not merely more expensive than the right
	// answer but qualitatively wrong.
	vec3 p0 = pf_view_pos(depth_tex, uv, inv_proj);
	float occ = 0.0;
	for (int i = 0; i < 8; i++) {
		vec3 ps = pf_view_pos(depth_tex, uv + PF_AO_RING[i] * texel * ao_radius,
							  inv_proj);
		// How far the sample stands off this pixel's surface, along its normal.
		// Positive is toward the camera, which is the direction an occluder is.
		float above = dot(ps - p0, n0);
		if (above > ao_bias && above < ao_range) {
			occ += 1.0;
		}
	}
	return occ * 0.125;
}

int specular_steps(int pid, vec3 n0) {
	// How many steps UP its own ramp this pixel's highlight is worth.
	//
	// Two bands rather than a smooth falloff, for the same reason the whole
	// look is banded: a highlight that fades is a gloss, and a highlight that
	// is a hard little shape is a drawing.
	if (!specular_enabled || pid < 0) {
		return 0;
	}
	vec4 sp = texelFetch(profile_tex, ivec2(pid, 1), 0);
	if (sp.r <= 0.0) {
		return 0;
	}
	float tight = max(1.0, sp.g * 64.0);
	float s = pow(max(dot(normalize(n0), key_half_view), 0.0), tight) * sp.r;
	if (s < 0.25) {
		return 0;
	}
	return s >= 0.6 ? 2 : 1;
}

int cycled(int idx) {
	// The cycling ramp's entries, rotated by the clock. Everything else is
	// returned untouched, so one ramp animates and the rest of the frame is
	// as still as it was.
	if (cycle_ramp < 0) {
		return idx;
	}
	ivec2 c = ramp_span(cycle_ramp);
	if (c.y <= 1 || idx < c.x || idx >= c.x + c.y) {
		return idx;
	}
	// Positive modulo: GLSL's % keeps the sign of the dividend, so a negative
	// offset -- which is how a cycle runs backwards -- would index before the
	// start of the ramp and fetch another ramp's colours.
	int n = c.y;
	return c.x + ((idx - c.x + cycle_offset) % n + n) % n;
}

int contact_steps(float occ) {
	if (!ao_enabled || occ < ao_threshold) {
		return 0;
	}
	return occ >= ao_threshold2 ? 2 : 1;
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

	// Nothing was drawn here: the depth buffer is at the far plane. Worked out
	// once, up here, because contact shading needs it as much as the sky snap
	// does further down.
	bool at_far = d_here >= depth_range * 0.99;

	// How many ramp steps of contact shading this pixel has earned. Computed
	// here rather than inside the quantize block because debug_mode 7 shows it.
	//
	// Never on the background. There is no surface there, so there is no
	// tangent plane to stand proud of -- and with no geometry the normal buffer
	// reads zero, which decodes to a normal pointing (-1,-1,-1) and makes every
	// neighbour in the ring look like an occluder. Left in, contact shading
	// fired on 98.6% of a frame of the walker against open sky, which is the
	// whole background rather than a contact anywhere.
	int spec_steps = specular_steps(pid, n_here);
	int ao_steps = 0;
	if (ao_enabled && !at_far) {
		ao_steps = contact_steps(
			contact_occlusion(SCREEN_UV, normalize(n_here), INV_PROJECTION_MATRIX));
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
	} else if (debug_mode == 8) {
		srgb = vec3(float(spec_steps) * 0.5);
	} else if (debug_mode == 7) {
		// Contact shading, on its own. Black is untouched, mid grey one step
		// down the ramp, white two -- so a crevice that should be dark and is
		// not can be told apart from one the pass never found.
		srgb = vec3(float(ao_steps) * 0.5);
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
		bool background = sky_ramp >= 0 && at_far;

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

			// Every open ramp competes, on the same nearest-in-Oklab contest
			// the surface's own ramp just won. No threshold, no contour and no
			// light position: the lit colour already encodes which lights
			// reached this pixel, and all this does is give that colour
			// somewhere legal to go. The sky ramp is in this set rather than
			// handled separately -- it was the first open ramp, not a special
			// case -- so haze still lands exactly as it did.
			//
			// Skipped on the background, which took its span from the sky ramp
			// directly a few lines up and must not be dragged off it by a
			// torch somewhere in the scene.
			if (!background) {
				for (int i = 0; i < open_ramp_count && i < PF_MAX_OPEN_RAMPS; i++) {
					ivec2 o = ramp_span(open_ramps[i]);
					if (o.y <= 0) {
						continue;
					}
					float d_o;
					int in_o = nearest_in_span(lab, o.x, o.y, d_o);
					if (d_o < d_ramp) {
						start = o.x;
						count = o.y;
						d_ramp = d_o;
						in_ramp = in_o;
					}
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
			//
			// Contact shading moves the same index, so the two compose by
			// addition instead of fighting over the pixel. An outline in a
			// crevice is three steps down rather than an outline that has
			// overwritten the crevice, which is what applying them in sequence
			// would have given.
			int down = ao_steps;
			if (edge && !rim_up) {
				down += 1;
			}
			// A highlight and a lit rim are the same move -- up the ramp -- so
			// they add, and a rim that catches a highlight is two steps rather
			// than two features overwriting each other.
			int up = spec_steps + ((edge && rim_up) ? 1 : 0);
			idx = clamp(idx - down + up, start, start + count - 1);
			srgb = texelFetch(palette_tex, ivec2(cycled(idx), 0), 0).rgb;
		} else if (idx_settled && !edge && ao_steps == 0) {
			// The whole-palette search above already answered this, for this
			// same lab. Only an outline moves the lightness afterwards and so
			// forces a second search; without one there is nothing left to
			// ask.
			srgb = texelFetch(palette_tex, ivec2(cycled(idx), 0), 0).rgb;
		} else {
			if (edge) {
				lab.x = rim_up
					? min(1.0, lab.x + outline_darken)
					: max(0.0, lab.x - outline_darken);
			}
			// A surface with no ramp has no index to step, so contact shading
			// falls back to moving lightness and re-snapping -- the same thing
			// outline.darken_L has to do here, with the same weakness: on an
			// already-dark surface it can land back on the entry it started
			// from. Give a material a ramp and it gets the exact version.
			if (ao_steps > 0) {
				lab.x = max(0.0, lab.x - ao_darken * float(ao_steps));
			}
			// No trip back through sRGB: the match is an Oklab comparison and
			// the answer is a palette entry, so converting lab->srgb->lab in
			// between was two conversions to arrive at the number already in
			// hand.
			//
			// Done as nearest_in_span over the whole palette rather than with
			// pf_snap_to_palette, which is the same loop, so that the result is
			// an INDEX and palette cycling can be applied to it. The shared
			// helper still exists and the water shader still uses it; a
			// transparent surface carries its own palette and does its own
			// snap, and cycling is a post-pass idea.
			float d_any;
			srgb = texelFetch(palette_tex,
				ivec2(cycled(nearest_in_span(lab, 0, palette_size, d_any)), 0), 0).rgb;
		}
	}

	// Last, over everything: the border is a decision about what the player
	// can touch, not about light, so nothing in the look gets a say in it.
	if (outlines_enabled && bold_px > 0 && (debug_mode == 0 || debug_mode == 1)
			&& is_bold_border(SCREEN_UV, INV_PROJECTION_MATRIX, d_here)) {
		srgb = debug_mode == 1 ? vec3(1.0, 0.0, 1.0) : bold_color;
	}

	ALBEDO = pf_screen_write(srgb);
	ALPHA = 1.0;
}
