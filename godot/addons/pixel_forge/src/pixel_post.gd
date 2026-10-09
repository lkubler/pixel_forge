class_name PixelPost
extends Node3D
## The look, applied to the frame. Owns the full-screen quad and the mask pass.
##
## Two things live here because they have to happen together: the quad that
## runs shaders/pixel_post.gdshader, and the second viewport that renders ONLY
## the objects allowed to have outlines. The shader reads that viewport's alpha
## to decide whether a detected edge is drawn, which is what makes outlines a
## per-asset decision rather than a global one.

const OUTLINE_LAYER := 2

## Two files, one look. They differ only in whether they declare the
## normal-roughness buffer, which is a compile-time decision because the
## declaration itself does not compile outside Forward+.
const SHADER_FORWARD := "res://addons/pixel_forge/shaders/pixel_post.gdshader"
const SHADER_COMPAT := "res://addons/pixel_forge/shaders/pixel_post_compat.gdshader"

@export var outlines_enabled: bool = true
@export var quantize_enabled: bool = true
@export var debug_mode: int = 0
@export var mask_enabled: bool = true
@export var atmosphere_enabled: bool = true
## Contact shading, from the look's `contact` block. The switch is here so it
## can be turned off and the frame compared -- a feature with no way to turn it
## off has no way to prove it is doing anything.
@export var contact_enabled: bool = true
## Palette cycling, from the look's `cycle` block. Off, the named ramp stops
## turning -- which is how to tell cycling apart from a shader that is simply
## picking different colours.
@export var cycling_enabled: bool = true
## Discrete highlights, from each material's `specular` in the library. Off, a
## highlight disappears entirely -- which is how to tell one apart from a
## surface that simply happens to be bright there.
@export var specular_enabled: bool = true
## Snap within each surface's own ramp rather than across the whole palette.
## Off, every pixel searches everything, which is what the python reference
## does and therefore what `./check.sh oracle` has to compare against.
@export var ramps_enabled: bool = true
## Where the outline pass gets its normals: 0 the normal-roughness buffer,
## 1 rebuilt from the depth buffer, 3 rebuilt naively (for measurement only).
## Left at 0 this follows the renderer, which is almost always what is wanted;
## set it to 1 under Forward+ to see what a web build will look like.
## See docs/web-export.md for what the difference actually costs.
@export var normals_source: int = 0
## The two colour-space questions, kept apart because under Compatibility they
## have different answers. Defaulted from the renderer in setup(); exposed so
## `./check.sh colourmode` can sweep them.
var screen_linear: bool = true
var albedo_linear: bool = true

var _look: Look
var _mat: ShaderMaterial
var _mask_viewport: SubViewport
var _mask_camera: Camera3D
var _camera: Camera3D
## Set by PixelStage. Null is fine -- the light-aware outline simply does not
## engage, and every edge is drawn dark as it always was.
var key_light: DirectionalLight3D
## The material library, for the per-material profile table. Set by PixelStage.
var mats: Materials

## Ramps that are always in the running, by NAME, on top of whatever ramp a
## surface declared. The look's own `quantize.sky_ramp` is always one of these;
## a PixelLight adds the ramp it names, which is what lets coloured light shift
## a surface's hue instead of only its lightness. See the open_ramps comment in
## pixel_post_core.gdshaderinc for why this is the sky ramp's mechanism rather
## than a new one.
var open_ramp_names: Array[String] = []

var _frame: Vector2i
var _cycle_fps: float = 0.0
var _cycle_pushed: int = -99999

func setup(look: Look, camera: Camera3D, frame: Vector2i) -> void:
	_look = look
	_camera = camera
	_frame = frame
	screen_linear = screen_is_linear()
	albedo_linear = albedo_is_linear()
	_build_mask_pass()
	_build_quad()
	push_uniforms()

func _build_mask_pass() -> void:
	# Shares the main World3D, so there is one scene and no duplicated
	# geometry to keep in step -- only a second camera looking at it through a
	# cull mask. transparent_bg is what makes the result a MASK: anything this
	# camera can see is opaque, everything else stays at alpha 0.
	_mask_viewport = SubViewport.new()
	_mask_viewport.world_3d = get_viewport().world_3d
	_mask_viewport.own_world_3d = false
	_mask_viewport.transparent_bg = true
	_mask_viewport.size = _frame
	_mask_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_mask_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_mask_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	add_child(_mask_viewport)

	_mask_camera = Camera3D.new()
	_mask_camera.cull_mask = 1 << (OUTLINE_LAYER - 1)
	_mask_camera.current = true
	_mask_viewport.add_child(_mask_camera)

func _build_quad() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)

	_mat = ShaderMaterial.new()
	# The renderer decides, not the project setting. Asking the live
	# RenderingServer means one exported project can run Forward+ on the
	# desktop and Compatibility on the web with no second scene and no build
	# flag -- and means a missing normal buffer can never reach the shader as
	# a compile error, which is how this was found in the first place.
	var fwd := has_normal_buffer()
	_mat.shader = load(SHADER_FORWARD if fwd else SHADER_COMPAT)
	if not fwd and normals_source == 0:
		normals_source = 1
	_mat.set_shader_parameter("palette_tex", _look.palette)
	_mat.set_shader_parameter("palette_oklab_tex", _look.palette_oklab)
	# Ramps are optional: a median-cut palette has none, and the shader falls
	# back to searching the whole palette when ramp_count is 0.
	if _look.ramps:
		_mat.set_shader_parameter("ramp_tex", _look.ramps)
	_mat.set_shader_parameter("mask_tex", _mask_viewport.get_texture())
	# Drawn FIRST among transparent surfaces, which is the opposite of the
	# obvious choice and the only one that works.
	#
	# Godot copies the screen once, after the opaque pass and before the
	# transparent one. The quad can therefore never see transparent geometry
	# however it is sorted -- and sorted last it covers the screen with a copy
	# taken before that geometry existed, so every transparent surface in the
	# scene silently disappears. Not drawn over: gone, with no error anywhere.
	#
	# Sorted first instead, the quad quantizes the opaque scene and then gets
	# out of the way. Transparent surfaces draw on top of a finished frame and
	# quantize themselves -- see pixel_water.gdshader, which carries the same
	# palette. One scene render, and transparency works.
	_mat.render_priority = -128

	var mi := MeshInstance3D.new()
	mi.mesh = quad
	mi.material_override = _mat
	# The quad is placed in clip space by the vertex shader, so its real AABB
	# is meaningless and Godot's culler will throw it away from most angles.
	# Ignoring culling entirely is the fix; a huge custom AABB only postpones
	# the problem to a bigger scene.
	mi.extra_cull_margin = 16384.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_camera.add_child(mi)

static func has_normal_buffer() -> bool:
	## Forward+ is the only renderer that writes a normal-roughness buffer.
	## Mobile does not either, which is easy to forget because it is not the
	## renderer the web question is about.
	return RenderingServer.get_current_rendering_method() == "forward_plus"

static func screen_is_linear() -> bool:
	## Whether the SCREEN TEXTURE arrives linear.
	##
	## Yes under every renderer, which is not the obvious answer and is why
	## this is a function with a comment rather than a constant. The reasoning
	## is in docs/web-export.md: all four combinations of these two flags were
	## swept under Compatibility against the palette, and the two with
	## `screen_is_linear` false came back at 61,458 and 228,795 off-palette
	## pixels against 8,114 for this one. The screen copy is linear; it is the
	## WRITE that differs.
	##
	## A SEPARATE question from has_normal_buffer, and conflating those two
	## costs a whole afternoon: Mobile has no normal buffer but is still
	## linear.
	return true

static func albedo_is_linear() -> bool:
	## Whether ALBEDO is expected linear on the way OUT -- a different question
	## from how the screen texture arrives, and the one that actually varies.
	##
	## This is the half that was wrong. Both flags were being set from
	## `screen_is_linear()`, so under Compatibility both came out false -- the
	## (no, no) row of the sweep in docs/web-export.md, 61,458 off-palette
	## pixels, against 8,114 for the (yes, no) row the sweep identified as
	## best. The repo measured the right answer, wrote it down in three places,
	## and then wired both uniforms to one function. Nothing failed loudly:
	## every colour in the frame simply sat a hair off its palette entry, which
	## is exactly the failure the palette check exists to catch and exactly the
	## one that looks like nothing in a picture.
	##
	## Under Forward+ both are true and this is indistinguishable from the old
	## behaviour, which is why no desktop frame moves.
	return RenderingServer.get_current_rendering_method() != "gl_compatibility"

func push_uniforms() -> void:
	var q: Dictionary = _look.quantize()
	var o: Dictionary = _look.outline()
	var vp := Vector2(_frame)
	_mat.set_shader_parameter("palette_size", _look.palette_size)
	_mat.set_shader_parameter("ramp_count", _look.ramp_count if ramps_enabled else 0)
	_push_profiles()
	_mat.set_shader_parameter("ramp_tolerance", float(q.get("ramp_tolerance", 0.02)))
	# The ramp the sky and the haze belong to. -1 when the look does not name
	# one, which puts the background back on a search of the whole palette.
	_mat.set_shader_parameter("sky_ramp",
		_look.ramp_id(String(q.get("sky_ramp", ""))) if ramps_enabled else -1)
	_push_open_ramps(String(q.get("sky_ramp", "")))
	_mat.set_shader_parameter("posterize_levels", int(q.get("posterize_levels", 8)))
	var pr: Array = q.get("posterize_range", [0.0, 1.0])
	_mat.set_shader_parameter("posterize_range", Vector2(float(pr[0]), float(pr[1])))
	# Ordered dithering is off unless the look names a pattern. Only bayer4
	# exists; anything else is treated as off rather than guessed at.
	var dither_on: bool = String(q.get("dither", "none")) == "bayer4"
	_mat.set_shader_parameter("dither_strength",
		float(q.get("dither_strength", 0.25)) if dither_on else 0.0)
	_mat.set_shader_parameter("dither_offset", Vector2(PixelStage.PAD, PixelStage.PAD))
	_mat.set_shader_parameter("quantize_enabled", quantize_enabled)
	_mat.set_shader_parameter("outlines_enabled", outlines_enabled and bool(o.get("enabled", true)))
	_mat.set_shader_parameter("mask_enabled", mask_enabled)
	_mat.set_shader_parameter("debug_mode", debug_mode)
	_mat.set_shader_parameter("normals_source", normals_source)
	_mat.set_shader_parameter("screen_is_linear", screen_linear)
	_mat.set_shader_parameter("albedo_is_linear", albedo_linear)
	_mat.set_shader_parameter("normal_threshold", float(o.get("normal_threshold", 0.55)))
	_mat.set_shader_parameter("outline_darken", float(o.get("darken_L", 0.18)))
	# One darkness for every edge is the flattest possible choice. These two
	# make an outline depend on the light and on whether it is adding anything.
	_mat.set_shader_parameter("outline_lit_rim", bool(o.get("lit_rim", false)))
	_mat.set_shader_parameter("outline_skip_contrast", float(o.get("skip_contrast", 0.0)))
	_mat.set_shader_parameter("texel", Vector2(1.0 / vp.x, 1.0 / vp.y))
	_push_bold(o.get("bold", {}))

	# Which ramp cycles. The offset itself is pushed every frame from _process,
	# because it comes from the clock.
	var cy: Dictionary = _look.data.get("cycle", {})
	_cycle_fps = float(cy.get("fps", 0.0))
	var cycle_on: bool = (cycling_enabled and ramps_enabled
		and bool(cy.get("enabled", false)) and String(cy.get("ramp", "")) != "")
	_mat.set_shader_parameter("specular_enabled", specular_enabled)
	_mat.set_shader_parameter("cycle_ramp",
		_look.ramp_id(String(cy.get("ramp", ""))) if cycle_on else -1)

	var ao: Dictionary = _look.data.get("contact", {})
	_mat.set_shader_parameter("ao_enabled",
		contact_enabled and bool(ao.get("enabled", false)))
	_mat.set_shader_parameter("ao_radius", float(ao.get("radius_px", 2.0)))
	_mat.set_shader_parameter("ao_range", float(ao.get("range", 1.5)))
	_mat.set_shader_parameter("ao_bias", float(ao.get("bias", 0.02)))
	_mat.set_shader_parameter("ao_threshold", float(ao.get("threshold", 0.30)))
	_mat.set_shader_parameter("ao_threshold2", float(ao.get("threshold2", 0.70)))
	_mat.set_shader_parameter("ao_darken", float(ao.get("darken_L", 0.10)))

	var st: Dictionary = _look.data.get("stylize", {})
	_mat.set_shader_parameter("hue_shift", float(st.get("hue_shift", 0.0)))
	_mat.set_shader_parameter("chroma_boost", float(st.get("chroma_boost", 1.0)))
	_mat.set_shader_parameter("shadow_hue_rad", deg_to_rad(float(st.get("shadow_hue_deg", 278.0))))
	_mat.set_shader_parameter("light_hue_rad", deg_to_rad(float(st.get("light_hue_deg", 82.0))))

	var at: Dictionary = _look.data.get("atmosphere", {})
	_mat.set_shader_parameter("atmosphere_enabled",
		atmosphere_enabled and bool(at.get("enabled", false)))
	_mat.set_shader_parameter("atmosphere_lab",
		Look.srgb_to_oklab(Look.color_of(String(at.get("color", "#4a6085")))))
	_mat.set_shader_parameter("atmosphere_start", float(at.get("start", 0.2)))
	_mat.set_shader_parameter("atmosphere_end", float(at.get("end", 0.8)))
	_mat.set_shader_parameter("atmosphere_strength", float(at.get("strength", 0.5)))
	_mat.set_shader_parameter("depth_range", float(_camera.far))
	# depth_threshold in the look file is a fraction of the rig's depth range;
	# the shader works in view-space units, so it is converted here rather than
	# leaving two different meanings for one name.
	_mat.set_shader_parameter("depth_threshold",
		float(o.get("depth_threshold", 0.004)) * float(_camera.far))

const MAX_OPEN_RAMPS := 4

func _push_open_ramps(sky_name: String) -> void:
	## The sky ramp first, then whatever the lights have asked for.
	##
	## The sky ramp goes in the SET rather than being handled on its own,
	## because it was never a special case -- it was the first open ramp. The
	## shader keeps a separate `sky_ramp` only for the background, which has no
	## material and takes its span from the depth test.
	var ids := PackedInt32Array()
	ids.resize(MAX_OPEN_RAMPS)
	ids.fill(-1)
	if not ramps_enabled:
		_mat.set_shader_parameter("open_ramps", ids)
		_mat.set_shader_parameter("open_ramp_count", 0)
		return
	var wanted: Array[String] = []
	if sky_name != "":
		wanted.append(sky_name)
	for n in open_ramp_names:
		# One entry per ramp however many lights name it. Three torches on one
		# warm ramp cost the same search as one, which is the whole reason this
		# is a set of ramps rather than a list of lights.
		if not wanted.has(n):
			wanted.append(n)
	var n_set := 0
	for name in wanted:
		if n_set >= MAX_OPEN_RAMPS:
			push_warning(("[pixel_forge] more than %d open ramps; '%s' ignored. "
				+ "Every open ramp is searched on every ramped pixel, so this "
				+ "is a cost ceiling rather than an arbitrary one -- give the "
				+ "lights that share an art direction the same ramp.")
				% [MAX_OPEN_RAMPS, name])
			continue
		var id := _look.ramp_id(name)
		if id < 0:
			push_warning("[pixel_forge] open ramp '%s' is not in the palette" % name)
			continue
		ids[n_set] = id
		n_set += 1
	_mat.set_shader_parameter("open_ramps", ids)
	_mat.set_shader_parameter("open_ramp_count", n_set)

func add_open_ramp(name: String) -> void:
	## Called by a PixelLight when it enters the tree.
	if name == "" or open_ramp_names.has(name):
		return
	open_ramp_names.append(name)
	if _mat:
		push_uniforms()

func remove_open_ramp(name: String) -> void:
	## Called by a PixelLight when it leaves. A light that has been freed must
	## stop costing a palette search -- a level that spawns and destroys torches
	## would otherwise accumulate ramps until it hit the ceiling.
	var i := open_ramp_names.find(name)
	if i < 0:
		return
	open_ramp_names.remove_at(i)
	if _mat:
		push_uniforms()

func _push_profiles() -> void:
	## The per-material table: which ramp each material snaps within and the
	## band range it spends its levels across.
	##
	## Pushed once, from push_uniforms. The comment here used to say the table
	## grows as a scene is populated and _process polled profile_count() every
	## frame to catch it -- both left over from when profiles were allocated
	## lazily on first use. They are allocated up front in sorted name order
	## now, and have to be: the id is written into the roughness channel and so
	## into anything serialised, and allocating on demand made it depend on the
	## order a scene happened to ask for its materials. So the count cannot
	## change after Materials._init, and the poll was a per-frame branch that
	## could never fire.
	if mats == null or not ramps_enabled:
		_mat.set_shader_parameter("profile_count", 0)
		return
	var tex := mats.profiles()
	if tex:
		_mat.set_shader_parameter("profile_tex", tex)
	_mat.set_shader_parameter("profile_count", mats.profile_count())
	_mat.set_shader_parameter("profile_steps", float(mats.steps()))

func _process(_delta: float) -> void:
	if _mat and _cycle_fps != 0.0:
		# Driven from the STEPPED clock, not from delta, for the reason every
		# other moving thing here is: a palette that turns at the refresh rate
		# animates at 60fps inside a frame that animates at 12, and the one
		# part of the picture that slides is the part meant to look oldest.
		var off := int(floor(PixelClock.now() * _cycle_fps))
		if off != _cycle_pushed:
			_cycle_pushed = off
			_mat.set_shader_parameter("cycle_offset", off)
	if _mask_viewport:
		# A viewport set to UPDATE_ALWAYS re-renders the whole scene every
		# frame whether or not anything reads it. Switching it off when the
		# mask is unused is the difference between a feature that costs
		# nothing when disabled and one that costs a full scene pass forever.
		#
		# Assigned only on a CHANGE. This was written unconditionally every
		# frame, and a Viewport setter is not a field store -- it reaches
		# through to the RenderingServer each time, to tell it the thing it
		# already knew.
		var want := (SubViewport.UPDATE_ALWAYS
			if mask_enabled and outlines_enabled else SubViewport.UPDATE_DISABLED)
		if _mask_viewport.render_target_update_mode != want:
			_mask_viewport.render_target_update_mode = want
	if _mat and _camera and key_light:
		# World to view. The normal buffer is in view space, so the light has
		# to be too, and the camera moves every frame.
		#
		# transposed(), not inverse(). For an orthonormal basis they are the
		# same matrix, and PixelCamera never scales -- but inverse() computes a
		# determinant and three cross products to find that out, every frame.
		var to_light: Vector3 = key_light.global_transform.basis.z.normalized()
		var light_view: Vector3 = _camera.global_transform.basis.transposed() * to_light
		_mat.set_shader_parameter("key_dir_view", light_view)
		# The half-vector between the light and the eye, in view space.
		#
		# One vector for the whole frame, which is only true because the camera
		# is ORTHOGRAPHIC: every ray is parallel, so the view direction is the
		# constant (0,0,1) rather than something that varies per pixel. Under a
		# perspective camera this would have to be computed per fragment from
		# the reconstructed view position.
		_mat.set_shader_parameter("key_half_view",
			(light_view + Vector3(0.0, 0.0, 1.0)).normalized())
	if _mask_camera and _camera:
		# Only while the mask is actually being rendered. Keeping a disabled
		# viewport's camera in step is work nothing reads.
		if _mask_viewport == null or _mask_viewport.render_target_update_mode != SubViewport.UPDATE_DISABLED:
			_mask_camera.global_transform = _camera.global_transform
			_mask_camera.projection = _camera.projection
			_mask_camera.size = _camera.size
			_mask_camera.near = _camera.near
			_mask_camera.far = _camera.far

func set_palette_size(n: int) -> void:
	## For the bench only: shrink the search without changing the palette, to
	## measure what each extra entry in the loop actually costs.
	_mat.set_shader_parameter("palette_size", n)

func _push_bold(b: Dictionary) -> void:
	## The bold border: a constant ring around objects flagged with set_bold(),
	## for whatever the player can interact with. Opt-in from the look --
	## `outline.bold.px` absent or 0 leaves the shader's loop switched off, so a
	## look that never asked for it pays nothing.
	##
	## The colour is the darkest entry of the named ramp (default "ink"), which
	## keeps it a palette colour; with no such ramp, the darkest entry of the
	## whole palette.
	var px := int(b.get("px", 0))
	var id := _look.ramp_id(String(b.get("ramp", "ink")))
	var c: Color
	if id >= 0:
		c = _look.palette_entry(_look.ramp_span(id).x)
	else:
		c = Color.WHITE
		for i in _look.palette_size:
			var e := _look.palette_entry(i)
			if e.get_luminance() < c.get_luminance():
				c = e
	_mat.set_shader_parameter("bold_px", px if has_normal_buffer() else 0)
	_mat.set_shader_parameter("bold_color", Vector3(c.r, c.g, c.b))
	_mat.set_shader_parameter("bold_depth_tol", float(b.get("depth_tolerance", 0.6)))

static func set_bold(node: GeometryInstance3D, on: bool) -> void:
	## Give one object the bold border (outline.bold in the look). Per INSTANCE:
	## the flag is an instance uniform of pixel_surface, written into the
	## normal buffer beside the material id, so it costs no material of its own
	## and no extra render. Forward+ only -- see docs/web-export.md.
	node.set_instance_shader_parameter("pf_bold", 1.0 if on else 0.0)

static func set_outlined(node: GeometryInstance3D, on: bool) -> void:
	## Per-asset outline control, which is the whole reason for the mask pass.
	if on:
		node.layers |= 1 << (OUTLINE_LAYER - 1)
	else:
		node.layers &= ~(1 << (OUTLINE_LAYER - 1))
