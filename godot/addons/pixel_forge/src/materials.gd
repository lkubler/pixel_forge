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
	"glass": "res://addons/pixel_forge/shaders/pixel_glass.gdshader",
}

var _defs: Dictionary
var _cache: Dictionary = {}
var _animated: Array = []
## Materials that sample an authored texture, so the path can be switched off
## and the frame compared -- a feature with no way to turn it off has no way to
## prove it is doing anything.
var _textured: Array = []
## Materials that light themselves, so emission can be switched off and the
## frame compared -- the same rule _textured follows: a feature with no way to
## turn it off has no way to prove it is doing anything.
var _emissive: Array = []
var _emission_strength: Dictionary = {}

## One entry per material, in the order get_material first built them: the
## ramp it snaps within, and the lightness range its bands are spent across.
## The index into this IS the id the surface shader writes into the roughness
## channel, so the post pass can look up both without a second scene pass.
##
## It used to carry only the ramp. Bands stayed global, which is listed in
## VERIFY.md as a sharp edge -- one band count for a whole frame, when a scene
## mixing a large flat wall with a small bright motif wants two. The sign made
## it concrete: the demo's range is spent across L 0.10..0.60 where its
## geometry lives, and a gold arrow at L 0.76 was clamped into the top band and
## snapped back onto the plate it was drawn on.
var _profiles: Array = []
var _profile_tex: ImageTexture
var _profile_dirty := true
var _profile_index: Dictionary = {}
var _nearest_cache: Dictionary = {}
var _albedo_lab: Dictionary = {}
var _tpu: float

var _look: Look

const DEFAULT_STEPS := 32
const MAX_STEPS := 64
var _steps := DEFAULT_STEPS
var _aliases: Dictionary = {}

## The library material a slot name means: itself, what it's an alias of, or
## "" if neither.
func resolve(name: String) -> String:
	if _defs.has(name):
		return name
	var a := String(_aliases.get(name, ""))
	return a if _defs.has(a) else ""

## The steps the material id is written in (the library's `max_materials`).
func steps() -> int:
	return _steps

func _init(look: Look) -> void:
	_look = look
	_tpu = look.pixels_per_unit()
	var parsed := Look.read_json(library_path(), "material library")
	# `assert` before, which Godot strips from a release export -- see
	# Look.read_json. A missing library then indexed null and crashed in the
	# engine rather than naming the file.
	_defs = parsed.get("materials", {})
	if _defs.is_empty():
		push_error("[pixel_forge] the material library at %s has no 'materials' block."
			% library_path())
	# How many materials a project may have is the project's call: the id
	# rides the 8-bit roughness channel as one of `max_materials` codes (0 is
	# "none", so N holds N - 1), and the bold flag doubles that. 32 by
	# default, four levels a code; 64 leaves two, still twice the round trip's
	# error. Above that the margin is gone, so it's capped.
	_steps = clampi(int(parsed.get("max_materials", DEFAULT_STEPS)), 8, MAX_STEPS)
	# Slot names that mean an existing material: {"boot": "leather"}. A model
	# can name its parts for what they are without each name costing a
	# material -- and without falling through to the nearest colour, which
	# knows nothing of patterns or ramps and dressed boots as loose rock.
	_aliases = parsed.get("aliases", {})
	for k in _aliases:
		if not String(k).begins_with("_") and not _defs.has(String(_aliases[k])):
			push_warning("[pixel_forge] alias '%s' names '%s', which the library does not have" % [k, _aliases[k]])
	if _defs.size() > _steps - 1:
		push_warning(("[pixel_forge] %d materials in %s, but max_materials %d holds %d (code 0 " +
			"means 'none'): raise max_materials, or the last ones read as bold or as nothing.")
			% [_defs.size(), library_path(), _steps, _steps - 1])
	_build_profiles()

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
	if not _defs.has(name):
		# A typed name that is not in the library. `assert` before, which is
		# stripped from a release export, so a shipped game indexed a missing
		# key and crashed instead of saying which name was wrong. Returning
		# null leaves the surface with whatever the importer gave it, which
		# renders obviously wrong -- the same "loudly wrong beats a silent
		# default" rule _apply_to already follows.
		push_error("[pixel_forge] no material '%s' in %s. Available: %s"
			% [name, library_path(), ", ".join(names_on_disk())])
		return null
	var d: Dictionary = _defs[name]
	var kind := String(d.get("shader", "surface"))

	var m := ShaderMaterial.new()
	m.shader = load(SHADERS[kind])
	if kind == "water":
		_build_water(m, d)
		_cache[name] = m
		return m
	if kind == "glass":
		_build_glass(m, d)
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
	# A surface that is its own light source. It lights nothing but itself --
	# see the note in pixel_surface.gdshader -- so a glowing lamp is this plus a
	# PixelLight beside it.
	var emit := float(d.get("emission", 0.0))
	m.set_shader_parameter("emission", emit)
	if emit > 0.0:
		_emissive.append(m)
	# Which run of palette entries this material shades along. -1 when the
	# material names no ramp or the palette has none, which the shader reads as
	# "snap across the whole palette" -- the behaviour everything had before.
	var ramp := String(d.get("ramp", ""))
	if ramp != "" and _look.ramp_id(ramp) < 0:
		push_warning("material '%s' names ramp '%s', which the palette does not have"
			% [name, ramp])
	m.set_shader_parameter("profile_id", profile_id(name))
	m.set_shader_parameter("profile_steps", float(_steps))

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
			_textured.append(m)
	# Texels per world unit IS pixels per world unit. They are the same number
	# because that is the entire trick: one texel lands on one screen pixel and
	# never drifts off it.
	m.set_shader_parameter("texels_per_unit", _tpu)
	_cache[name] = m
	return m

func _build_glass(m: ShaderMaterial, d: Dictionary) -> void:
	## A pane. The SIMPLE transparent case, and the one most games actually
	## need -- a window, a bottle, a display case. See pixel_glass.gdshader.
	m.set_shader_parameter("tint", Look.color_of(String(d.get("tint", "#6a9fb7"))))
	m.set_shader_parameter("sheen", Look.color_of(String(d.get("sheen", "#cce6ea"))))
	for key in ["coverage", "sheen_strength"]:
		if d.has(key):
			m.set_shader_parameter(key, float(d[key]))
	_transparent_common(m, d, "glass_ramp")


func _build_water(m: ShaderMaterial, d: Dictionary) -> void:
	for key in ["shallow", "deep", "foam"]:
		m.set_shader_parameter(key, Look.color_of(String(d.get(key, "#808080"))))
	for key in ["depth_fade", "foam_depth", "feature", "stretch", "speed",
			"wrinkle_cut", "alpha_shallow", "alpha_deep", "refraction"]:
		if d.has(key):
			m.set_shader_parameter(key, float(d[key]))
	m.set_shader_parameter("texels_per_unit", _tpu)
	_transparent_common(m, d, "water_ramp")


func _transparent_common(m: ShaderMaterial, d: Dictionary, ramp_uniform: String) -> void:
	## WHAT EVERY TRANSPARENT MATERIAL NEEDS, in one place.
	##
	## A transparent surface quantizes itself -- the post pass is drawn before
	## it and can never reach it -- so it carries its own copy of the palette,
	## the posterize settings and both colour-space flags. Those five were
	## written out twice the moment there were two transparent shaders, which
	## is exactly how the two halves of a rule drift apart.
	var q: Dictionary = _look.quantize()
	# The same renderer question the post pass asks. Every transparent
	# surface has to agree about this or it snaps against a shifted frame.
	m.set_shader_parameter("screen_is_linear", PixelPost.screen_is_linear())
	m.set_shader_parameter("albedo_is_linear", PixelPost.albedo_is_linear())
	m.set_shader_parameter("palette_tex", _look.palette)
	m.set_shader_parameter("palette_oklab_tex", _look.palette_oklab)
	m.set_shader_parameter("palette_size", _look.palette_size)
	m.set_shader_parameter("posterize_levels", int(q.get("posterize_levels", 8)))
	var pr: Array = q.get("posterize_range", [0.0, 1.0])
	m.set_shader_parameter("posterize_range", Vector2(float(pr[0]), float(pr[1])))

	# A transparent surface can name a ramp like anything else. It cannot reach
	# the profile table -- the id travels through the normal buffer and a
	# transparent surface never writes one -- so its span is handed over
	# directly.
	var wramp := String(d.get("ramp", ""))
	var wid := _look.ramp_id(wramp) if wramp != "" else -1
	var wspan := _look.ramp_span(wid) if wid >= 0 else Vector2i.ZERO
	if wramp != "" and wid < 0:
		push_warning("transparent material names ramp '%s', which the palette lacks" % wramp)
	m.set_shader_parameter(ramp_uniform, wspan)

func _oklab_table() -> Dictionary:
	## Every library albedo in Oklab, converted once.
	##
	## nearest_by_colour used to convert the whole library on every cache miss,
	## so importing an asset pack whose surfaces are all slightly different
	## shades -- which is every asset pack -- ran the full sRGB->Oklab chain
	## (three pow() calls per channel) once per material per distinct colour.
	## The table changes when the look is edited and at no other moment.
	if not _albedo_lab.is_empty():
		return _albedo_lab
	for name in _defs:
		var d: Dictionary = _defs[name]
		# A material with no albedo of its own -- water, a textured motif --
		# has no colour to be matched against and is left out. Matching a chair
		# onto the water material because both are blue-ish is the kind of
		# answer that is worse than no answer.
		if d.has("albedo"):
			_albedo_lab[String(name)] = Look.srgb_to_oklab(
				Look.color_of(String(d["albedo"])))
	return _albedo_lab

func _build_profiles() -> void:
	## One profile per material in the library, allocated up front in SORTED
	## NAME ORDER.
	##
	## Up front and sorted, rather than lazily as each material is first asked
	## for, because the id is written into the roughness channel and therefore
	## into anything that gets serialised. Allocating on demand made the id
	## depend on the order a scene happened to request its materials -- so a
	## level saved as a .tscn baked in ids that addressed different profiles
	## the next run, and came back with the wrong ramps and the wrong band
	## ranges. The round-trip check is what caught it.
	##
	## Every material gets one, including those with no ramp: the id has to
	## address a MATERIAL rather than a ramp, or a material without a ramp has
	## no way to say anything about its own bands. That is the sign's case --
	## it spans wood, accent and neutral, so no single ramp is right for it,
	## and it still needs a wider band range than the scene around it.
	_profiles.clear()
	_profile_index.clear()
	var names := _defs.keys()
	names.sort()
	for name in names:
		var d: Dictionary = _defs[name]
		var ramp := String(d.get("ramp", ""))
		var rid := _look.ramp_id(ramp) if ramp != "" else -1
		var span := _look.ramp_span(rid) if rid >= 0 else Vector2i.ZERO
		var lo := 0.0
		var hi := 0.0
		if d.has("posterize_range"):
			var pr: Array = d["posterize_range"]
			lo = float(pr[0])
			hi = float(pr[1])
		# How hard this material catches the key light, and how tight the
		# highlight is. 0 strength means none, which is the default and is right
		# for almost everything: a highlight on stone, earth or bark reads as a
		# mistake. It is for what is wet, polished or metal.
		var spec := float(d.get("specular", 0.0))
		# Stored as a byte over a 0..64 range, because the useful span of a
		# Blinn exponent here is narrow and a byte of 0..255 would spend most of
		# its resolution on values that all look identical.
		var tight := clampf(float(d.get("specular_tight", 24.0)) / 64.0, 0.0, 1.0)
		_profile_index[String(name)] = _profiles.size()
		_profiles.append({"name": String(name), "start": span.x, "count": span.y,
						  "lo": lo, "hi": hi,
						  "spec": clampf(spec, 0.0, 1.0), "spec_tight": tight})
	_profile_dirty = true

func profile_id(name: String) -> int:
	return int(_profile_index.get(name, -1))

func profiles() -> Texture2D:
	## One column per material, TWO rows.
	##
	## Row 0: r = first palette entry of the ramp, g = how many (0 for no ramp),
	## b and a = the lightness range the bands are spent across, as bytes, with
	## a of 0 meaning "use the look's global range".
	##
	## Row 1: r = specular strength, g = tightness, both as bytes. A second row
	## rather than a second texture because row 0 has no channel left -- and
	## rather than a second pass because a highlight is a property of the
	## MATERIAL, which is a thing the post pass can already look up by the id
	## riding the roughness channel. The alternative was giving the surface
	## shader a light() function, which would mean reimplementing Godot's whole
	## lighting model to add one term to it.
	if _profile_tex and not _profile_dirty:
		return _profile_tex
	if _profiles.is_empty():
		return null
	var img := Image.create(_profiles.size(), 2, false, Image.FORMAT_RGBA8)
	for i in _profiles.size():
		var p: Dictionary = _profiles[i]
		img.set_pixel(i, 0, Color8(int(p["start"]), int(p["count"]),
								   int(round(float(p["lo"]) * 255.0)),
								   int(round(float(p["hi"]) * 255.0))))
		img.set_pixel(i, 1, Color8(int(round(float(p["spec"]) * 255.0)),
								   int(round(float(p["spec_tight"]) * 255.0)),
								   0, 255))
	_profile_tex = ImageTexture.create_from_image(img)
	_profile_dirty = false
	return _profile_tex

func profile_count() -> int:
	return _profiles.size()

func library_name_for(surface: Material) -> String:
	## Which library material a glTF surface should take.
	##
	## Three answers, tried in order, and the order is the whole design:
	##
	##   1. the surface material's NAME, or what the library's `aliases` say it
	##      means. Model a chair as one object with slots called `wood` and
	##      `cloth` and it just works.
	##   2. the nearest library material by COLOUR. For art that arrives with
	##      names no library has -- every asset pack ever -- "some kind of
	##      brown" is enough to land on the project's brown.
	##
	## Name before colour, and not the other way round, because a name survives
	## a change of palette and a colour does not. `bark` still means bark when
	## the forest becomes a moon; #8B5A2B means nothing there, and will find
	## whatever happens to be least unlike it. A name also carries what a
	## colour cannot: a material here is a colour AND a pattern AND a ramp, and
	## no shade of brown says whether you meant planks or earth.
	##
	## There used to be a third answer between them -- the object's own name,
	## as `thing__material`. It is gone. A node name is the first thing
	## somebody renames in an editor and Godot mangles it on duplicate, and
	## reading it here meant this repo's own assets took a path no imported
	## asset ever would.
	if surface and resolve(surface.resource_name) != "":
		return resolve(surface.resource_name)
	if surface is StandardMaterial3D:
		return nearest_by_colour((surface as StandardMaterial3D).albedo_color)
	return ""

func nearest_by_colour(c: Color) -> String:
	## The library material whose albedo is closest in Oklab.
	##
	## Oklab rather than RGB because RGB distance does not match what a person
	## means by "closest colour" -- the same reason the palette snap works in
	## Oklab, and the same function doing it.
	if _nearest_cache.has(c):
		return _nearest_cache[c]
	var want := Look.srgb_to_oklab(c)
	var best := 1e9
	var chosen := ""
	var table := _oklab_table()
	for name in table:
		var dd: float = (table[name] - want).length_squared()
		if dd < best:
			best = dd
			chosen = String(name)
	_nearest_cache[c] = chosen
	return chosen

func apply_to(node: Node) -> Dictionary:
	## Give every mesh under `node` its materials, per SURFACE.
	##
	## Per surface rather than per object is what lets one mesh carry several
	## colours. material_override is cleared first because it wins over the
	## surface overrides and would silently paint the whole thing one colour.
	var stats := {"surfaces": 0, "by_name": 0, "by_colour": 0, "unknown": {}}
	_apply_to(node, stats)
	return stats

func _apply_to(node: Node, stats: Dictionary) -> void:
	if node is PixelMesh:
		# It names its own material. Nothing to resolve, and resolving anyway
		# would set surface overrides that fight the one it asked for.
		(node as PixelMesh).apply(self)
	elif node is MeshInstance3D and node.mesh:
		var mi: MeshInstance3D = node
		mi.material_override = null
		for i in mi.mesh.get_surface_count():
			var surface := mi.mesh.surface_get_material(i)
			var want := library_name_for(surface)
			if want == "":
				# Nothing to go on: the surface has no material at all, so it
				# keeps whatever the importer gave it and renders obviously
				# wrong. Loudly wrong beats a silent default -- a surface that
				# quietly takes "stone" is a mistake nobody finds.
				stats["unknown"][String(mi.name)] = true
				continue
			mi.set_surface_override_material(i, get_material(want))
			stats["surfaces"] += 1
			if surface and resolve(surface.resource_name) != "":
				stats["by_name"] += 1
			else:
				stats["by_colour"] += 1
	for child in node.get_children():
		_apply_to(child, stats)

func emission_enabled(on: bool) -> void:
	## Switch every emissive material back to an ordinary surface. Used by
	## `./check.sh emissive` as the counter-test: if the frame is identical with
	## it off, emission was never reaching the shader and the lamp was being
	## read as its flat albedo -- which still passes the palette check.
	for m in _emissive:
		if not _emission_strength.has(m):
			_emission_strength[m] = m.get_shader_parameter("emission")
		m.set_shader_parameter("emission",
			_emission_strength[m] if on else 0.0)

func emissive_count() -> int:
	return _emissive.size()

func textures_enabled(on: bool) -> void:
	## Switch the image path off, leaving every material's flat albedo. Used by
	## `./check.sh texture` as the counter-test: if the frame is identical with
	## it off, the texture was never reaching the shader.
	for m in _textured:
		m.set_shader_parameter("use_texture", on)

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
