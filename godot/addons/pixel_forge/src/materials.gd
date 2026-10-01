class_name Materials
extends RefCounted
## The material library, turned into ShaderMaterials.
##
## Every surface in a scene is one of these plus a transform. That is the whole
## authoring model: there are no UVs to unwrap, no textures to import and no
## per-object setup, because pixel_surface.gdshader projects from world space.
## Building a scene is placing shapes and naming materials.

const PATH := "res://look/materials.json"
const FALLBACK := "res://addons/pixel_forge/defaults/materials.json"

const SHADERS := {
	"surface": "res://addons/pixel_forge/shaders/pixel_surface.gdshader",
	"water": "res://addons/pixel_forge/shaders/pixel_water.gdshader",
}

var _shader: Shader
var _defs: Dictionary
var _cache: Dictionary = {}
var _animated: Array = []
var _tpu: float

var _look: Look

func _init(look: Look) -> void:
	_look = look
	_shader = load("res://addons/pixel_forge/shaders/pixel_surface.gdshader")
	_tpu = look.pixels_per_unit()
	var path := PATH if FileAccess.file_exists(PATH) else FALLBACK
	var text := FileAccess.get_file_as_string(path)
	assert(text != "", "no materials at %s" % path)
	_defs = JSON.parse_string(text)["materials"]

static func library_path() -> String:
	## The project's library if it has one, the addon's otherwise.
	return PATH if FileAccess.file_exists(PATH) else FALLBACK

static func names_on_disk() -> PackedStringArray:
	## The material names without building anything, for the editor dropdown.
	## PixelMesh needs them before there is a running stage to ask.
	var text := FileAccess.get_file_as_string(library_path())
	if text == "":
		return PackedStringArray()
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY or not parsed.has("materials"):
		return PackedStringArray()
	var out := PackedStringArray()
	for k in parsed["materials"].keys():
		out.append(String(k))
	out.sort()
	return out

func names() -> Array:
	return _defs.keys()

func get_material(name: String) -> ShaderMaterial:
	if _cache.has(name):
		return _cache[name]
	assert(_defs.has(name), "no material '%s' in the library" % name)
	var d: Dictionary = _defs[name]
	var kind := String(d.get("shader", "surface"))

	var m := ShaderMaterial.new()
	m.shader = load(SHADERS[kind])
	if kind == "water":
		_build_water(m, d)
		_animated.append(m)
		_cache[name] = m
		return m
	m.set_shader_parameter("albedo", Look.color_of(String(d.get("albedo", "#808080"))))
	m.set_shader_parameter("tint", Look.color_of(String(d.get("tint", "#808080"))))
	m.set_shader_parameter("tint_mix", float(d.get("tint_mix", 0.0)))
	m.set_shader_parameter("pattern", int(d.get("pattern", 0)))
	m.set_shader_parameter("feature", float(d.get("feature", 3.0)))
	m.set_shader_parameter("contrast", float(d.get("contrast", 0.1)))
	m.set_shader_parameter("seed", float(d.get("seed", 0.0)))
	# Which run of palette entries this material shades along. -1 when the
	# material names no ramp or the palette has none, which the shader reads as
	# "snap across the whole palette" -- the behaviour everything had before.
	var ramp := String(d.get("ramp", ""))
	var rid := _look.ramp_id(ramp) if ramp != "" else -1
	if ramp != "" and rid < 0:
		push_warning("material '%s' names ramp '%s', which the palette does not have"
			% [name, ramp])
	m.set_shader_parameter("ramp_id", rid)

	# An authored texture, for art whose colour lives in an atlas rather than
	# in a material name.
	#
	# A textured material defaults to NO ramp, because an atlas spans the whole
	# palette by design and constraining it to one run would undo exactly the
	# per-face colour it was brought in for. But it may still name one, and a
	# piece that maps to a single flat region of an atlas wants to: without a
	# ramp its surface pattern is free to snap anywhere, and a red ground
	# speckled with the palette's brightest yellow is what that looks like.
	var tex_path := String(d.get("texture", ""))
	if tex_path != "":
		var tex: Texture2D = load(tex_path)
		if tex == null:
			push_warning("material '%s': no texture at %s" % [name, tex_path])
		else:
			m.set_shader_parameter("albedo_tex", tex)
			m.set_shader_parameter("use_texture", true)
			if ramp == "":
				m.set_shader_parameter("ramp_id", -1)
	# Texels per world unit IS pixels per world unit. They are the same number
	# because that is the entire trick: one texel lands on one screen pixel and
	# never drifts off it.
	m.set_shader_parameter("texels_per_unit", _tpu)
	_cache[name] = m
	return m

func _build_water(m: ShaderMaterial, d: Dictionary) -> void:
	for key in ["shallow", "deep", "foam"]:
		m.set_shader_parameter(key, Look.color_of(String(d.get(key, "#808080"))))
	for key in ["depth_fade", "foam_depth", "feature", "stretch", "speed",
			"wrinkle_cut", "alpha_shallow", "alpha_deep", "refraction"]:
		if d.has(key):
			m.set_shader_parameter(key, float(d[key]))
	m.set_shader_parameter("texels_per_unit", _tpu)

	# The water carries its own copy of the palette, because it has to do its
	# own snapping -- the post pass cannot reach a transparent surface.
	var q: Dictionary = _look.quantize()
	# The same renderer question the post pass asks. Every transparent
	# surface has to agree about this or it snaps against a shifted frame.
	m.set_shader_parameter("screen_is_linear", PixelPost.screen_is_linear())
	m.set_shader_parameter("albedo_is_linear", PixelPost.screen_is_linear())
	m.set_shader_parameter("palette_tex", _look.palette)
	m.set_shader_parameter("palette_oklab_tex", _look.palette_oklab)
	m.set_shader_parameter("palette_size", _look.palette_size)
	m.set_shader_parameter("posterize_levels", int(q.get("posterize_levels", 8)))
	var pr: Array = q.get("posterize_range", [0.0, 1.0])
	m.set_shader_parameter("posterize_range", Vector2(float(pr[0]), float(pr[1])))

func set_frame(frame: Vector2i) -> void:
	## The water's refraction offset is in texels and has to become a UV, so
	## it needs the frame size. It changes with the rig and with the scale.
	for m in _animated:
		m.set_shader_parameter("screen_texel", Vector2(1.0 / float(frame.x), 1.0 / float(frame.y)))

func set_time(t: float) -> void:
	## Pushed from PixelClock, never from TIME. A shader reading TIME animates
	## at the refresh rate and undoes the whole point of the stepped clock --
	## the frames would be pixel art and the water would still slide.
	for m in _animated:
		m.set_shader_parameter("anim_time", t)
