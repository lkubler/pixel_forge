extends Node
## A scene to judge the look against, and the harness that measures it.
##
##   ./check.sh run                    play it, and look at it
##   ./check.sh shot /tmp/a.png        one frame, checked against the look
##   ./check.sh rigs                   all three rigs, ONE window, a contact sheet
##   ./check.sh bench                  what the look costs, pass by pass
##   ./check.sh motion                 does sub-pixel offset actually do anything
##
## Held open by `run`, where the keys are:
##   1-6 debug views   R rig   O outlines   Q quantize   S snap   P sub-pixel
##   arrows pan        Esc quit

const RIG_DIR := "res://look/rigs/"
const RIG_ORDER := ["side_on", "three_quarter", "isometric"]
const DEBUG_NAMES := ["look", "edges", "depth", "normals", "mask", "lit", "ramps"]

var look: Look
var mats: Materials
var clock: PixelClock
var stage: PixelStage
var args: Dictionary
var _rig_index := 0
var _movers: Array = []
var _hud: Label
## The framing actually in use, so the live keys have something to nudge and
## the HUD has something to report. Resolved in _build, because it may come
## from the rig file, the scene file or the command line.
var _elevation: float = 0.0
var _target := Vector3.ZERO

func _ready() -> void:
	args = _args()
	look = Look.new()
	mats = Materials.new(look)
	clock = PixelClock.new()
	clock.configure(look)
	if args.has("no-steps"):
		clock.enabled = false
	add_child(clock)
	_rig_index = maxi(0, RIG_ORDER.find(String(args.get("rig", "side_on"))))
	_build(RIG_ORDER[_rig_index])

	if args.has("shot"):
		await _shoot(String(args["shot"]))
		get_tree().quit()
	elif args.has("rigs"):
		await _all_rigs(String(args.get("rigs", "/tmp/pf")))
		get_tree().quit()
	elif args.has("horizon"):
		await _horizon(String(args.get("horizon", "/tmp/pf_horizon")))
		get_tree().quit()
	elif args.has("bench"):
		await _bench()
		get_tree().quit()
	elif args.has("motion"):
		await _motion()
		get_tree().quit()
	elif args.has("anim"):
		await _anim()
		get_tree().quit()
	else:
		_build_hud()

static func load_rig(name: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(RIG_DIR + name + ".json")
	assert(text != "", "no rig '%s' -- run ./check.sh sync" % name)
	return JSON.parse_string(text)

func _build(rig_name: String) -> void:
	if stage:
		# Out of the tree first, then freed. queue_free() alone leaves the node
		# rendering for another frame, so switching rigs briefly draws both
		# stages at once and the new one appears to flicker.
		remove_child(stage)
		stage.queue_free()
	# A showcase scene names its own rig and its own camera framing, so the
	# rig argument is only consulted when there is no scene.
	if args.has("scene"):
		var sc_def := _scene_def(String(args["scene"]))
		rig_name = String(sc_def.get("rig", rig_name))
	var rig := load_rig(rig_name)
	# Framing overrides, for `./check.sh horizon`. With an orthographic camera
	# how much sky is in shot is geometry rather than taste -- the angle and the
	# target have to move together -- so they are worth being able to sweep
	# without editing two data files per attempt.
	if args.has("elevation"):
		rig["elevation_deg"] = float(args["elevation"])
	if args.has("res"):
		var wh := String(args["res"]).split("x")
		rig["frame_px"] = [int(wh[0]), int(wh[1])]

	# The scale multiplies the frame as well as the pixel density, so the
	# camera keeps framing the same amount of world and only the number of
	# pixels describing it changes. Scale one without the other and you have
	# zoomed or widened the shot instead of changing how pixely it is.
	if args.has("scale"):
		look.data["authoring"]["scale"] = float(args["scale"])
	stage = PixelStage.new()
	# This harness overrides the rig, the resolution and the scale from the
	# command line, so it has to get between construction and build -- which is
	# the one case the drop-in path cannot serve. PixelStage.build applies the
	# look's scale to the frame itself; doing it here as well scaled it twice.
	stage.autobuild_enabled = false
	stage.mats = mats
	stage.subpixel = not args.has("no-subpixel")
	add_child(stage)
	stage.build(look, rig, get_window().size)
	stage.camera.snap = not args.has("no-snap")
	var target := Vector3(0, 1.6, 0)
	if args.has("scene"):
		var t: Array = _scene_def(String(args["scene"])).get("target", [0, 0, 0])
		target = Vector3(float(t[0]), float(t[1]), float(t[2]))
	if args.has("target-y"):
		target.y = float(args["target-y"])
	_elevation = float(rig["elevation_deg"])
	_target = target
	stage.camera.aim_at(target, float(rig.get("distance", 12.0)))

	stage.build_lights(look)
	if args.has("asset"):
		# Drop an arbitrary glTF in and let the library resolve it. This is the
		# path art from anywhere takes: no naming convention required, the
		# material names on its surfaces are read, and anything unrecognised
		# falls back to the nearest library material by colour.
		var packed: PackedScene = load(String(args["asset"]))
		assert(packed != null, "no asset at %s" % args["asset"])
		var inst := packed.instantiate()
		stage.level.add_child(inst)
		var stats: Dictionary = mats.apply_to(inst)
		print("[asset] %s: %d surfaces -- %d by material name, %d by object name, %d by colour%s"
			% [args["asset"], stats["surfaces"], stats["by_name"], stats["by_hint"],
			   stats["by_colour"],
			   "" if stats["unknown"].is_empty() else "  UNRESOLVED: " + str(stats["unknown"].keys())])
	elif args.has("load-level"):
		var loaded := PixelLevel.load_level(String(args["load-level"]), stage.world)
		assert(loaded != null, "no level at %s" % args["load-level"])
		stage.level.queue_free()
		stage.level = loaded
		stage.apply_materials(loaded)
		_materialise_by_name(loaded, "loaded level")
		print("[level] loaded %s (%d objects)"
			% [args["load-level"], loaded.get_child_count()])
	elif args.has("scene"):
		_load_showcase(String(args["scene"]))
	else:
		_build_scene()

	# Level round-trip, which is what proves PixelLevel actually works: the
	# scene can be written out as an ordinary .tscn and read back, and the
	# frame has to come out the same either way.
	if args.has("save-level"):
		PixelLevel.save(stage.level, String(args["save-level"]))
		print("[level] saved %s (%d objects)"
			% [args["save-level"], stage.level.get_child_count()])

	if not args.has("no-post"):
		stage.attach_post(look)
	mats.set_frame(stage.frame)
	if stage.post:
		stage.post.quantize_enabled = not args.has("raw")
		stage.post.outlines_enabled = not args.has("no-outlines")
		stage.post.debug_mode = int(args.get("debug", 0))
		stage.post.normals_source = int(args.get("normals", 0))
		if args.has("screen-linear"):
			stage.post.screen_linear = String(args["screen-linear"]) == "1"
		if args.has("albedo-linear"):
			stage.post.albedo_linear = String(args["albedo-linear"]) == "1"
		stage.post.atmosphere_enabled = not args.has("no-atmosphere")
		stage.post.ramps_enabled = not args.has("no-ramps")
		stage.post.push_uniforms()
	if args.has("no-textures"):
		mats.textures_enabled(false)

func _put(mesh: Mesh, pos: Vector3, material: String, outlined: bool = true) -> MeshInstance3D:
	return stage.put(mesh, pos, material, outlined)

static func _scene_def(name: String) -> Dictionary:
	var text := FileAccess.get_file_as_string("res://look/scenes.json")
	assert(text != "", "no scenes.json -- run ./check.sh sync")
	var all: Dictionary = JSON.parse_string(text)["scenes"]
	assert(all.has(name), "no showcase scene '%s'" % name)
	return all[name]

func _load_showcase(name: String) -> void:
	## Geometry from Blender, materials from the look.
	##
	## The glTF carries no materials at all -- only names. Every object is
	## called `thing__material` and the part after the double underscore is
	## looked up in the library, so one exported mesh takes whatever the
	## current palette says it should be. That is the whole asset contract: no
	## UVs to unwrap, no textures to import, nothing to re-export when the art
	## direction changes.
	var packed: PackedScene = load(String(_scene_def(name)["asset"]))
	assert(packed != null, "could not load the asset for '%s'" % name)
	var root := packed.instantiate()
	# Into the LEVEL, not straight into world -- world also holds the camera,
	# the lights and the post quad, and a level file wants none of them.
	stage.level.add_child(root)
	_materialise_by_name(root, name)

func _materialise_by_name(root: Node, label: String) -> void:
	## Assign materials from the NAMES the geometry carries.
	##
	## Called on load as well as on build, because a level file does not store
	## materials and should not: the glTF carries `thing__material` and the
	## look decides what that means, so the same level under a different
	## palette is a different-looking level with no re-export. Baking the
	## materials into the .tscn would freeze that, and it does not even work --
	## a material_override set on a node INSIDE an instanced sub-scene is not
	## serialised unless that node has an owner, and giving it one would stop
	## the sub-scene being an instance.
	var assigned := 0
	var unknown := {}
	for node in _all_meshes(root):
		# Godot appends .001 and friends when names collide on import, and
		# Blender appends .001 of its own, so strip anything after a dot before
		# looking the material up.
		var parts := String(node.name).split("__")
		if parts.size() < 2:
			continue
		var mat_name := parts[1].get_slice(".", 0)
		if not mats.names().has(mat_name):
			unknown[mat_name] = true
			continue
		node.material_override = mats.get_material(mat_name)
		PixelPost.set_outlined(node, true)
		assigned += 1
	# A glTF with a skeleton brings its own AnimationPlayer. Left alone it
	# advances on delta and the character walks smoothly through a world that
	# is stepping at 12fps -- so it gets driven by the clock instead.
	var animator := PixelAnimator._find_player(root)
	if animator:
		# Parented under the glTF root, which is where PixelAnimator looks when
		# it is given no path -- so it finds this player itself on _ready and
		# there is nothing to wire up by hand.
		root.add_child(PixelAnimator.new())
		print("[scene] %s: animated, %d animation(s)"
			% [name, animator.get_animation_list().size()])
	print("[scene] %s: %d meshes materialised%s" % [label, assigned,
		"" if unknown.is_empty() else "  UNKNOWN MATERIALS: " + str(unknown.keys())])

func _all_meshes(node: Node, out: Array = []) -> Array:
	if node is MeshInstance3D:
		out.append(node)
	for child in node.get_children():
		_all_meshes(child, out)
	return out

func _animate() -> void:
	## A pure function of the clock, deliberately. Accumulating movement onto a
	## transform each frame would drift, and could not be re-run by the test
	## tool at a controlled rate -- a measurement whose answer depends on how
	## fast the machine happened to render is a measurement of the machine.
	var t := PixelClock.now()
	mats.set_time(t)
	var ppu := look.pixels_per_unit()
	var snap: bool = look.data.get("animation", {}).get("snap_positions", true)
	for m in _movers:
		var node: Node3D = m[0]
		var home: Vector3 = m[1]
		var p := home
		match m[2]:
			"bob":
				p = home + Vector3(0, sin(t * 2.2) * 0.55, 0)
			"orbit":
				p = home + Vector3(cos(t * 1.6) * 1.3, sin(t * 1.6) * 0.45, 0)
		node.position = PixelClock.snap_position(p, ppu) if snap else p

func _build_scene() -> void:
	_movers.clear()
	# Every surface here is a primitive plus a material NAME. No UVs, no
	# textures, no per-object setup -- which is the point being demonstrated
	# as much as the look is.
	# Two banks with a pond between them. The pond floor is cut in two depths
	# so the shallow-to-deep ramp has something to ramp ACROSS -- flat water
	# over a flat floor is one colour, and proves nothing.
	var left := BoxMesh.new()
	left.size = Vector3(9, 1, 8)
	_put(left, Vector3(-5.5, -0.5, 0), "grass")

	var right := BoxMesh.new()
	right.size = Vector3(7, 1, 8)
	_put(right, Vector3(6.5, -0.5, 0), "grass")

	# A SIGN, which is the one thing in this scene that is drawn rather than
	# projected. Everything else gets its surface from world-space procedural
	# patterns and has no UVs at all; a motif has to be authored, so the `sign`
	# material samples look/textures/sign.png at the quad's own UVs. A QuadMesh
	# one unit across maps 0..1 over 32 texels at 32 pixels per unit, which is
	# the same one-texel-per-pixel lock everything else gets for free.
	var sign_quad := QuadMesh.new()
	sign_quad.size = Vector2(1.0, 1.0)
	var sign := _put(sign_quad, Vector3(4.6, 1.1, 2.6), "sign")
	sign.rotation_degrees = Vector3(0, -22, 0)
	var post := BoxMesh.new()
	post.size = Vector3(0.12, 1.2, 0.12)
	_put(post, Vector3(4.6, 0.0, 2.6), "wood")

	# The pond floor RISES to meet the water at both edges. Without that there
	# is no shore, only a wall -- and foam is defined as "almost no water
	# left", so a pond with vertical sides has nowhere to put any. The first
	# version of this scene had a flat bed between two walls and the foam was
	# working perfectly and had nothing to appear on.
	var margin_l := BoxMesh.new()
	margin_l.size = Vector3(0.7, 1, 8)
	_put(margin_l, Vector3(-0.65, -0.68, 0), "earth")

	var shelf := BoxMesh.new()
	shelf.size = Vector3(1.0, 1, 8)
	_put(shelf, Vector3(0.1, -1.0, 0), "earth")

	var bed := BoxMesh.new()
	bed.size = Vector3(1.6, 1, 8)
	_put(bed, Vector3(1.6, -1.5, 0), "earth")

	var margin_r := BoxMesh.new()
	margin_r.size = Vector3(0.7, 1, 8)
	_put(margin_r, Vector3(2.75, -0.70, 0), "earth")

	var under := BoxMesh.new()
	under.size = Vector3(20, 2, 8)
	_put(under, Vector3(0, -2.6, 0), "earth")

	# A VOLUME, not a sheet. The top face is the waterline a tilted rig looks
	# down on; the front face is the cross-section the side-on rig cuts
	# through. One mesh, one material, both views -- which is what the
	# triplanar projection was for.
	var pond := BoxMesh.new()
	pond.size = Vector3(4.0, 1.2, 8)
	if not args.has("no-water"):
		_put(pond, Vector3(1.0, -0.7, 0), "water")

	var step := BoxMesh.new()
	step.size = Vector3(3, 1, 6)
	for i in 3:
		_put(step, Vector3(-6.0 + float(i) * 0.6, 0.5 + float(i), -1.5 - float(i) * 0.4),
			"brick")

	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	_movers.append([_put(ball, Vector3(1.6, 1.0, 1.0), "clay"),
		Vector3(1.6, 1.0, 1.0), "bob"])

	var post_mesh := CylinderMesh.new()
	post_mesh.top_radius = 0.22
	post_mesh.bottom_radius = 0.22
	post_mesh.height = 3.0
	_put(post_mesh, Vector3(-1.2, 1.5, 1.6), "wood")

	var crate := BoxMesh.new()
	crate.size = Vector3(1.2, 1.2, 1.2)
	_put(crate, Vector3(3.4, 0.6, 1.4), "plates")

	var roof := BoxMesh.new()
	roof.size = Vector3(5, 0.5, 5)
	_put(roof, Vector3(-5.0, 4.0, -1.0), "thatch")

	# Deliberately NOT outlined -- what the mask pass exists to prove.
	var haze := BoxMesh.new()
	haze.size = Vector3(24, 10, 0.5)
	_put(haze, Vector3(0, 4.0, -5.0), "flat", false)

	var torus := TorusMesh.new()
	torus.inner_radius = 0.35
	torus.outer_radius = 0.8
	_movers.append([_put(torus, Vector3(4.2, 1.2, 0.8), "stone"),
		Vector3(4.2, 1.2, 0.8), "orbit"])

# --- the window that stays open -------------------------------------------

func _build_hud() -> void:
	_hud = Label.new()
	_hud.position = Vector2(8, 6)
	_hud.add_theme_color_override("font_color", Color(1, 1, 1))
	_hud.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_hud.add_theme_constant_override("outline_size", 6)
	add_child(_hud)
	_refresh_hud()

func _refresh_hud() -> void:
	if not _hud:
		return
	var where: String = ("scene %s" % args["scene"]) if args.has("scene") else RIG_ORDER[_rig_index]
	_hud.text = "%s  %dx%d  x%d   elevation %.1f  target y %.2f\nview %s   outlines %s   quantize %s   snap %s   subpixel %s   steps %s\n1-7 view  R rig  O outlines  Q quantize  S snap  P subpixel  T steps  [ ] elevation  - = target  arrows pan  Esc quit" % [
		where, stage.frame.x, stage.frame.y, stage.zoom, _elevation, _target.y,
		DEBUG_NAMES[stage.post.debug_mode],
		"on" if stage.post.outlines_enabled else "off",
		"on" if stage.post.quantize_enabled else "off",
		"on" if stage.camera.snap else "off",
		"on" if stage.subpixel else "off",
		("%.0f fps" % clock.fps) if clock.enabled else "off"]

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var k := event as InputEventKey
	match k.keycode:
		KEY_ESCAPE:
			get_tree().quit()
		KEY_R:
			# A showcase scene names its own rig and its own framing, so
			# cycling rigs under one just points the camera at nothing.
			if not args.has("scene"):
				_rig_index = (_rig_index + 1) % RIG_ORDER.size()
				_build(RIG_ORDER[_rig_index])
				_build_hud_refresh()
		KEY_O:
			stage.post.outlines_enabled = not stage.post.outlines_enabled
			stage.post.push_uniforms()
		KEY_Q:
			stage.post.quantize_enabled = not stage.post.quantize_enabled
			stage.post.push_uniforms()
		KEY_S:
			stage.camera.snap = not stage.camera.snap
		KEY_P:
			stage.subpixel = not stage.subpixel
		KEY_T:
			clock.enabled = not clock.enabled
		KEY_BRACKETLEFT, KEY_BRACKETRIGHT:
			# How much sky is in shot, live. With an orthographic camera this
			# is geometry rather than taste -- a shallower angle frames more
			# sky and slides the bottom edge under the terrain -- so it wants
			# to be dialled against the picture rather than guessed at in a
			# file and re-run.
			_nudge_framing(1.0 if k.keycode == KEY_BRACKETRIGHT else -1.0, 0.0)
		KEY_MINUS, KEY_EQUAL:
			_nudge_framing(0.0, 0.5 if k.keycode == KEY_EQUAL else -0.5)
		_:
			var n := k.keycode - KEY_1
			if n >= 0 and n < DEBUG_NAMES.size():
				stage.post.debug_mode = n
				stage.post.push_uniforms()
	_refresh_hud()

func _nudge_framing(d_elevation: float, d_target_y: float) -> void:
	## Rebuilds, which is what R already does to change rig, so the cost is
	## known. Prints the pair every time because the point of dialling it in is
	## to end up with two numbers to write into look/rigs/<rig>.json and
	## look/scenes.json -- a framing you found and cannot name is no use.
	args["elevation"] = str(_elevation + d_elevation)
	args["target-y"] = str(_target.y + d_target_y)
	_build(RIG_ORDER[_rig_index])
	print("[framing] elevation %.1f deg, target y %.2f   (rig elevation_deg, scene target)"
		% [_elevation, _target.y])
	_refresh_hud()

func _build_hud_refresh() -> void:
	# The HUD is a child of this node, and rebuilding the stage does not touch
	# it -- but the stage it points at is a new object, so it has to be asked
	# again rather than kept.
	_refresh_hud()

func _process(delta: float) -> void:
	if not stage or _hud == null:
		return
	var pan := Vector3.ZERO
	if Input.is_key_pressed(KEY_LEFT):
		pan.x -= 1.0
	if Input.is_key_pressed(KEY_RIGHT):
		pan.x += 1.0
	if Input.is_key_pressed(KEY_UP):
		pan.y += 1.0
	if Input.is_key_pressed(KEY_DOWN):
		pan.y -= 1.0
	if pan != Vector3.ZERO:
		stage.camera.pan(pan * delta * 3.0)
		_refresh_hud()
	_animate()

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

# --- the tools -------------------------------------------------------------

func _settle() -> void:
	# Screenshots do not run _process, so without this the water sits at t=0
	# in every picture -- which looks like the animation not working at all.
	_animate()
	# The mask SubViewport and the shadow atlas are both a frame behind on the
	# first draw, so a shot taken immediately catches the scene without its own
	# outlines and looks exactly like a mask bug.
	for _i in 4:
		await RenderingServer.frame_post_draw

func _shoot(path: String) -> void:
	# --at <seconds> winds the clock forward before the shot, so a particular
	# pose of an animation can be photographed. Without it every shot of a
	# walking character lands at whatever moment _settle happened to end on,
	# which makes a contact sheet of a walk cycle impossible to build.
	if args.has("at"):
		clock.set_process(false)
		clock.raw = 0.0
		clock.index = -1
		clock.time = 0.0
		clock.advance(float(args["at"]))
		_animate()
	await _settle()
	var img := stage.shot()
	img.save_png(path)
	print("[pixel_forge] %s  %dx%d" % [path, img.get_width(), img.get_height()])

func _all_rigs(prefix: String) -> void:
	## Every rig from ONE launch. Three processes meant three windows opening
	## and closing too fast to see anything, which made the tool useless for
	## the only thing it was for.
	for name in RIG_ORDER:
		_rig_index = RIG_ORDER.find(name)
		_build(name)
		await _settle()
		var img := stage.shot()
		img.save_png("%s_%s.png" % [prefix, name])
		print("[pixel_forge] %s_%s.png  %dx%d" % [prefix, name, img.get_width(), img.get_height()])

func _horizon(prefix: String) -> void:
	## Every framing from ONE launch, for exactly the reason _all_rigs is one
	## launch. Four processes meant four windows opening and closing too fast
	## to see anything -- and this tool exists for nothing except being looked
	## at, so that made it useless. The lesson was already written down one
	## function below; it did not survive being applied to a second tool.
	var steps := String(args.get("steps", "16:3.0,12:4.5,10:5.5,8:6.5")).split(",")
	for pair in steps:
		var kv := String(pair).split(":")
		if kv.size() != 2:
			push_warning("[horizon] skipping '%s' -- want elevation:target_y" % pair)
			continue
		# _build reads these out of args, so setting them here is what makes a
		# rebuild take a different framing.
		args["elevation"] = kv[0]
		args["target-y"] = kv[1]
		_build(RIG_ORDER[_rig_index])
		await _settle()
		var img := stage.shot()
		var out := "%s_%s_%s.png" % [prefix, kv[0], kv[1]]
		img.save_png(out)
		print("[horizon] %s  elevation %s deg, target y %s" % [out, kv[0], kv[1]])

func _bench() -> void:
	## Wall clock, vsync off. Two earlier attempts at this measured nothing:
	## with vsync ON every configuration comes back at 16.67ms because that is
	## what 60Hz is, and viewport_get_measured_render_time_gpu returns a flat
	## zero on this Metal backend -- the API exists and is not implemented.
	##
	## So the honest number is how long a frame actually takes with nothing
	## throttling it. At 320x180 the whole look is far below the noise floor,
	## which is itself the answer -- but it means the only way to SEE the
	## per-pixel cost is to run the same shader over more pixels. Hence --res.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0

	var frames := int(args.get("frames", 240))
	var extra := int(args.get("load", 0))
	if extra > 0:
		_add_load(extra)

	# This measures WALL CLOCK, so it measures the machine too. A reading taken
	# while another Godot instance is still shutting down came back at 9.97ms
	# against 3.45ms moments later -- a 3x "regression" that was another
	# process. Run it on a quiet machine, and distrust any single reading that
	# disagrees with the one before it.
	print("[bench] %dx%d (%d px), %d frames per configuration, %d extra objects"
		% [stage.frame.x, stage.frame.y, stage.frame.x * stage.frame.y, frames, extra])
	print("[bench] %-24s %10s %9s" % ["configuration", "ms/frame", "fps"])

	var results := {}
	for cfg in [
		["everything on",      true,  true,  true,  32],
		["no outline pass",    true,  false, true,  32],
		["no mask viewport",   true,  true,  false, 32],
		["no palette snap",    false, false, false, 32],
		["palette 16 entries", true,  true,  true,  16],
		["palette 8 entries",  true,  true,  true,  8],
	]:
		stage.post.quantize_enabled = cfg[1]
		stage.post.outlines_enabled = cfg[2]
		stage.post.mask_enabled = cfg[3]
		stage.post.push_uniforms()
		stage.post.set_palette_size(int(cfg[4]))
		# Warm up before timing: the first frames after a uniform change
		# include shader variant compilation, which is real but is not the
		# per-frame cost being asked about.
		for _w in 30:
			await RenderingServer.frame_post_draw
		var t0 := Time.get_ticks_usec()
		for _i in frames:
			await RenderingServer.frame_post_draw
		var ms := float(Time.get_ticks_usec() - t0) / 1000.0 / float(frames)
		results[cfg[0]] = ms
		print("[bench] %-24s %10.4f %9.0f" % [cfg[0], ms, 1000.0 / ms])

	var full: float = results["everything on"]
	var px := float(stage.frame.x * stage.frame.y)
	print("[bench] --")
	print("[bench] outline pass           %+8.4f ms" % (full - float(results["no outline pass"])))
	print("[bench] mask viewport          %+8.4f ms" % (full - float(results["no mask viewport"])))
	print("[bench] whole look             %+8.4f ms" % (full - float(results["no palette snap"])))
	print("[bench] 16 more palette steps  %+8.4f ms" % (full - float(results["palette 16 entries"])))
	print("[bench] the look, per megapixel%+8.4f ms" %
		((full - float(results["no palette snap"])) * 1e6 / px))
	print("[bench] budget at 60fps is 16.67 ms/frame")

func _add_load(n: int) -> void:
	## Something for the mask pass to choke on. It re-renders the whole scene,
	## so its cost is a function of scene complexity and six primitives prove
	## nothing about it either way.
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.4, 0.4, 0.4)
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	for i in n:
		_put(mesh, Vector3(rng.randf_range(-9, 9), rng.randf_range(0.3, 6),
			rng.randf_range(-3, 3)), "stone", i % 2 == 0)

func _motion() -> void:
	## Does sub-pixel offset do anything? Pan by a quarter of a pixel per step
	## and count how many of the eight steps change what is on screen.
	##
	## Snapped only: the camera does not move for three steps out of four, so
	## the picture is identical three times and jumps on the fourth.
	## Sub-pixel on: the blit slides every step, so every step differs.
	var step := 0.25 / look.pixels_per_unit()
	for mode in [false, true]:
		stage.subpixel = mode
		stage.camera.aim_at(Vector3(0, 1.6, 0), 12.0)
		await _settle()
		var prev := _display_signature()
		var changed := 0
		for _i in 8:
			stage.camera.pan(Vector3(step, 0, 0))
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var sig := _display_signature()
			if sig != prev:
				changed += 1
			prev = sig
		print("[motion] subpixel %-3s : %d of 8 quarter-pixel steps changed the view"
			% ["on" if mode else "off", changed])

func _anim() -> void:
	## How many distinct pictures does one second of motion produce?
	##
	## Smooth motion means every rendered frame differs, which is exactly what
	## reads as three-dimensional however good each frame is. Two separate
	## things cut that down, and the table separates them because they are
	## easy to confuse and do different jobs:
	##
	##   stepped time      -- motion happens 12 times a second, not 60
	##   snapped positions -- an object sits on whole pixels, so moving a third
	##                        of a pixel changes nothing
	##
	## Position snapping alone already removes frames, because sub-pixel moves
	## stop producing new pictures. That is a real effect and not the one being
	## asked about, so measuring them together would credit the clock with work
	## the grid did.
	var sim := 60.0
	clock.set_process(false)   # the test owns the clock, not the frame rate
	var anim: Dictionary = look.data.get("animation", {})
	print("[anim] distinct frames per second of motion, out of %d rendered" % int(sim))
	print("[anim] %-14s %-14s %s" % ["stepped time", "snapped pos", "distinct"])
	for steps in [false, true]:
		for snap in [false, true]:
			clock.enabled = steps
			anim["snap_positions"] = snap
			clock.raw = 0.0
			clock.index = -1
			clock.time = 0.0
			_animate()
			await _settle()
			var seen := {}
			for _i in int(sim):
				clock.advance(1.0 / sim)
				_animate()
				await RenderingServer.frame_post_draw
				seen[hash(stage.shot().get_data())] = true
			print("[anim] %-14s %-14s %d" % [
				("%.0f fps" % clock.fps) if steps else "off",
				"on" if snap else "off", seen.size()])
	clock.set_process(true)
	anim["snap_positions"] = true

func _display_signature() -> String:
	## What reaches the eye: the rendered frame AND where it is being drawn.
	## A sub-pixel offset changes nothing about the render -- that is the whole
	## idea -- so a signature that only hashed the image would report it as
	## doing nothing at all.
	var img := stage.shot()
	return "%s|%s" % [hash(img.get_data()), stage.display.position]
