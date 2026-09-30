class_name PixelStage
extends Node
## The low-resolution stage: a SubViewport the 3D renders into, and the
## upscaled view of it that reaches the window.
##
## The root viewport cannot do this job. Under stretch mode "viewport" the
## engine owns the scaling, which means there is nowhere to apply a sub-pixel
## offset -- and a sub-pixel offset is the entire difference between a camera
## that steps and a camera that glides. Owning the blit is the point.
##
## The viewport is rendered one pixel larger than the frame on every side. That
## margin is what a sub-pixel shift slides into; without it, shifting the image
## drags an empty edge in behind it.

const PAD := 1

var frame: Vector2i
var zoom: int = 1
var subpixel: bool = true

var viewport: SubViewport
var world: Node3D
var camera: PixelCamera
var post: PixelPost
var display: TextureRect

func build(look: Look, rig: Dictionary, window: Vector2i) -> void:
	frame = Vector2i(int(rig["frame_px"][0]), int(rig["frame_px"][1]))

	viewport = SubViewport.new()
	viewport.size = frame + Vector2i(PAD * 2, PAD * 2)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.use_taa = false
	viewport.positional_shadow_atlas_size = 1024
	add_child(viewport)

	world = Node3D.new()
	viewport.add_child(world)

	camera = PixelCamera.new()
	world.add_child(camera)
	camera.configure(look, rig, viewport.size.y)
	camera.current = true

	# Whole multiples only. A 320-wide frame on a 1280-wide window is 4x and
	# correct; 4.27x would make every pixel an uneven smear of its neighbours,
	# which is the one thing the entire pipeline exists to prevent.
	zoom = maxi(1, mini(window.x / frame.x, window.y / frame.y))

	display = TextureRect.new()
	display.texture = viewport.get_texture()
	display.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	display.stretch_mode = TextureRect.STRETCH_SCALE
	display.size = Vector2(viewport.size) * float(zoom)
	add_child(display)
	_place(window)

func attach_post(look: Look) -> void:
	post = PixelPost.new()
	world.add_child(post)
	post.setup(look, camera, viewport.size)

func _place(window: Vector2i) -> void:
	# The FRAME is what gets centred, not the padded viewport, so the margin
	# hangs off the edges of the window where nobody sees it.
	var base := (Vector2(window) - Vector2(frame) * float(zoom)) * 0.5
	var shift := Vector2.ZERO
	if subpixel:
		# The render was taken from the SNAPPED camera; the real camera is
		# `remainder` pixels away from it. Sliding the finished image by that
		# much puts the picture where the camera actually is -- and because the
		# image is being magnified anyway, a fraction of a low-res pixel is a
		# whole number of output pixels, so nothing is resampled.
		#
		# x: a camera further right shows its content further left.
		# y: screen y runs down, world y runs up, so this one does not flip.
		shift = Vector2(-camera.remainder.x, camera.remainder.y) * float(zoom)
		shift = shift.round()
	display.position = base - Vector2(PAD, PAD) * float(zoom) + shift

func _process(_delta: float) -> void:
	_place(get_window().size)

func shot() -> Image:
	## The frame as rendered, margin cropped off -- what the game actually
	## shows, at authoring resolution, not a picture of an upscaled window.
	var img := viewport.get_texture().get_image()
	img = img.get_region(Rect2i(PAD, PAD, frame.x, frame.y))
	return img
