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

## How far the real camera is from the snapped one, in PIXELS, each component
## in -0.5..0.5. PixelStage slides the finished image by this much, which is
## what gets smooth motion back without giving up the pixel grid.
var remainder := Vector2.ZERO

var _ppu: float = 32.0
var _target := Vector3.ZERO
var _unsnapped := Vector3.ZERO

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
	_unsnapped = point - global_transform.basis.z * -distance
	global_position = _unsnapped
	_apply_snap()

func _apply_snap() -> void:
	if not snap:
		remainder = Vector2.ZERO
		return
	# Snap ALONG THE CAMERA'S OWN AXES, not the world's. World-space snapping
	# is correct only for the side-on rig, where they happen to coincide; at
	# any other angle it quantizes the wrong directions and the shimmer stays.
	var step := 1.0 / _ppu
	var b := global_transform.basis
	var p := _unsnapped
	var right := b.x.normalized()
	var up := b.y.normalized()
	var fwd := b.z.normalized()
	var along := Vector3(p.dot(right), p.dot(up), p.dot(fwd))
	var px := along.x / step
	var py := along.y / step
	# The fraction thrown away by the snap, kept rather than discarded. This is
	# the whole trick: snapping alone buys crispness and pays for it in visibly
	# stepping motion, and the step is only invisible if somebody puts the
	# fraction back at the other end.
	remainder = Vector2(px - round(px), py - round(py))
	along.x = round(px) * step
	along.y = round(py) * step
	global_position = right * along.x + up * along.y + fwd * along.z

func pan(delta: Vector3) -> void:
	## Move in the camera's own plane. _target keeps the UNSNAPPED position,
	## because accumulating movement onto a snapped position rounds every
	## frame and the camera slowly drifts off whatever it was following.
	var b := global_transform.basis
	_unsnapped += b.x.normalized() * delta.x + b.y.normalized() * delta.y
	global_position = _unsnapped
	_apply_snap()

func _process(_delta: float) -> void:
	_apply_snap()
