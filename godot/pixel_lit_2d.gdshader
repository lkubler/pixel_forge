shader_type canvas_item;
// Light a baked sprite with its baked normals. NO palette snap happens here --
// see palette_post.gdshader for why.
//
// normal_tex is the camera-space normal map out of tools/normalmap.py, NOT
// the raw Blender pass. Blender's normals are world space, and feeding those
// to a 2D light gives lighting that is wrong in a way that looks like a bad
// art decision rather than a bug.

uniform sampler2D normal_tex : filter_nearest, hint_normal;
uniform float normal_depth : hint_range(0.0, 4.0) = 1.0;

void fragment() {
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = normal_depth;
}

void light() {
	// Half-lambert. Straight lambert drops to black across the terminator, and
	// once the frame is posterized into six bands that black is a hard, ugly
	// band right across every round object. Half-lambert keeps the falloff
	// inside the range the palette actually covers.
	float ndl = dot(normalize(NORMAL), normalize(LIGHT_DIRECTION));
	ndl = ndl * 0.5 + 0.5;
	LIGHT = vec4(COLOR.rgb * LIGHT_COLOR.rgb * LIGHT_ENERGY * ndl * ndl, COLOR.a);
}
