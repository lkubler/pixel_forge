class_name PixelClock
extends Node
## The clock everything that moves should read instead of delta.
##
## Pixel art animates at 8-12 frames a second, not 60. A thing that slides
## smoothly looks wrong even when every individual frame is flawless pixel art,
## because the eye reads the SMOOTHNESS as three-dimensional -- the frames are
## right and the motion gives the game away. Stepping time is what makes motion
## read as drawn rather than simulated, and it is the temporal half of the same
## idea as the pixel grid.
##
## Note what deliberately does NOT read this clock: the camera. A scrolling
## viewport wants to be smooth, and PixelStage already keeps it smooth by
## sliding the finished blit by the sub-pixel remainder. Hand-drawn games have
## always done both at once -- stepped characters against a smoothly scrolling
## background -- and running the camera on this clock would throw that away
## while making the whole screen judder.

static var instance: PixelClock

var fps: float = 12.0
var enabled: bool = true

## The stepped time. Constant for the whole of a step, which is the point.
var time: float = 0.0
## Which step we are on. Changes exactly `fps` times a second.
var index: int = -1
## Real elapsed time, for the few things that genuinely need it.
var raw: float = 0.0

signal ticked(step: int)

func _init() -> void:
	instance = self

func configure(look: Look) -> void:
	var a: Dictionary = look.data.get("animation", {})
	fps = maxf(1.0, float(a.get("fps", 12.0)))
	enabled = bool(a.get("enabled", true))

func _process(delta: float) -> void:
	raw += delta
	if not enabled:
		time = raw
		index = int(raw * fps)
		return
	var i := int(floor(raw * fps))
	if i != index:
		index = i
		time = float(i) / fps
		ticked.emit(i)

## Advance by hand, for the screenshot and measurement tools. They do not run
## at wall-clock speed and must not depend on how long a render happened to
## take -- a test whose result changes with machine speed measures the machine.
func advance(seconds: float) -> void:
	raw += seconds
	if not enabled:
		time = raw
		return
	var i := int(floor(raw * fps))
	if i != index:
		index = i
		time = float(i) / fps
		ticked.emit(i)

static func now() -> float:
	return instance.time if instance else 0.0

static func step() -> int:
	return instance.index if instance else 0

static func snap_position(pos: Vector3, ppu: float) -> Vector3:
	## The spatial half. An object sitting a third of a pixel off the grid has
	## its silhouette resolved differently from one frame to the next, so its
	## edges crawl even while it is standing still -- and a stepped clock makes
	## that worse, not better, because the crawl now happens in visible jumps.
	##
	## Under the side-on rig world X and Y are screen X and Y, so this lands
	## an object on whole pixels exactly. Under a rotated rig it is an
	## approximation: the right answer there is to snap along the camera's axes
	## the way PixelCamera does, which needs the camera and is not worth the
	## coupling until a rotated rig actually shows the problem.
	var s := 1.0 / ppu
	return Vector3(round(pos.x / s) * s, round(pos.y / s) * s, round(pos.z / s) * s)
