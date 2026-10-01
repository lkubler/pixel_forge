shader_type spatial;
render_mode blend_mix, unshaded, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled;

// Writing ALPHA at the end is what classifies this as TRANSPARENT, and that
// classification is load-bearing. Left opaque, the quad renders in the opaque
// pass and every transparent surface in the scene disappears -- not drawn
// over, gone, with no error anywhere. Godot copies the screen just before
// drawing whatever asked for the copy, so an opaque quad is handed a frame
// that predates the transparent pass and then presents it as the final image.
//
// Transparent, with render_priority pinned to the MINIMUM (-128, set in
// pixel_post.gd), it sorts FIRST among transparent surfaces: it finishes the
// opaque frame and gets out of the way, and the water draws on top of a
// quantized picture and quantizes itself. Sorting it last instead covers the
// screen with a copy taken before any transparent surface existed, which is
// the failure above. See docs/transparency.md.

// The whole look, applied once to the composited frame.
//
// It has to be a SPATIAL shader on a full-screen quad, not a canvas_item
// shader on a ColorRect, and that is not a style preference: depth and normals
// exist only in the 3D pass. A canvas_item shader cannot read either, so the
// 2D version of this file can quantize but can never draw an outline.
//
// hint_normal_roughness_texture does not compile under Mobile or
// Compatibility -- it resolves to a buffer those renderers never write. The
// `normals_source` uniform below switches to normals rebuilt from the depth
// buffer, which IS implemented everywhere; see pixel_normals.gdshaderinc and
// docs/web-export.md. The declaration is still here, so this file is still
// Forward+ only -- a Compatibility build needs the sampler absent, not
// unused.

// The Forward+ variant: the normal-roughness buffer exists, so the outline
// pass can read true shading normals and interior creases are exact.
#define PF_NORMAL_BUFFER
#include "res://addons/pixel_forge/shaders/pixel_post_core.gdshaderinc"
