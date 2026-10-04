shader_type spatial;
render_mode blend_mix, unshaded, depth_draw_never, specular_disabled, cull_disabled;

// Glass: a pane you can see through, wearing the same palette as everything
// else.
//
// This is the second worked example of the four transparency rules
// (docs/transparency.md). Water was the first and is the complicated one --
// it reads the depth buffer to get a thickness. Glass is the SIMPLE case and
// exists because almost every transparent surface a game actually needs is
// this one: a window, a bottle, a lamp cover, a display case. Writing it as a
// shader rather than leaving each project to roll one is the difference
// between glass that keeps the guarantee and glass that quietly puts a few
// hundred off-palette colours in the frame.
//
// `cull_disabled`, unlike the water: a window is authored as a single plane
// and is seen from both sides -- from inside the greenhouse and from the
// street. Water is a volume and must cull, or a box blends itself twice.
//
// `depth_draw_never` so the depth buffer keeps holding what is BEHIND the
// pane. The post pass has already run by the time this draws, but the depth
// it read must describe the city through the window rather than the window
// itself, or the atmosphere stops at the glass and the outline pass draws a
// hard rectangle around every pane.

#include "res://addons/pixel_forge/shaders/oklab.gdshaderinc"
#include "res://addons/pixel_forge/shaders/pixel_transparent.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform sampler2D palette_tex : filter_nearest;
uniform sampler2D palette_oklab_tex : filter_nearest;
uniform int palette_size = 32;
uniform int posterize_levels = 8;
uniform vec2 posterize_range = vec2(0.0, 1.0);

// The run of palette entries this pane is allowed to land in. Zero count means
// search the whole palette, which is what a pane with no `ramp` gets.
uniform ivec2 glass_ramp = ivec2(0, 0);

// What the glass IS, and how much of it there is. `coverage` 0 is a hole in
// the wall and 1 is a painted panel; a greenhouse pane lives around 0.2.
uniform vec3 tint : source_color = vec3(0.42, 0.63, 0.72);
uniform float coverage : hint_range(0.0, 1.0) = 0.22;
uniform vec3 sheen : source_color = vec3(0.80, 0.88, 0.90);
uniform float sheen_strength : hint_range(0.0, 1.0) = 0.30;

// A pane turned toward the VIEWER goes pale -- the one cue that says there is a
// surface there at all, in a picture with no reflections and no specular.
// Without it a window reads as an empty opening and the glasshouse stops
// looking glazed. Taken off the view angle rather than the key light because
// it then needs nothing from GDScript: NORMAL is already in view space, so a
// pane square to the camera is simply z = 1. A roof at a glancing angle stays
// clear and the wall facing you catches the sheen, which is the right way
// round for a building you are looking into.

void fragment() {
	// RULE 2: read what is behind, blend HERE, and stay opaque to the
	// hardware. The average of two palette entries is not a palette entry, so
	// the hardware blender must never see this colour.
	vec3 behind = pf_screen_read(screen_tex, SCREEN_UV);

	float facing = clamp(abs(normalize(NORMAL).z), 0.0, 1.0);
	vec3 mine = mix(tint, sheen, facing * sheen_strength);

	vec3 c = mix(behind, mine, coverage);

	// RULE 1: quantize yourself, with the same two steps the post pass uses.
	vec3 lab = pf_posterize(pf_srgb_to_oklab(c), posterize_levels, posterize_range);
	vec3 snapped = glass_ramp.y > 0
		? pf_snap_in_span(palette_tex, palette_oklab_tex, glass_ramp.x, glass_ramp.y, lab)
		: pf_snap_to_palette(palette_tex, palette_oklab_tex, palette_size, lab);

	ALBEDO = pf_screen_write(snapped);
	ALPHA = 1.0;
}
