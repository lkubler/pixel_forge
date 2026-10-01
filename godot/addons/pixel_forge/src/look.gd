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

## The look this instance actually read, so a caller can say which one it got.
var source: String

func _init(path: String = "") -> void:
	source = path if path != "" else resolve(PATH)
	var text := FileAccess.get_file_as_string(source)
	assert(text != "", "no look at %s" % source)
	data = JSON.parse_string(text)
	palette = _build_palette(data["quantize"]["palette_colors"])
	palette_oklab = _build_palette_oklab(data["quantize"]["palette_colors"])
	palette_size = palette.get_width()

static func resolve(path: String) -> String:
	## The project's file if it has one, the addon's otherwise. Checked with
	## FileAccess rather than ResourceLoader because a .json in res:// is not a
	## Resource and ResourceLoader.exists() reports false for one that is there.
	return path if FileAccess.file_exists(path) else FALLBACK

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
