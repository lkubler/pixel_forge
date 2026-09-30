class_name Materials
extends RefCounted
## The material library, turned into ShaderMaterials.
##
## Every surface in a scene is one of these plus a transform. That is the whole
## authoring model: there are no UVs to unwrap, no textures to import and no
## per-object setup, because pixel_surface.gdshader projects from world space.
## Building a scene is placing shapes and naming materials.

const PATH := "res://look/materials.json"

var _shader: Shader
var _defs: Dictionary
var _cache: Dictionary = {}
var _tpu: float

func _init(look: Look) -> void:
	_shader = load("res://shaders/pixel_surface.gdshader")
	_tpu = look.pixels_per_unit()
	var text := FileAccess.get_file_as_string(PATH)
	assert(text != "", "no materials at %s -- run ./check.sh sync" % PATH)
	_defs = JSON.parse_string(text)["materials"]

func names() -> Array:
	return _defs.keys()

func get_material(name: String) -> ShaderMaterial:
	if _cache.has(name):
		return _cache[name]
	assert(_defs.has(name), "no material '%s' in the library" % name)
	var d: Dictionary = _defs[name]

	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("albedo", Look.color_of(String(d.get("albedo", "#808080"))))
	m.set_shader_parameter("tint", Look.color_of(String(d.get("tint", "#808080"))))
	m.set_shader_parameter("tint_mix", float(d.get("tint_mix", 0.0)))
	m.set_shader_parameter("pattern", int(d.get("pattern", 0)))
	m.set_shader_parameter("feature", float(d.get("feature", 3.0)))
	m.set_shader_parameter("contrast", float(d.get("contrast", 0.1)))
	m.set_shader_parameter("seed", float(d.get("seed", 0.0)))
	# Texels per world unit IS pixels per world unit. They are the same number
	# because that is the entire trick: one texel lands on one screen pixel and
	# never drifts off it.
	m.set_shader_parameter("texels_per_unit", _tpu)
	_cache[name] = m
	return m
