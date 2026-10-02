@tool
class_name PixelSpotLight
extends SpotLight3D
## A spot light that knows which ramp it paints with. PixelLight, with a cone.
##
## Worth having as its own node rather than a flag on PixelLight because a cone
## is a different art decision from a glow: a lantern, a shaft through a grate
## or a searchlight all draw a SHAPE on the surfaces they land on, and at this
## resolution that shape is read as geometry rather than as lighting. The ramp
## matters more here than on a point light for the same reason -- an edge where
## the cone stops is a hard boundary between two palette entries, and if both
## sides are entries of the surface's own ramp it reads as shading, while a
## named warm ramp makes it read as light.
##
## Everything else is PixelLight's, through PixelLightRamp.

## Which ramp this light may pull surfaces toward. Empty means none.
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
@export var color_from_ramp: bool = true

var _post: PixelPost

func attach(post: PixelPost, look: Look) -> void:
	_post = post
	PixelLightRamp.attach(self, post, look, ramp, color_from_ramp)

func _exit_tree() -> void:
	if _post and is_instance_valid(_post):
		_post.remove_open_ramp(ramp)
		_post = null

func _get_property_list() -> Array[Dictionary]:
	return [PixelLightRamp.ramp_property()]
