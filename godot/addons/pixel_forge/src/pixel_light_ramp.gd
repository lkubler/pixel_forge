class_name PixelLightRamp
extends RefCounted
## The ramp half of a pixel_forge light, shared by PixelLight and
## PixelSpotLight.
##
## A separate file because GDScript has single inheritance and the two light
## nodes have to extend OmniLight3D and SpotLight3D respectively -- so the one
## thing they genuinely share cannot live in a common base. Two static
## functions beat thirty duplicated lines that would drift.
##
## Why a light names a ramp at all: a surface snaps within the run of palette
## entries its material declared, so a coloured light can only change a
## surface's LIGHTNESS. Measured on the demo with a #ff9030 point light, it
## added 7144 pixels to the foliage ramp and took 183 away from the warm accent
## ramp -- green grass became brighter green and nothing warmed. The named ramp
## joins the set the post pass always searches, and the lit colour then decides
## per pixel. See the open_ramps note in pixel_post_core.gdshaderinc.

static func attach(light: Light3D, post: PixelPost, look: Look,
		ramp: String, color_from_ramp: bool) -> void:
	## Register a light's ramp with the post pass, and optionally take the
	## light's colour from it.
	if ramp == "":
		return
	var id := look.ramp_id(ramp)
	if id < 0:
		push_warning("[pixel_forge] %s '%s': no ramp '%s' in the palette (%s)"
			% [light.get_class(), light.name, ramp, ", ".join(look.ramp_names())])
		return
	if color_from_ramp:
		var span := look.ramp_span(id)
		# The LAST entry of a ramp is its brightest: tools/ramp.py generates
		# every ramp dark to light, and the post pass relies on that ordering
		# too -- an outline is `idx - 1` and a highlight is `idx + 1`.
		light.light_color = look.palette_entry(span.x + span.y - 1)
	post.add_open_ramp(ramp)

static func ramp_property() -> Dictionary:
	## The editor dropdown of ramps the palette actually has. Built here rather
	## than with @export_enum because the names come from a JSON file that
	## changes without any script changing.
	return {
		"name": "ramp",
		"type": TYPE_STRING,
		"usage": PROPERTY_USAGE_DEFAULT,
		"hint": PROPERTY_HINT_ENUM_SUGGESTION,
		"hint_string": ",".join(Look.ramp_names_on_disk()),
	}
