class_name Look
extends RefCounted
## Reads a look file -- the same JSON tools/ reads.
##
## A project supplies its own at res://look/look.json, put there by
## `./check.sh sync` and never edited in place: two copies of a look that can
## drift apart is the failure this whole repo exists to stop, so that copy is
## generated and the source of truth is one directory up from the Godot
## project.
##
## A project that has not supplied one gets the addon's. That fallback is what
## makes the addon work in an empty project with no files copied into it, which
## is the difference between something installable and something to be
## cannibalised.

const PATH := "res://look/look.json"
const FALLBACK := "res://addons/pixel_forge/defaults/look.json"

var data: Dictionary
var palette: Texture2D
## The same entries, already in Oklab. The shader compares against Oklab, and
## converting all 32 of them on every pixel of every frame is the same answer
## recomputed 57,600 times a frame for a table that changes when the artist
## edits the look and at no other moment.
var palette_oklab: Texture2D
var palette_size: int

## The ramps, as a texture the shader indexes by ramp id: r = first palette
## entry, g = how many. Empty when the palette has no ramps -- a median-cut
## palette is a cloud of colours rather than a set of runs, and the shader
## falls back to searching the whole thing.
var ramps: Texture2D
var ramp_count: int = 0
var _ramp_index: Dictionary = {}
var _ramp_spans: Array[Vector2i] = []

## The look this instance actually read, so a caller can say which one it got.
var source: String

func _init(path: String = "") -> void:
	source = path if path != "" else resolve(PATH)
	data = read_json(source, "look")
	if not data.has("quantize") or not data["quantize"].has("palette_colors"):
		# Carry on with a one-entry palette rather than letting a null index
		# crash four frames later inside the engine. The game renders a solid
		# colour, which is unmissable and points at the message above it.
		push_error("[pixel_forge] the look at %s has no quantize.palette_colors."
			% source)
		data = {"quantize": {"palette_colors": ["#ff00ff"]},
				"authoring": {"tile_px": 32, "pixels_per_unit": 32.0},
				"outline": {}, "light": {}}
	palette = _build_palette(data["quantize"]["palette_colors"])
	palette_oklab = _build_palette_oklab(data["quantize"]["palette_colors"])
	palette_size = palette.get_width()
	_build_ramps(data["quantize"].get("palette_ramps", []))

static func read_json(path: String, what: String) -> Dictionary:
	## Read a JSON data file, and say so properly when it is not there.
	##
	## This used to be `assert(text != "")`, in four places, and that is the one
	## thing it must not be: Godot STRIPS assert() from a release export. So
	## every one of them held in the editor and in every check in this repo --
	## all of which run a debug build -- and vanished in the only build a
	## player ever sees. A missing look file then returned null from
	## JSON.parse_string, and the first `data["quantize"]` after it crashed on
	## a null index, in the engine, with no mention of the file that was
	## actually absent. An addon's data files are exactly what goes missing
	## when somebody installs it, so this is the failure most likely to be met
	## by the one person who cannot read the source to work out what happened.
	##
	## push_error survives the export, prints the path and the fix, and is
	## visible in the editor's Errors panel and in a shipped build's log.
	var text := FileAccess.get_file_as_string(path)
	if text == "":
		push_error("[pixel_forge] no %s at %s -- the file is missing or unreadable. %s"
			% [what, path, "Run ./check.sh sync, or let the addon's default be used by leaving the path empty."])
		return {}
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("[pixel_forge] the %s at %s is not valid JSON (line %d: %s)"
			% [what, path, _json_error_line(text), _json_error(text)])
		return {}
	return parsed

static func _json_error(text: String) -> String:
	var j := JSON.new()
	j.parse(text)
	return j.get_error_message()

static func _json_error_line(text: String) -> int:
	var j := JSON.new()
	j.parse(text)
	return j.get_error_line()

static func resolve(path: String) -> String:
	## The project's file if it has one, the addon's otherwise. Checked with
	## FileAccess rather than ResourceLoader because a .json in res:// is not a
	## Resource and ResourceLoader.exists() reports false for one that is there.
	return path if FileAccess.file_exists(path) else FALLBACK

func _build_ramps(defs: Array) -> void:
	ramp_count = defs.size()
	_ramp_index.clear()
	# Both cleared BEFORE the early return. _ramp_spans used to be cleared
	# after it, so a look with no ramps kept whatever spans were last built --
	# harmless today because this is only called from _init, and a trap for
	# whoever makes it callable twice.
	_ramp_spans.clear()
	if ramp_count == 0:
		return
	# One texel per ramp, start and count as plain bytes. Both fit easily: a
	# palette this snap is worth doing on has well under 256 entries, and if it
	# ever did not, the ramp id still has to survive an 8-bit channel on the
	# way through the normal buffer, so the palette would be the smaller
	# problem.
	var img := Image.create(ramp_count, 1, false, Image.FORMAT_RGBA8)
	for i in ramp_count:
		var d: Dictionary = defs[i]
		_ramp_index[String(d["name"])] = i
		_ramp_spans.append(Vector2i(int(d["start"]), int(d["count"])))
		img.set_pixel(i, 0, Color8(int(d["start"]), int(d["count"]), 0, 255))
	ramps = ImageTexture.create_from_image(img)

func ramp_id(name: String) -> int:
	## The ramp a material names, or -1 for "no ramp, snap across everything".
	return int(_ramp_index.get(name, -1))

func ramp_span(id: int) -> Vector2i:
	## (first palette entry, how many) for a ramp id.
	if id < 0 or id >= _ramp_spans.size():
		return Vector2i.ZERO
	return _ramp_spans[id]

func ramp_names() -> Array:
	return _ramp_index.keys()

func palette_entry(i: int) -> Color:
	## One palette entry, as a Color. For a PixelLight taking its colour from
	## the ramp it paints with, so a light cannot aim the frame at a colour the
	## palette does not contain.
	var hexes: Array = data["quantize"]["palette_colors"]
	if i < 0 or i >= hexes.size():
		return Color.MAGENTA
	return Color(String(hexes[i]))

static func ramp_names_on_disk() -> PackedStringArray:
	## The palette's ramp names without building a Look, for the editor
	## dropdown -- PixelLight needs them before there is a running stage.
	var parsed := read_json(resolve(PATH), "look")
	var out := PackedStringArray()
	var q = parsed.get("quantize", {})
	for r in q.get("palette_ramps", []):
		if r is Dictionary and r.has("name"):
			out.append(String(r["name"]))
	return out

static func _build_palette(hexes: Array) -> ImageTexture:
	## The palette as an Nx1 texture, built here rather than imported.
	## FORMAT_RGBA8 is not an sRGB format as far as the renderer is concerned,
	## so the bytes reach texelFetch exactly as written -- which is the whole
	## requirement. Import a PNG instead and Godot may tag it sRGB and convert
	## every entry on sample, moving the whole palette without saying so.
	var img := Image.create(hexes.size(), 1, false, Image.FORMAT_RGBA8)
	for i in hexes.size():
		img.set_pixel(i, 0, Color(String(hexes[i])))
	return ImageTexture.create_from_image(img)

static func _build_palette_oklab(hexes: Array) -> ImageTexture:
	## FORMAT_RGBF, not RGBA8: Oklab a and b are small signed numbers, and
	## squeezing them into a byte would move every entry enough to change which
	## one a pixel matches. A float texture costs 32 texels.
	var img := Image.create(hexes.size(), 1, false, Image.FORMAT_RGBF)
	for i in hexes.size():
		var lab := srgb_to_oklab(Color(String(hexes[i])))
		img.set_pixel(i, 0, Color(lab.x, lab.y, lab.z))
	return ImageTexture.create_from_image(img)

static func srgb_to_oklab(c: Color) -> Vector3:
	## Must stay identical to pf_srgb_to_oklab in oklab.gdshaderinc and to
	## srgb_to_oklab in tools/color.py. Three copies of one formula; the
	## oracle check is what keeps them honest.
	var lin := Vector3(_to_linear(c.r), _to_linear(c.g), _to_linear(c.b))
	var l := 0.4122214708 * lin.x + 0.5363325363 * lin.y + 0.0514459929 * lin.z
	var m := 0.2119034982 * lin.x + 0.6806995451 * lin.y + 0.1073969566 * lin.z
	var s := 0.0883024619 * lin.x + 0.2817188376 * lin.y + 0.6299787005 * lin.z
	var l_ := pow(maxf(l, 0.0), 1.0 / 3.0)
	var m_ := pow(maxf(m, 0.0), 1.0 / 3.0)
	var s_ := pow(maxf(s, 0.0), 1.0 / 3.0)
	return Vector3(
		0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_,
		1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_,
		0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_)

static func _to_linear(c: float) -> float:
	return c / 12.92 if c <= 0.04045 else pow((c + 0.055) / 1.055, 2.4)

func tile_px() -> int:
	return int(data["authoring"]["tile_px"])

func scale() -> float:
	return float(data["authoring"].get("scale", 1.0))

func pixels_per_unit() -> float:
	## Already scaled. Everything downstream -- the camera, the texel lock, the
	## position snap -- reads this one number, so changing the scale moves all
	## of them together or none of them.
	return float(data["authoring"]["pixels_per_unit"]) * scale()

func quantize() -> Dictionary:
	return data["quantize"]

func outline() -> Dictionary:
	return data["outline"]

func light() -> Dictionary:
	return data["light"]

static func color_of(hex: String) -> Color:
	return Color(hex)
