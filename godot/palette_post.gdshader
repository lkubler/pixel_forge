shader_type canvas_item;
// The palette snap, done ONCE, on the whole composited frame.
//
// This is the part that is tempting to put on each sprite instead, and it does
// not work there. Lights ADD: two quantized contributions summed land between
// palette entries, so a sprite under two lights leaves the palette no matter
// how carefully each light was snapped. Quantizing after compositing is the
// only place the guarantee holds -- and it is also the cheaper one, because it
// runs once per pixel of a small viewport rather than once per sprite layer.
//
// Put this on a ColorRect covering a SubViewport that renders the game at
// authoring resolution. See README.md in this folder.

#include "oklab.gdshaderinc"

uniform sampler2D screen : hint_screen_texture, filter_nearest;
uniform sampler2D palette_tex : filter_nearest, source_color;
uniform int palette_size = 32;
uniform int posterize_levels = 6;
uniform bool enabled = true;

vec3 snap(vec3 c) {
	vec3 lab = pf_srgb_to_oklab(c);
	if (posterize_levels > 0) {
		float n = float(posterize_levels);
		lab.x = round(lab.x * n) / n;
	}
	vec3 target = pf_oklab_to_srgb(lab);
	vec3 tlab = pf_srgb_to_oklab(target);

	vec3 best = target;
	float bestd = 1e9;
	for (int i = 0; i < palette_size; i++) {
		vec3 p = texelFetch(palette_tex, ivec2(i, 0), 0).rgb;
		vec3 d = pf_srgb_to_oklab(p) - tlab;
		float dd = dot(d, d);
		if (dd < bestd) {
			bestd = dd;
			best = p;
		}
	}
	return best;
}

void fragment() {
	vec4 src = texture(screen, SCREEN_UV);
	COLOR = enabled ? vec4(snap(src.rgb), src.a) : src;
}
