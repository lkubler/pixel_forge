class_name Look
extends RefCounted
## Reads look/look.json, the same file tools/ reads.
##
## Synced into res://look/ by `./check.sh sync`, never edited here. Two copies
## of a look that can drift apart is the failure this whole repo exists to
## stop, so the copy in this folder is generated and the source of truth is
## one directory up from the Godot project.

const PATH := "res://look/look.json"

var data: Dictionary
var palette: Texture2D
var palette_size: int

func _init() -> void:
	var text := FileAccess.get_file_as_string(PATH)
	assert(text != "", "no look at %s -- run ./check.sh sync" % PATH)
	data = JSON.parse_string(text)
	palette = _build_palette(data["quantize"]["palette_colors"])
	palette_size = palette.get_width()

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

func tile_px() -> int:
	return int(data["authoring"]["tile_px"])

func pixels_per_unit() -> float:
	return float(data["authoring"]["pixels_per_unit"])

func quantize() -> Dictionary:
	return data["quantize"]

func outline() -> Dictionary:
	return data["outline"]

func light() -> Dictionary:
	return data["light"]

static func color_of(hex: String) -> Color:
	return Color(hex)
