shader_type spatial;
render_mode blend_mix, unshaded, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled;

// The Compatibility variant of pixel_post.gdshader, for web and mobile
// exports. Identical in every respect but one: it never declares
// hint_normal_roughness_texture, because that declaration does not compile
// outside Forward+ -- the error is "only available when using the Forward+
// renderer" and it happens whether or not the sampler is read.
//
// Without that buffer the outline pass rebuilds normals from the depth buffer,
// which IS implemented here. That is a real downgrade and a measured one:
// silhouettes come back almost exactly, interior creases do not. The numbers
// and the reasoning are in docs/web-export.md -- read it before shipping a
// build made with this file, because the difference is a deliberate art
// decision and not a bug to be fixed later.

#include "res://addons/pixel_forge/shaders/pixel_post_core.gdshaderinc"
