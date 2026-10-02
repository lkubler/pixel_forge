@tool
class_name PixelLight
extends OmniLight3D
## A point light that knows which ramp it paints with.
##
## An ordinary OmniLight3D already works in this pipeline -- the post pass
## quantizes whatever the renderer hands it, so a light reaches the frame and
## stays on-palette with no help. What it cannot do is change a COLOUR.
##
## A surface snaps within the run of palette entries its material named, so a
## warm torch on green grass makes brighter green and nothing else. Measured on
## the demo scene with a #ff9030 point light: it added 7144 pixels to the
## foliage ramp and took 183 away from the warm accent ramp. The same light with
## the ramp rule switched off reached accent and wood unprompted, which says the
## lit colour was warm enough all along -- it had nowhere legal to land.
##
## So a light names a ramp, and that ramp joins the set the post pass always
## searches. The lighting decides per pixel which surfaces are near enough to
## land there; no light needs to know about any other, and two overlapping
## lights of different colours simply both compete. It is the sky ramp's
## mechanism, which exists for the same reason one step further out: haze also
## needed somewhere legal to go.
##
## A light with no ramp is a plain OmniLight3D and costs the post pass nothing.
## That is the right choice for a light meant only to brighten -- a shaft of the
## same sun the key light already represents, say.

## Which ramp this light may pull surfaces toward. Empty means none: the light
## brightens within each surface's own ramp, as any light did before.
##
## Every open ramp is searched on every ramped pixel, and the post pass takes
## four of them including the look's sky ramp. So this is a palette decision
## rather than a per-light one -- give every torch in a level the same warm
## ramp and they cost one search between them.
@export var ramp: String = "":
	set(value):
		if ramp == value:
			return
		var was := ramp
		ramp = value
		if _post:
			_post.remove_open_ramp(was)
			_post.add_open_ramp(ramp)

## Take this light's colour from the brightest entry of its ramp.
##
## On by default, and it is the point rather than a convenience: a light whose
## colour is a palette entry of the ramp it paints with cannot pull a surface
## anywhere the art direction has not already been. Pick a colour by hand and
## the light can aim the frame at a colour the palette does not contain, which
## is the failure `./check.sh pairing` exists to catch -- grove's sky once
## rendered in lake and rock colours for exactly that reason.
@export var color_from_ramp: bool = true

var _post: PixelPost

func attach(post: PixelPost, look: Look) -> void:
	## Called by PixelStage once it has a look and a post pass.
	##
	## Not done in _ready, for the reason PixelMesh is not either: a child is
	## ready before its parent, so at the moment this light wakes up there is no
	## stage yet, and nothing to ask which ramps exist.
	_post = post
	if ramp == "":
		return
	var id := look.ramp_id(ramp)
	if id < 0:
		push_warning("[pixel_forge] PixelLight '%s': no ramp '%s' in the palette (%s)"
			% [name, ramp, ", ".join(look.ramp_names())])
		return
	if color_from_ramp:
		var span := look.ramp_span(id)
		# The LAST entry of the ramp, which is its brightest: tools/ramp.py
		# generates every ramp dark to light, and the shader relies on that
		# ordering too -- an outline is `idx - 1` and a lit rim is `idx + 1`.
		light_color = look.palette_entry(span.x + span.y - 1)
	post.add_open_ramp(ramp)

func _exit_tree() -> void:
	# A torch that has been destroyed must stop costing a palette search on
	# every pixel of every frame.
	if _post and is_instance_valid(_post):
		_post.remove_open_ramp(ramp)
		_post = null

func _get_property_list() -> Array[Dictionary]:
	# A dropdown of the ramps the palette actually has, for the same reason
	# PixelMesh lists materials: the names come from a JSON file that changes
	# without this script changing, so @export_enum cannot know them.
	var names := Look.ramp_names_on_disk()
	return [{
		"name": "ramp",
		"type": TYPE_STRING,
		"usage": PROPERTY_USAGE_DEFAULT,
		"hint": PROPERTY_HINT_ENUM_SUGGESTION,
		"hint_string": ",".join(names),
	}]
