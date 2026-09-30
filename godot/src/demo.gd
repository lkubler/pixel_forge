extends Node3D
## A scene to judge the look against. Built in code, not in the editor, so
## that what a screenshot shows is reproducible from the repo rather than from
## somebody's unsaved .tscn.
##
##   godot --path godot -- --shot /tmp/a.png            the look, as shipped
##   godot --path godot -- --shot /tmp/b.png --raw      ...with the look off
##   godot --path godot -- --shot /tmp/c.png --no-outlines
##   godot --path godot -- --rig isometric              the same scene, turned

## The render resolution comes from the RIG, never from the viewport.
## get_viewport().size on the root window reports the WINDOW size (1280x720),
## not the size the 3D is actually rendered at under stretch mode "viewport".
## Believing it put the camera at four times the intended scale and shrank the
## outline pass's sample offsets to a quarter of a pixel, so no edge was ever
## found -- one wrong number, and two unrelated-looking bugs.
const RIG_DIR := "res://look/rigs/"

static func load_rig(name: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(RIG_DIR + name + ".json")
	assert(text != "", "no rig '%s' -- run ./check.sh sync" % name)
	return JSON.parse_string(text)

var look: Look
var cam: PixelCamera
var post: PixelPost

func _ready() -> void:
	var args := _args()
	look = Look.new()

	cam = PixelCamera.new()
	cam.snap = not args.has("no-snap")
	add_child(cam)
	var rig := load_rig(String(args.get("rig", "side_on")))
	var frame := Vector2i(int(rig["frame_px"][0]), int(rig["frame_px"][1]))
	# The rig decides the render resolution, so switching rigs really does
	# change what is rendered rather than just where the camera stands.
	# content_scale_size is the setting that means "render the 3D at this size
	# and scale the result up"; Window.size is the window and changes nothing
	# about the render.
	get_window().content_scale_size = frame
	cam.configure(look, rig, frame.y)
	cam.aim_at(Vector3(0, 1.6, 0), float(rig.get("distance", 12.0)))
	cam.current = true

	_build_lights()
	_build_scene()

	post = PixelPost.new()
	post.quantize_enabled = not args.has("raw")
	post.outlines_enabled = not args.has("no-outlines")
	post.debug_mode = int(args.get("debug", 0))
	add_child(post)
	post.setup(look, cam, frame)

	if args.has("diag"):
		print("[diag] window=%s  root viewport=%s  frame=%s  cam.size=%.3f  ppu=%.1f" % [
			DisplayServer.window_get_size(), get_viewport().size, frame, cam.size,
			look.pixels_per_unit()])
	if args.has("shot"):
		_shoot(args["shot"])

func _build_lights() -> void:
	var l: Dictionary = look.light()
	var key := DirectionalLight3D.new()
	key.light_color = Look.color_of(l["key"]["color"])
	key.light_energy = float(l["key"]["energy"]) * 0.5
	key.rotation_degrees = Vector3(
		-float(l["key"]["elevation_deg"]), float(l["key"]["azimuth_deg"]), 0.0)
	# The shadows are the point. They are also the thing a baked sprite could
	# never have: one light, moved at runtime, and every object in the scene
	# agrees about where the shade falls.
	key.shadow_enabled = true
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.shadow_bias = 0.02
	add_child(key)

	var fill := DirectionalLight3D.new()
	fill.light_color = Look.color_of(l["fill"]["color"])
	fill.light_energy = float(l["fill"]["energy"]) * 0.5
	fill.rotation_degrees = Vector3(
		-float(l["fill"]["elevation_deg"]), float(l["fill"]["azimuth_deg"]), 0.0)
	fill.shadow_enabled = false
	add_child(fill)

func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 1.0
	m.metallic = 0.0
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return m

func _put(mesh: Mesh, pos: Vector3, c: Color, outlined: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(c)
	mi.position = pos
	add_child(mi)
	PixelPost.set_outlined(mi, outlined)
	return mi

func _build_scene() -> void:
	# A side-on slice: ground, a stepped bank of earth behind it, and a few
	# things standing on it at different depths so the depth outline has
	# something to find.
	var ground := BoxMesh.new()
	ground.size = Vector3(20, 1, 8)
	_put(ground, Vector3(0, -0.5, 0), Color(0.36, 0.42, 0.28))

	var step := BoxMesh.new()
	step.size = Vector3(3, 1, 6)
	for i in 3:
		_put(step, Vector3(-6.0 + float(i) * 0.6, 0.5 + float(i), -1.5 - float(i) * 0.4),
			Color(0.45, 0.36, 0.26))

	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	_put(ball, Vector3(1.6, 1.0, 1.0), Color(0.62, 0.30, 0.26))

	var post_mesh := CylinderMesh.new()
	post_mesh.top_radius = 0.22
	post_mesh.bottom_radius = 0.22
	post_mesh.height = 3.0
	_put(post_mesh, Vector3(-1.2, 1.5, 1.6), Color(0.50, 0.40, 0.30))

	# Deliberately NOT outlined -- the thing the mask pass exists to prove.
	# A soft, distant background element that an outline would drag forward.
	var haze := BoxMesh.new()
	haze.size = Vector3(24, 10, 0.5)
	_put(haze, Vector3(0, 4.0, -5.0), Color(0.30, 0.36, 0.44), false)

	var torus := TorusMesh.new()
	torus.inner_radius = 0.35
	torus.outer_radius = 0.8
	_put(torus, Vector3(4.2, 1.2, 0.8), Color(0.72, 0.62, 0.34))

func _args() -> Dictionary:
	var out := {}
	var argv := OS.get_cmdline_user_args()
	var i := 0
	while i < argv.size():
		var a := String(argv[i]).lstrip("-")
		if i + 1 < argv.size() and not String(argv[i + 1]).begins_with("--"):
			out[a] = argv[i + 1]
			i += 2
		else:
			out[a] = true
			i += 1
	return out

func _shoot(path: String) -> void:
	# Several frames, not one. The mask SubViewport and the shadow atlas are
	# both a frame behind on the first draw, so a shot taken immediately
	# catches the scene without its own outlines and looks like a mask bug.
	for _i in 4:
		await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("[pixel_forge] %s  %dx%d" % [path, img.get_width(), img.get_height()])
	get_tree().quit()
