class_name PixelCamera
extends Camera3D
## An orthographic camera locked to the pixel grid.
##
## The snapping is the difference between a low-resolution render and a CRISP
## one. Godot will happily place this camera a third of a pixel to the left,
## and then every edge in the frame samples half of one texel and half of the
## next -- so the whole image crawls and shimmers as the camera moves, and no
## filter setting fixes it because nothing is wrong with the filter.
##
## Snapping to whole pixels costs the camera its smooth motion: it now moves in
## visible steps. That is the correct trade at this resolution and it is what
## every pixel art game does, but it is a trade, and it is the reason to keep
## `snap` switchable while judging a scene.

@export var snap: bool = true
@export var look_rig: String = "side_on"

var _ppu: float = 32.0
var _target := Vector3.ZERO

func configure(look: Look, rig: Dictionary, viewport_height: int) -> void:
	_ppu = look.pixels_per_unit()
	projection = PROJECTION_ORTHOGONAL
	# Godot's ortho `size` is the VERTICAL extent in world units, so this is
	# the one line that ties world scale to pixel scale: at 180px tall and 32
	# pixels per unit the frame is 5.625 units high, and one world unit is
	# exactly one 32px tile.
	size = float(viewport_height) / _ppu
	near = 0.05
	far = float(rig.get("depth_far", 64.0))
	rotation_degrees = Vector3(
		-float(rig["elevation_deg"]),
		float(rig["azimuth_deg"]),
		float(rig.get("roll_deg", 0.0)))

func aim_at(point: Vector3, distance: float) -> void:
	_target = point
	global_position = point - global_transform.basis.z * -distance
	_apply_snap()

func _apply_snap() -> void:
	if not snap:
		return
	# Snap ALONG THE CAMERA'S OWN AXES, not the world's. World-space snapping
	# is correct only for the side-on rig, where they happen to coincide; at
	# any other angle it quantizes the wrong directions and the shimmer stays.
	var step := 1.0 / _ppu
	var b := global_transform.basis
	var p := global_position
	var right := b.x.normalized()
	var up := b.y.normalized()
	var fwd := b.z.normalized()
	var along := Vector3(p.dot(right), p.dot(up), p.dot(fwd))
	along.x = round(along.x / step) * step
	along.y = round(along.y / step) * step
	global_position = right * along.x + up * along.y + fwd * along.z

func _process(_delta: float) -> void:
	_apply_snap()
