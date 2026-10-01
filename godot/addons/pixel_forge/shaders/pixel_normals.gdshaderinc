#ifndef PF_NORMALS_INCLUDED
#define PF_NORMALS_INCLUDED

// Include guard, not `#pragma once`. Godot's shader preprocessor knows
// exactly one pragma -- disable_preprocessor -- and on any other one it
// abandons preprocessing for the whole shader without saying so. The error
// that follows is "Tokenizer: Unknown character '#'" pointing at the first
// directive in the INCLUDING file, which reads as a syntax error in a file
// that has nothing wrong with it.

// View-space normals, from the depth buffer instead of the normal buffer.
//
// Why this file exists: `hint_normal_roughness_texture` does not compile under
// the Compatibility renderer, which is the renderer web exports use. It
// resolves to a buffer that renderer never writes. `hint_depth_texture` IS
// implemented there. So if normals can be rebuilt from depth, the whole
// pipeline stops being Forward+ only and a web build is possible.
//
// It works here for a reason that is specific to this pipeline and would not
// hold in a general renderer: every surface is FLAT SHADED. blender/common.py
// forces it deliberately, because smooth normals round off the creases the
// outline pass looks for. On flat geometry the reconstructed normal is the
// true face normal, not an approximation of one.
//
// The reconstruction takes TAPS, not derivatives, and that is not a style
// choice -- see the note on pf_normal_from_depth_deriv below. It is the one
// part of the obvious approach that does not work.

vec3 pf_view_pos(sampler2D depth_tex, vec2 uv, mat4 inv_proj) {
	// NDC -> view space. The same transform the depth read already does; this
	// keeps all three components instead of throwing x and y away.
	vec4 v = inv_proj * vec4(vec3(uv * 2.0 - 1.0, texture(depth_tex, uv).x), 1.0);
	return v.xyz / v.w;
}

vec3 pf_normal_from_depth_naive(sampler2D depth_tex, vec2 uv, vec2 texel, mat4 inv_proj) {
	// Two forward differences and a cross product -- the obvious version, kept
	// because the measurement of what is wrong with it is the whole reason the
	// version below exists.
	//
	// On flat interiors it is excellent: median 0.00 degrees against the
	// buffer, 90% of the frame within 2.04. The remaining 1% are the
	// silhouettes, where the pixel to the right belongs to a surface metres
	// away and the cross product describes a plane that is not in the scene --
	// up to 125 degrees out. The outline pass then finds a normal
	// discontinuity on BOTH sides of every silhouette, and draws every outline
	// twice: 691 real edges kept, 699 invented. At this resolution that is the
	// difference between a drawing and a smudge.
	vec3 c = pf_view_pos(depth_tex, uv, inv_proj);
	vec3 rx = pf_view_pos(depth_tex, uv + vec2(texel.x, 0.0), inv_proj);
	vec3 ry = pf_view_pos(depth_tex, uv + vec2(0.0, texel.y), inv_proj);
	// Screen y runs down and view-space y runs up, so the vertical difference
	// is already negated relative to the horizontal one; this winding is what
	// puts the result facing the camera rather than away from it.
	return normalize(cross(ry - c, rx - c));
}

vec3 pf_normal_from_depth(sampler2D depth_tex, vec2 uv, vec2 texel, mat4 inv_proj) {
	// Five taps, and per axis the NEARER neighbour wins.
	//
	// This is the fix for the doubled outlines above, and the reasoning is the
	// same one the depth test in is_edge already uses: at a silhouette one of
	// the two neighbours along an axis is on this surface and the other is on
	// something far behind it. Measuring the gradient against the far one
	// describes a plane spanning the gap. Choosing the neighbour closer in
	// depth keeps the gradient on this surface right up to its own edge, so
	// the reconstructed normal stays correct where it matters most and the
	// normal test stops firing on the wrong side of every step.
	//
	// Taps and not derivatives. dFdx and dFdy would be two taps cheaper and
	// cannot be used here at all -- see pf_normal_from_depth_deriv.
	vec3 c = pf_view_pos(depth_tex, uv, inv_proj);
	vec3 right = pf_view_pos(depth_tex, uv + vec2(texel.x, 0.0), inv_proj);
	vec3 left = pf_view_pos(depth_tex, uv - vec2(texel.x, 0.0), inv_proj);
	vec3 down = pf_view_pos(depth_tex, uv + vec2(0.0, texel.y), inv_proj);
	vec3 up = pf_view_pos(depth_tex, uv - vec2(0.0, texel.y), inv_proj);

	// Subtracted in the order that keeps both differences pointing the way
	// screen x and screen y increase, whichever neighbour was picked --
	// otherwise the cross product flips on half the pixels in the frame.
	vec3 dx = abs(right.z - c.z) < abs(left.z - c.z) ? (right - c) : (c - left);
	vec3 dy = abs(down.z - c.z) < abs(up.z - c.z) ? (down - c) : (c - up);
	return normalize(cross(dy, dx));
}

vec3 pf_normal_from_depth_deriv(vec3 view_pos) {
	// The textbook version, kept because it is what anyone reaches for first
	// and because measuring it is the only way to show why the taps are
	// needed.
	//
	// It cannot replace the buffer in THIS pipeline. dFdx and dFdy are
	// properties of the 2x2 fragment quad the GPU happens to be shading, not
	// functions of a coordinate -- so this can only ever report the normal at
	// the CURRENT fragment. The outline pass has to compare a pixel's normal
	// against its neighbour's, and there is no way to ask this for the
	// neighbour's. It also makes the answer constant across each 2x2 block,
	// which at 320x180 is a two-pixel quantization of exactly the quantity a
	// one-pixel outline is being detected from.
	return normalize(cross(dFdy(view_pos), dFdx(view_pos)));
}

#endif
