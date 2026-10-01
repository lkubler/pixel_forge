#ifndef PF_TRANSPARENT_INCLUDED
#define PF_TRANSPARENT_INCLUDED

// Include guard, not `#pragma once`. Godot's shader preprocessor knows
// exactly one pragma -- disable_preprocessor -- and on any other one it
// abandons preprocessing for the whole shader without saying so. The error
// that follows is "Tokenizer: Unknown character '#'" pointing at the first
// directive in the INCLUDING file, which reads as a syntax error in a file
// that has nothing wrong with it.

#include "res://addons/pixel_forge/shaders/oklab.gdshaderinc"

// What a transparent surface in this pipeline has to do, as code.
//
// The post-process quad cannot reach a transparent surface -- Godot copies the
// screen once, after the opaque pass and before the transparent one -- so
// every transparent thing in this pipeline carries the look itself. That is
// four rules, and all four of them fail SILENTLY. Nothing errors, nothing
// warns, and the picture usually still looks plausible. The full account is in
// docs/transparency.md; this file is here so the next transparent shader
// starts correct instead of starting over.
//
//   1. The post quad cannot see you. You quantize yourself: snap to the
//      palette in your own fragment shader, with the same posterize step the
//      post pass uses. pf_snap_to_palette below is that step.
//
//   2. Blend against what is behind you IN THE SHADER, then snap the result,
//      and keep ALPHA at 1.0. Hardware alpha blending averages two palette
//      entries, and the average of two palette entries is not a palette
//      entry. This is the one that cost the most to find: it put 137
//      off-palette colours in the frame and took the look check from 3/3 to
//      0/3 with nothing visibly wrong in the picture.
//
//   3. Be `unshaded`. You computed and snapped a final colour; letting the
//      lighting multiply it afterwards lands every entry a hair off-palette.
//
//   4. `depth_draw_never` if you need the depth buffer to keep holding what
//      is behind you -- which you do if you read thickness, like water does.
//      Write depth and you occlude yourself, and the difference is zero
//      everywhere.
//
// pixel_water.gdshader is the worked example of all four.

// Whether the screen texture arrives linear and ALBEDO is expected linear.
// True under Forward+, false under Compatibility, and set from GDScript
// because it is a property of the RENDERER rather than of the material.
//
// This is a uniform and not a #define on purpose. The normal-roughness
// SAMPLER has to be absent under Compatibility, which forces a compile-time
// split and two shader files -- but a colour conversion is just arithmetic,
// and making it a uniform means every transparent shader in a project picks
// up the right behaviour from one line in GDScript rather than needing its own
// pair of variants. Getting this wrong shifts every colour in the frame and
// leaves the palette check failing on numbers that are each only a hair out.
uniform bool screen_is_linear = true;

// And whether ALBEDO is expected linear on the way OUT, which is a separate
// question from how the screen texture arrives. Under Forward+ both are true.
// Under Compatibility they are not the same: the screen copy hands over sRGB,
// but the render target still applies its own conversion to whatever is
// written, so the two halves of the round trip do not cancel. Keeping them as
// one flag leaves every colour in the frame one or two bits off its palette
// entry -- which no palette check can be made to tolerate, because being a
// hair off-palette is exactly what it exists to catch.
uniform bool albedo_is_linear = true;

vec3 pf_screen_read(sampler2D screen_tex, vec2 uv) {
	// Everything in the look is defined on sRGB values. Read the frame through
	// this rather than sampling it directly.
	vec3 c = texture(screen_tex, uv).rgb;
	return screen_is_linear ? pf_linear_to_srgb(c) : c;
}

vec3 pf_screen_write(vec3 srgb) {
	// ...and hand the finished colour back through this, so the snapped
	// palette entry is the value that actually reaches the framebuffer.
	return albedo_is_linear ? pf_srgb_to_linear(srgb) : srgb;
}

vec3 pf_snap_to_palette(sampler2D palette_tex, sampler2D palette_oklab_tex,
		int palette_size, vec3 lab) {
	// Nearest palette entry in Oklab. Takes Oklab in and reads a palette
	// already converted to Oklab, because converting every entry on every
	// pixel is the same table recomputed for every fragment in the frame --
	// it was the single most expensive thing in the post shader before the
	// precompute.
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

// The same 4x4 ordered matrix tools/quantize.py uses. Two implementations of
// one rule drift, and `./check.sh oracle` is what stops these two.
const int PF_BAYER4[16] = {0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5};

vec3 pf_dither(vec3 lab, vec2 pixel, float strength, int levels) {
	// Ordered dithering between two ramp steps, nudging lightness by less than
	// half a band before the bands are cut. What it buys is a gradient with
	// pixel-art TEXTURE instead of a hard edge between two flat regions --
	// which is the thing hand-drawn pixel art does that a posterize step alone
	// cannot.
	//
	// Divided by the band count on purpose: the nudge has to stay smaller than
	// the band it is perturbing, or it stops being a dither and starts being
	// noise that moves pixels two steps down the ramp.
	//
	// `pixel` is the coordinate in the FINAL image, not in the padded
	// viewport. PixelStage renders one pixel larger on every side and crops
	// that margin off, so indexing this by FRAGCOORD directly offsets the
	// whole pattern by one and puts it permanently out of step with the
	// reference implementation -- which shows up as the oracle disagreeing on
	// three quarters of the frame, for a reason that is nowhere near the
	// colour pipeline it appears to be about.
	if (strength <= 0.0) {
		return lab;
	}
	// & ivec2(3), not & 3 -- Godot's shader language has no mixed ivec/int
	// bitwise operator and rejects the scalar form outright.
	ivec2 p = ivec2(floor(pixel)) & ivec2(3);
	lab.x += (float(PF_BAYER4[p.y * 4 + p.x]) / 15.0 - 0.5) * strength / float(max(1, levels));
	return lab;
}

vec3 pf_snap_in_span(sampler2D palette_tex, sampler2D palette_oklab_tex,
		int start, int count, vec3 lab) {
	// Nearest entry within one ramp. The opaque pipeline reaches this through
	// the profile id in the roughness channel; a transparent surface writes no
	// such channel, so it is handed its span directly instead -- which it can
	// be, because a transparent surface is a dedicated material rather than
	// one of many sharing a buffer.
	float best = 1e9;
	int chosen = start;
	for (int i = 0; i < count; i++) {
		vec3 d = texelFetch(palette_oklab_tex, ivec2(start + i, 0), 0).rgb - lab;
		float dd = dot(d, d);
		if (dd < best) {
			best = dd;
			chosen = start + i;
		}
	}
	return texelFetch(palette_tex, ivec2(chosen, 0), 0).rgb;
}

vec3 pf_posterize(vec3 lab, int levels, vec2 range) {
	// Flat bands, cut before the palette match, across the lightness range the
	// IMAGE occupies rather than across all possible lightness. Spending eight
	// bands over 0..1 when the frame lives in 0.42..0.53 puts seven of them
	// where there is nothing to separate. See the _range_note in the look file.
	if (levels <= 0) {
		return lab;
	}
	float n = float(levels);
	float lo = range.x;
	float hi = max(range.y, lo + 0.001);
	float t = clamp((lab.x - lo) / (hi - lo), 0.0, 1.0);
	lab.x = lo + (round(t * n) / n) * (hi - lo);
	return lab;
}

#endif
