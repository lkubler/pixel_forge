#ifndef PF_OKLAB_INCLUDED
#define PF_OKLAB_INCLUDED

// Include guard, not `#pragma once`. Godot's shader preprocessor knows
// exactly one pragma -- disable_preprocessor -- and on any other one it
// abandons preprocessing for the whole shader without saying so. The error
// that follows is "Tokenizer: Unknown character '#'" pointing at the first
// directive in the INCLUDING file, which reads as a syntax error in a file
// that has nothing wrong with it.

// Oklab, shared by every shader in the look.
// Same arithmetic as tools/color.py -- if one of them changes, both change,
// or the runtime stops agreeing with the bake and nobody can tell which is
// right by looking.

vec3 pf_srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

vec3 pf_linear_to_srgb(vec3 c) {
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

vec3 pf_srgb_to_oklab(vec3 c) {
	vec3 lin = pf_srgb_to_linear(c);
	float l = dot(lin, vec3(0.4122214708, 0.5363325363, 0.0514459929));
	float m = dot(lin, vec3(0.2119034982, 0.6806995451, 0.1073969566));
	float s = dot(lin, vec3(0.0883024619, 0.2817188376, 0.6299787005));
	vec3 r = pow(max(vec3(l, m, s), vec3(0.0)), vec3(1.0 / 3.0));
	return vec3(
		dot(r, vec3(0.2104542553, 0.7936177850, -0.0040720468)),
		dot(r, vec3(1.9779984951, -2.4285922050, 0.4505937099)),
		dot(r, vec3(0.0259040371, 0.7827717662, -0.8086757660)));
}

// There is deliberately no pf_oklab_to_srgb here. Nothing in the pipeline
// makes the trip back: a match is an Oklab comparison and its answer is a
// palette ENTRY, so the colour comes out of palette_tex rather than out of a
// conversion. One was carried here unused for a while, and an unused copy of a
// formula that has to stay in step with tools/color.py is exactly the silent
// drift the oracle check exists to catch -- with nothing on the other side of
// the trade. tools/color.py keeps its oklab_to_srgb, which the quantizer and
// tools/ramp.py both need.

const float PF_TAU = 6.28318530718;

vec3 pf_hue_shift(vec3 lab, float shadow_rad, float light_rad, float strength, float boost) {
	// Rotate the chroma toward the sky in the shadows and toward the sun in
	// the light, by how far this pixel is from a midtone. The midtone keeps
	// the material's own hue -- rotate that too and two shades of one object
	// stop reading as one object.
	float c = length(lab.yz);
	if (c < 0.0005) {
		return lab;  // a grey has no hue to rotate, and inventing one shows
	}
	float h = atan(lab.z, lab.y);
	float t = clamp(lab.x, 0.0, 1.0);
	float target = t < 0.5 ? shadow_rad : light_rad;
	float amount = strength * abs(2.0 * t - 1.0);
	float d = mod(target - h + PF_TAU * 0.5, PF_TAU) - PF_TAU * 0.5;
	h += d * amount;
	c *= boost;
	return vec3(lab.x, c * cos(h), c * sin(h));
}

#endif
