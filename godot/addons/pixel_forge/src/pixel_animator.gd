class_name PixelAnimator
extends Node
## Drives an AnimationPlayer from the stepped clock instead of from delta.
##
## This is the temporal half of the look applied to a character. An
## AnimationPlayer left to itself advances every frame, so a walk cycle is
## resampled 60 times a second and the result is smooth -- and smooth motion
## reads as three-dimensional no matter how perfect each individual frame is.
## That is the whole reason PixelClock exists, and a character is the first
## thing in this pipeline with an animation to put on it.
##
## The player is NOT left playing. It is seeked to the clock's time every
## frame, which means the pose is constant for the whole of a step and jumps at
## the step boundary. Letting it play at speed_scale 1 and merely reading the
## time would give a pose that moved continuously underneath the stepped
## positions, which is the worst of both: the character would slide while the
## scene around it stepped.

## The AnimationPlayer to drive. Left empty, the first one found under this
## node's parent is used, which is where glTF puts it.
@export var player_path: NodePath
## Which animation. Left empty, the first one in the list.
@export var animation: String = ""
## Playback rate relative to the clock. 1.0 plays the cycle once per second of
## stepped time.
@export var speed: float = 1.0
## Restart from the beginning each loop rather than running on. Off, the
## animation is sampled modulo its own length, which is what a walk wants.
@export var looping: bool = true

var player: AnimationPlayer
var _length: float = 0.0

func _ready() -> void:
	player = get_node_or_null(player_path) as AnimationPlayer
	if player == null:
		player = _find_player(get_parent())
	if player == null:
		push_warning("PixelAnimator: no AnimationPlayer found; nothing to drive")
		return
	if animation == "":
		var list := player.get_animation_list()
		if list.is_empty():
			push_warning("PixelAnimator: the AnimationPlayer has no animations")
			return
		animation = list[0]
	var anim := player.get_animation(animation)
	_length = anim.length if anim else 0.0
	# Started and then frozen. The player has to be playing for seek() to pose
	# the skeleton, and it must not advance on its own or it would fight the
	# clock -- so it plays at a speed of exactly nothing.
	player.play(animation)
	player.speed_scale = 0.0

static func _find_player(node: Node) -> AnimationPlayer:
	if node == null:
		return null
	for child in node.get_children():
		if child is AnimationPlayer:
			return child
		var found := _find_player(child)
		if found:
			return found
	return null

func _process(_delta: float) -> void:
	if player == null or _length <= 0.0:
		return
	var t := PixelClock.now() * speed
	if looping:
		t = fmod(t, _length)
	else:
		t = minf(t, _length)
	# update=true, so the skeleton is posed now rather than on the player's
	# next advance -- which never comes, because the speed is zero.
	player.seek(t, true)
