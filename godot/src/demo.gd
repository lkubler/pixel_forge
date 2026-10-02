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
const DEBUG_NAMES := ["look", "edges", "depth", "normals", "mask", "lit", "ramps", "contact", "highlight"]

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
	stage.rim_light_enabled = not args.has("no-rim")
	if args.has("rim-energy"):
		stage.rim_energy_override = float(args["rim-energy"])
	if args.has("rim-azimuth"):
		stage.rim_azimuth_override = float(args["rim-azimuth"])
	if args.has("rim-elevation"):
		stage.rim_elevation_override = float(args["rim-elevation"])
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
		print("[asset] %s: %d surfaces -- %d by material name, %d by colour%s"
			% [args["asset"], stats["surfaces"], stats["by_name"],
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
		stage.attach_lights(stage.world)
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
		stage.post.contact_enabled = not args.has("no-contact")
		stage.post.cycling_enabled = not args.has("no-cycle")
		stage.post.specular_enabled = not args.has("no-specular")
		stage.post.ramps_enabled = not args.has("no-ramps")
		stage.post.push_uniforms()
	if args.has("no-textures"):
		mats.textures_enabled(false)
	if args.has("no-emission"):
		mats.emission_enabled(false)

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
	## The glTF carries materials for their NAMES and nothing else -- no
	## colour, no roughness, no texture is read from them. Each name is looked
	## up in the library, so one exported mesh takes whatever the current
	## palette says it should be. That is the whole asset contract: no UVs to
	## unwrap, no textures to import, nothing to re-export when the art
	## direction changes.
	var packed: PackedScene = load(String(_scene_def(name)["asset"]))
	assert(packed != null, "could not load the asset for '%s'" % name)
	var root := packed.instantiate()
	# Into the LEVEL, not straight into world -- world also holds the camera,
	# the lights and the post quad, and a level file wants none of them.
	stage.level.add_child(root)
	_materialise_by_name(root, name)

	# A glTF with a skeleton brings its own AnimationPlayer. Left alone it
	# advances on delta and the character walks smoothly through a world that
	# is stepping at 12fps, so it gets driven by the clock instead.
	if PixelAnimator._find_player(root):
		root.add_child(PixelAnimator.new())

func _materialise_by_name(root: Node, label: String) -> void:
	## Give the loaded geometry its materials.
	##
	## Called on load as well as on build, because a level file does not store
	## materials and should not: the look decides what a material name means,
	## so the same level under a different palette is a different-looking level
	## with no re-export. Baking the materials into the .tscn would freeze
	## that, and it does not even work -- a material_override set on a node
	## INSIDE an instanced sub-scene is not serialised unless that node has an
	## owner, and giving it one would stop the sub-scene being an instance.
	var stats: Dictionary = mats.apply_to(root)
	print("[scene] %s: %d surfaces -- %d by material name, %d by colour%s"
		% [label, stats["surfaces"], stats["by_name"], stats["by_colour"],
		   "" if stats["unknown"].is_empty()
		   else "  UNRESOLVED: " + str(stats["unknown"].keys())])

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

	# A PixelLight, for `./check.sh torch`. Named rather than placed in the
	# scene so the showcase renders do not move, and so the feature has an off
	# switch to be measured against.
	if args.has("torch"):
		var at := Vector3(-2.0, 1.4, 2.2)
		# The LAMP and the LIGHT are two objects, which is the whole point --
		# an emissive surface lights nothing but itself, so the thing you see
		# glowing and the thing that illuminates the room are separate and have
		# separate colours. A pixel artist picks those apart too.
		var bulb := BoxMesh.new()
		bulb.size = Vector3(0.35, 0.35, 0.35)
		_put(bulb, at, "lamp")
		var torch := PixelLight.new()
		torch.ramp = String(args.get("torch", "accent"))
		torch.omni_range = float(args.get("torch-range", 7.0))
		torch.light_energy = float(args.get("torch-energy", 8.0))
		torch.position = at
		torch.shadow_enabled = true
		stage.level.add_child(torch)

	# A cone instead of a glow, for `./check.sh torch --spot`.
	if args.has("spot"):
		var sp := PixelSpotLight.new()
		sp.ramp = String(args.get("spot", "accent"))
		sp.position = Vector3(-2.0, 5.0, 2.2)
		sp.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		sp.spot_range = float(args.get("spot-range", 12.0))
		sp.spot_angle = float(args.get("spot-angle", 25.0))
		sp.light_energy = float(args.get("spot-energy", 12.0))
		sp.shadow_enabled = true
		stage.level.add_child(sp)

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
	## Wall clock, vsync off, INTERLEAVED, and reported as a minimum.
	##
	## Two earlier attempts measured nothing: with vsync ON every
	## configuration comes back at 16.67ms because that is what 60Hz is, and
	## `viewport_get_measured_render_time_gpu` returns a flat zero on this
	## Metal backend -- re-probed on Godot 4.7.2, still zero, the API exists
	## and is not implemented. So wall clock is the only instrument available.
	##
	## The third attempt measured the machine. Each configuration was timed
	## once, as one contiguous block, and the mean of that block was reported.
	## A wall-clock mean over one block is the one estimator that cannot
	## survive this: any interference during a block -- another Godot still
	## shutting down, a browser waking a core, the GPU clocking down -- lands
	## entirely on whichever configuration happened to be running, and nothing
	## in the output says so. At 1920x1080 that produced "no outline pass" at
	## 7.41ms against 4.49ms for everything on: switching work OFF measured 65%
	## SLOWER, and a re-run of the same command minutes later reported the
	## outline pass costing +1.84ms where the first said -2.93ms. Every
	## performance number this repo has ever quoted came out of that.
	##
	## Three things fix it, and they are all about the estimator rather than
	## the clock:
	##
	##   INTERLEAVE. Every configuration is measured once per round, in order,
	##   and the rounds repeat. Interference now hits every configuration
	##   roughly equally instead of landing on one.
	##
	##   TAKE THE MINIMUM, not the mean. Interference is strictly additive --
	##   nothing makes a frame render faster than the hardware can -- so the
	##   fastest round observed is the closest estimate of the real cost, and
	##   it is the only estimator a single bad round cannot move.
	##
	##   SAY WHAT THE SPREAD WAS. A minimum with no spread beside it hides
	##   exactly the contamination this is for. If the best and worst rounds of
	##   a configuration disagree by more than a little, the number is quoted
	##   with a warning instead of quietly.
	##
	## What it still cannot do is measure something smaller than the noise
	## floor. At 320x180 the whole look is well under it, which IS the answer
	## for a shipping frame -- and is why --res exists, to run the same
	## per-pixel shader over enough pixels for the cost to clear the floor.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0

	var frames := int(args.get("frames", 80))
	var rounds := int(args.get("rounds", 5))
	var extra := int(args.get("load", 0))
	if extra > 0:
		_add_load(extra)

	# Name, then quantize / outlines / mask / palette size.
	var configs := [
		["everything on",      true,  true,  true,  32],
		["no outline pass",    true,  false, true,  32],
		["no mask viewport",   true,  true,  false, 32],
		["no look at all",     false, false, false, 32],
		["palette 16 entries", true,  true,  true,  16],
		["palette 8 entries",  true,  true,  true,  8],
	]

	print("[bench] %dx%d (%d px), %d rounds x %d frames, %d extra objects"
		% [stage.frame.x, stage.frame.y, stage.frame.x * stage.frame.y,
		   rounds, frames, extra])

	# One long warm-up for the whole run rather than one per configuration.
	# What the old per-configuration warm-up was for -- shader variant
	# compilation after a uniform change -- does not happen: these are plain
	# uniform writes and compile nothing. What does need warming is the GPU
	# clock, and that is a property of the run, not of a configuration.
	_bench_configure(configs[0])
	for _w in 120:
		await RenderingServer.frame_post_draw

	var rows := {}
	for cfg in configs:
		rows[cfg[0]] = [] as Array[float]
	for _r in rounds:
		for cfg in configs:
			_bench_configure(cfg)
			# A handful of frames to let the pipeline reach steady state after
			# the switch, without being long enough to absorb a transient.
			for _w in 8:
				await RenderingServer.frame_post_draw
			var t0 := Time.get_ticks_usec()
			for _i in frames:
				await RenderingServer.frame_post_draw
			rows[cfg[0]].append(float(Time.get_ticks_usec() - t0) / 1000.0 / float(frames))

	# Two numbers per configuration, and they answer different questions.
	#
	# best      the estimate: the fastest round, the one interference cannot
	#           have inflated.
	# settled   how well that estimate is PINNED -- the gap between the fastest
	#           round and the second fastest. If the two best rounds agree to
	#           0.002ms then the minimum is determined to about that, and a
	#           0.5ms difference between configurations is real however badly
	#           some third round was contaminated.
	#
	# Using the full spread for this instead was the obvious thing and it is
	# wrong by about two orders of magnitude: the spread measures the worst
	# round, which is a contamination report, not the uncertainty of a
	# minimum. It made a run with one bad round declare every genuine cost
	# unmeasurable.
	var best := {}
	var settled := {}
	var spread := {}
	for cfg in configs:
		var name: String = cfg[0]
		var r: Array = rows[name]
		r.sort()
		best[name] = r[0]
		settled[name] = (r[1] - r[0]) if r.size() > 1 else r[0]
		spread[name] = r[r.size() - 1] - r[0]

	print("[bench] %-20s %9s %9s %8s %9s"
		% ["configuration", "ms/frame", "fps", "spread", "settled"])
	var noisy := false
	for cfg in configs:
		var name: String = cfg[0]
		var lo: float = best[name]
		# 15% is the line between "the rounds agreed" and "something else was
		# running". Reported per configuration rather than as one verdict,
		# because a single contaminated configuration is the failure mode that
		# produced the impossible numbers -- and it no longer suppresses the
		# rest, because the deltas are judged against `settled`.
		var flag := ""
		if float(spread[name]) > lo * 0.15:
			flag = "  <-- noisy"
			noisy = true
		print("[bench] %-20s %9.4f %9.0f %7.1f%% %9.4f%s"
			% [name, lo, 1000.0 / lo, float(spread[name]) / lo * 100.0,
			   float(settled[name]), flag])

	var full: float = best["everything on"]
	var px := float(stage.frame.x * stage.frame.y)
	# The floor every delta is judged against: the worst `settled` in the run,
	# which is how stably this run could pin ANY minimum.
	#
	# Not the worst spread -- that is a contamination report and swallows real
	# 0.5ms costs whole. And not each pair's own settled either: at 320x180
	# every configuration lands on the same ~1.8ms CPU floor, and two minima of
	# the same floor measured minutes apart wander by more than either one's
	# internal agreement. One common floor is the honest reading of "this run
	# cannot resolve anything smaller than this".
	var floor_ms := 0.0
	for cfg in configs:
		floor_ms = maxf(floor_ms, float(settled[cfg[0]]))
	print("[bench] --")
	print("[bench] resolvable this run     %8.4f ms" % floor_ms)
	_bench_delta("outline pass", full, float(best["no outline pass"]), floor_ms)
	_bench_delta("mask viewport", full, float(best["no mask viewport"]), floor_ms)
	_bench_delta("the whole look", full, float(best["no look at all"]), floor_ms)
	_bench_delta("16 more palette steps", full, float(best["palette 16 entries"]), floor_ms)
	var look_cost := full - float(best["no look at all"])
	if look_cost > floor_ms:
		print("[bench] the look, per megapixel %+8.4f ms" % (look_cost * 1e6 / px))
	print("[bench] budget at 60fps is 16.67 ms/frame")
	if noisy:
		print("[bench] WARNING: a configuration's rounds disagreed by more than 15%.")
		print("[bench]   Something else was using the machine. Re-run on a quiet one")
		print("[bench]   before quoting any of these numbers.")

func _bench_configure(cfg: Array) -> void:
	stage.post.quantize_enabled = cfg[1]
	stage.post.outlines_enabled = cfg[2]
	stage.post.mask_enabled = cfg[3]
	# push_uniforms resets palette_size from the look, so the override has to
	# come after it rather than before.
	stage.post.push_uniforms()
	stage.post.set_palette_size(int(cfg[4]))

func _bench_delta(label: String, full: float, without: float, floor_ms: float) -> void:
	## Three outcomes, and keeping them apart is the point.
	##
	## A difference BIGGER than the noise floor is a cost, and gets a number.
	##
	## A difference smaller than the floor -- including a slightly negative one
	## -- is not a cost and not a bug. It means this configuration's work does
	## not clear the floor, which at 320x180 is the honest answer for the whole
	## look and is worth saying in those words rather than as a number nobody
	## should quote. Reporting it as "+0.0017 ms" invites somebody to believe
	## the third decimal place.
	##
	## A difference MORE negative than the floor is impossible -- doing less
	## work cannot take longer by more than the measurement error -- so it is
	## named as a broken measurement rather than printed as a quantity.
	var d := full - without
	if d <= floor_ms and d >= -3.0 * floor_ms:
		# Either genuinely too small to resolve, or negative by no more than
		# the jitter in the floor itself -- two minima of the same CPU-bound
		# floor, measured minutes apart, wander by about that much.
		print("[bench] %-24s   under the noise floor" % label)
	elif d < 0.0:
		# Negative by MORE than three times what this run can resolve. Doing
		# less work cannot take that much longer, so the measurement is wrong
		# rather than surprising, and it is named as such instead of being
		# printed as a quantity somebody might quote. The reading that forced
		# this check was -2.93ms against a floor near 0.01 -- out by 300x, not
		# by jitter.
		print("[bench] %-24s %+8.4f ms  <-- IMPOSSIBLE, measurement is bad"
			% [label, d])
	else:
		print("[bench] %-24s %+8.4f ms" % [label, d])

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
