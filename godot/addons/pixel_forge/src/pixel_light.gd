@tool
class_name PixelLight
extends OmniLight3D
## A point light that knows which ramp it paints with.
##
## An ordinary OmniLight3D already works here -- the post pass quantizes
## whatever the renderer hands it, so any light reaches the frame and stays
## on-palette with no help. What it cannot do is change a COLOUR, and that is
## what this adds. The reasoning and the measurement are in PixelLightRamp.
##
## A light with no ramp is a plain OmniLight3D and costs the post pass nothing,
## which is the right choice for a light meant only to brighten.

## Which ramp this light may pull surfaces toward. Empty means none.
##
## Every open ramp is searched on every ramped pixel and the post pass takes
## four of them including the look's sky ramp, so this is a palette decision
## rather than a per-light one: give every torch in a level the same warm ramp
## and they cost one search between them.
@export var ramp: String = "":
	set(value):
		if ramp == value:
			return
		var was := ramp
		ramp = value
		if _post:
			_post.remove_open_ramp(was)
			_post.add_open_ramp(ramp)

## Take this light's colour from the brightest entry of its ramp. On by default,
## and it is the point rather than a convenience -- see PixelLightRamp.
@export var color_from_ramp: bool = true

var _post: PixelPost

func attach(post: PixelPost, look: Look) -> void:
	## Called by PixelStage once it has a look and a post pass. Not done in
	## _ready, for the reason PixelMesh is not either: a child is ready before
	## its parent, so when this light wakes up there is no stage to ask.
	_post = post
	PixelLightRamp.attach(self, post, look, ramp, color_from_ramp)

func _exit_tree() -> void:
	# A torch that has been destroyed must stop costing a palette search on
	# every pixel of every frame.
	if _post and is_instance_valid(_post):
		_post.remove_open_ramp(ramp)
		_post = null

func _get_property_list() -> Array[Dictionary]:
	return [PixelLightRamp.ramp_property()]
