class_name PixelStage
extends Node
## Drop this into a scene, put your 3D world under it as children, and the
## game renders as pixel art. That is the whole addon from the outside.
##
## What it owns: a SubViewport the 3D renders into at the authoring resolution,
## the camera, the lights the look file asks for, the post-process pass, and
## the upscaled blit of the result to the window.
##
## The root viewport cannot do this job. Under stretch mode "viewport" the
## engine owns the scaling, which means there is nowhere to apply a sub-pixel
## offset -- and a sub-pixel offset is the entire difference between a camera
## that steps and a camera that glides. Owning the blit is the point.
##
## The viewport is rendered one pixel larger than the frame on every side. That
## margin is what a sub-pixel shift slides into; without it, shifting the image
## drags an empty edge in behind it.
##
## Deliberately NOT a @tool script. Everything here builds a SubViewport, moves
## nodes between parents and drives a second camera every frame, none of which
## wants to be happening while somebody is editing the scene -- and the thing
## being verified is the rendered frame, which only a running project has.

const PAD := 1
const RIG_DIR := "res://look/rigs/"
const RIG_FALLBACK := "res://addons/pixel_forge/defaults/rigs/"

## The look file. Left empty, the project's res://look/look.json is used if it
## has one and the addon's default otherwise -- which is what lets this work in
## an empty project with nothing copied into it.
@export_file("*.json") var look_path: String = ""
## Which camera rig: the name of a file in res://look/rigs/, or one of the
## addon's own (side_on, three_quarter, isometric).
@export var rig_name: String = "side_on"
## Where the camera points, in world units.
@export var target := Vector3.ZERO
## Lights and environment from the look file. Turn this off only to supply your
## own -- the look's light rig is part of the art direction, not scene dressing.
@export var lights_from_look: bool = true
## The sub-pixel blit offset. Off, the camera moves in visible whole-pixel
## steps; this is the switch to judge that trade with, not to ship off.
@export var subpixel: bool = true
## How pixely, overriding the look's own `authoring.scale`. 0 means use the
## look's.
@export var scale_override: float = 0.0
## The third light, from the look's `light.rim` block. A look without one has
## no rim light; this switch is for judging what it contributes, because a
## feature with no way to turn it off has no way to prove it is doing anything.
@export var rim_light_enabled: bool = true
## Override the look's rim energy, for sweeping it. 0 means use the look's.
var rim_energy_override: float = 0.0
## Override the look's rim angles, for aiming it. NAN means use the look's.
var rim_azimuth_override: float = NAN
var rim_elevation_override: float = NAN
## Build everything on _ready(). The demo harness turns this off because it
## overrides the rig, the resolution and the scale from the command line and
## has to do so between construction and build.
@export var autobuild_enabled: bool = true

var frame: Vector2i
var zoom: int = 1

var look: Look
var mats: Materials
var clock: PixelClock

var viewport: SubViewport
var world: Node3D
## Where the game's own geometry goes. Children parented to PixelStage land
## here, and so does anything added with put().
var level: Node3D
var camera: PixelCamera
var post: PixelPost
## The key light, once build_lights has made one. The post pass reads its
## direction to decide which side of an edge is lit.
var key_light: DirectionalLight3D
var display: TextureRect

## The ramp the look's rim light names, if any. Registered with the post pass
## once there is one.
var rim_ramp: String = ""

var _built := false

func _ready() -> void:
	if autobuild_enabled and not _built:
		autobuild()

func autobuild() -> void:
	## The drop-in path: read the look, build everything, and move whatever the
	## user parented to this node into the render world.
	##
	## The children are captured BEFORE the viewport is built, because from
	## that moment on this node has children of its own that must not be swept
	## into the scene being rendered.
	var contents: Array[Node] = []
	for child in get_children():
		if child is Node3D:
			contents.append(child)

	look = Look.new(look_path)
	if scale_override > 0.0:
		look.data["authoring"]["scale"] = scale_override
	mats = Materials.new(look)
	ensure_clock(look)

	var rig := load_rig(rig_name)
	build(look, rig, get_window().size)

	for child in contents:
		child.reparent(level, false)

	# Materials are applied HERE and not in each mesh's own _ready, because a
	# child is ready before its parent is: at the moment a PixelMesh wakes up
	# there is no stage yet, and so no look and no library to ask.
	apply_materials(world)

	if lights_from_look:
		build_lights(look)
	attach_post(look)
	attach_lights(world)
	mats.set_frame(frame)
	camera.aim_at(target, float(rig.get("distance", 12.0)))

func apply_materials(node: Node) -> Dictionary:
	## Give everything under `node` its materials.
	##
	## ONE walk, done by Materials. An earlier version recursed here as well as
	## inside apply_to, so every node was reprocessed once per level of depth
	## above it -- fine on a flat scene and a hang on a skeleton.
	##
	## A PixelMesh says which material it wants and is honoured as-is.
	## Everything else -- a glTF somebody dropped in, a primitive built in code
	## -- is resolved per SURFACE: the surface material's own name, then the
	## nearest library material by colour.
	return mats.apply_to(node)

static func load_rig(name: String) -> Dictionary:
	## The project's rig if it has one, the addon's otherwise.
	##
	## `assert` before, which a release export strips -- see Look.read_json. A
	## missing rig then returned null and crashed on the first `rig["frame_px"]`
	## in build(), which is the engine reporting a null index rather than the
	## addon naming the rig it could not find.
	var path := RIG_DIR + name + ".json"
	if not FileAccess.file_exists(path):
		path = RIG_FALLBACK + name + ".json"
	var rig := Look.read_json(path, "camera rig '%s'" % name)
	if not rig.has("frame_px"):
		push_error("[pixel_forge] rig '%s' has no frame_px; falling back to side_on."
			% name)
		if name != "side_on":
			return load_rig("side_on")
		# Even the addon's own side_on is gone. A 320x180 frame at 16 degrees
		# is the default this pipeline was built around, so hardcoding it here
		# keeps a project that lost its data files renderable enough to read
		# the error above.
		return {"frame_px": [320, 180], "elevation_deg": 16.0, "azimuth_deg": 0.0,
				"distance": 12.0, "depth_far": 64.0}
	return rig

static func ensure_clock(look: Look) -> PixelClock:
	## One clock per game, reachable from anywhere through PixelClock.now().
	## Made here rather than left to the game, because everything that moves is
	## supposed to read it and a missing clock does not fail -- it just quietly
	## animates at 60fps and undoes half the look.
	if PixelClock.instance and is_instance_valid(PixelClock.instance):
		return PixelClock.instance
	var c := PixelClock.new()
	c.configure(look)
	c.name = "PixelClock"
	Engine.get_main_loop().root.add_child.call_deferred(c)
	return c

func build(look_in: Look, rig: Dictionary, window: Vector2i) -> void:
	look = look_in
	_built = true
	# A caller driving build() directly may have its own library already --
	# demo.gd does. Making a second one here would give the scene two material
	# caches for one look, and then two ShaderMaterials per name, which looks
	# like nothing at all until one of them is updated and the other is not.
	if mats == null:
		mats = Materials.new(look)
	var sc := look.scale()
	frame = Vector2i(int(round(float(rig["frame_px"][0]) * sc)),
					 int(round(float(rig["frame_px"][1]) * sc)))

	viewport = SubViewport.new()
	viewport.size = frame + Vector2i(PAD * 2, PAD * 2)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	# Every one of these four averages neighbouring samples together, and
	# averaging neighbours is the one thing a pixel must never do. They are off
	# in project.godot as well; set here too so the addon is correct in a
	# project whose settings nobody has touched.
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.use_taa = false
	viewport.positional_shadow_atlas_size = 1024
	add_child(viewport)

	world = Node3D.new()
	world.name = "World"
	viewport.add_child(world)

	# The level is a node of its own, separate from the camera, the lights and
	# the post-process quad that also live under world. That separation is what
	# makes a level savable: PixelLevel packs this node, and nobody wants the
	# renderer's own furniture serialised into a file they opened to move a
	# crate.
	level = Node3D.new()
	level.name = "Level"
	world.add_child(level)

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

func build_lights(look_in: Look) -> void:
	## The environment and the key/fill pair come from the LOOK, not from a
	## .tres nobody remembers editing. Ambient energy in particular belongs
	## there: it decides how much lightness range the quantizer has to work
	## with, which makes it a look decision rather than a scene decision.
	var l: Dictionary = look_in.light()

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Look.color_of(String(l.get("sky", "#262d3f")))

	# A gradient backdrop, when the look asks for one. Neither showcase scene
	# had any sky above its horizon, which is the cheapest thing wrong with
	# both of them -- a flat background colour reads as "nothing was modelled
	# there" and a gradient reads as distance.
	#
	# Done with the engine's own procedural sky rather than a quad behind the
	# geometry: a quad has to be placed relative to the far ridge of whatever
	# scene it is in, and the sky does not, so one look file can give every
	# scene a horizon without knowing anything about any of them. It is part of
	# the opaque frame, so the post pass quantizes it with everything else and
	# it needs none of the transparency rules.
	var grad: Dictionary = l.get("sky_gradient", {})
	if grad.has("top") and grad.has("horizon"):
		var sky_mat := ProceduralSkyMaterial.new()
		sky_mat.sky_top_color = Look.color_of(String(grad["top"]))
		sky_mat.sky_horizon_color = Look.color_of(String(grad["horizon"]))
		# The ground half of the procedural sky is set to the horizon colour on
		# both counts. Anything else draws a second horizon BELOW the real one,
		# which is visible wherever the terrain does not quite reach the bottom
		# of an orthographic frame.
		sky_mat.ground_horizon_color = Look.color_of(String(grad["horizon"]))
		sky_mat.ground_bottom_color = Look.color_of(String(grad["horizon"]))
		sky_mat.sun_angle_max = 0.0
		sky_mat.energy_multiplier = float(grad.get("energy", 1.0))
		var sky := Sky.new()
		sky.sky_material = sky_mat
		env.sky = sky
		env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Look.color_of(l["ambient"])
	env.ambient_light_energy = float(l.get("ambient_energy", 0.3))
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	# No environment reflections, which this look never wanted and was getting
	# anyway. They are also what made the ramp id expensive: reflection blur is
	# driven by ROUGHNESS, so smuggling an id through that channel perturbed
	# the lighting on 31% of the frame by up to 11/255 -- small, invisible, and
	# enough to flip band decisions and show up as oracle drift. Disabled, the
	# roughness channel is genuinely free and two materials with the same
	# albedo shade identically whichever ramps they name.
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)

	var key := DirectionalLight3D.new()
	key.light_color = Look.color_of(l["key"]["color"])
	key.light_energy = float(l["key"]["energy"]) * 0.5
	key.rotation_degrees = Vector3(
		-float(l["key"]["elevation_deg"]), float(l["key"]["azimuth_deg"]), 0.0)
	# The shadows are the point, and the thing no baked sprite could have:
	# one light, moved at runtime, and every object agreeing about the shade.
	key.shadow_enabled = true
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.shadow_bias = 0.02
	# The key light must not paint itself into the procedural sky. Left at the
	# default a DirectionalLight3D draws a sun disk up there, which at this
	# resolution is a bright blob of off-ramp colours sitting in a sky that was
	# chosen to be two colours.
	key.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	world.add_child(key)
	# Kept so the post pass can tell a lit edge from a shadowed one. A
	# DirectionalLight3D shines along its own -Z, so +Z is the direction from a
	# surface TOWARD the light, which is the one a dot product against a normal
	# wants.
	key_light = key

	var fill := DirectionalLight3D.new()
	fill.light_color = Look.color_of(l["fill"]["color"])
	fill.light_energy = float(l["fill"]["energy"]) * 0.5
	fill.rotation_degrees = Vector3(
		-float(l["fill"]["elevation_deg"]), float(l["fill"]["azimuth_deg"]), 0.0)
	fill.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	world.add_child(fill)

	# The RIM light, which every look file in this repo has described since the
	# day the light rig was written and which nothing ever read. build_lights
	# consumed `key` and `fill` and stopped; `light.rim` sat in all five looks
	# with an elevation, an azimuth, an energy and a colour, doing nothing.
	#
	# It is the answer to the one thing `./check.sh character` found and could
	# not fix: "a character needs more tonal separation than a landscape -- the
	# figure is one flat mass of its material and the light rim is doing all the
	# limb separation". That note means outline.lit_rim, a shader trick on the
	# SILHOUETTE. A real third light separates a near limb from a far one in the
	# interior of a shape, where an outline pass has no edge to find.
	#
	# No shadows, deliberately. A third shadow-casting light at 320x180 puts a
	# second set of hard edges across every surface and the frame stops reading
	# as one scene lit once. The rim's job is to describe form, and a shadow
	# describes occlusion.
	#
	# Absent from a look, there is simply no rim light -- which is what a look
	# that wants the flatter two-light rig does.
	if l.has("rim") and rim_light_enabled:
		var r: Dictionary = l["rim"]
		var rim := DirectionalLight3D.new()
		rim.light_color = Look.color_of(String(r.get("color", "#ffffff")))
		rim.light_energy = (rim_energy_override
			if rim_energy_override > 0.0 else float(r.get("energy", 1.0))) * 0.5
		var rim_el := (rim_elevation_override if not is_nan(rim_elevation_override)
			else float(r.get("elevation_deg", -8.0)))
		var rim_az := (rim_azimuth_override if not is_nan(rim_azimuth_override)
			else float(r.get("azimuth_deg", 168.0)))
		rim.rotation_degrees = Vector3(-rim_el, rim_az, 0.0)
		rim.shadow_enabled = false
		rim.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		world.add_child(rim)
		# A directional light can name a ramp exactly as a PixelLight does.
		# The open-ramp mechanism is not specific to point lights, and the rim
		# is the light that needs it most: at 320x180, inside a 27px figure,
		# separating a near limb from a far one by HUE reads where separating
		# them by lightness does not -- a band boundary is a cliff, so a rim
		# that only brightens either crosses one or does nothing at all.
		rim_ramp = String(r.get("ramp", ""))

func attach_post(look_in: Look) -> void:
	post = PixelPost.new()
	world.add_child(post)
	post.setup(look_in, camera, viewport.size)
	post.key_light = key_light
	post.mats = mats
	post.push_uniforms()

func attach_lights(node: Node) -> int:
	## Hand every PixelLight under `node` the look and the post pass.
	##
	## Done here rather than in each light's own _ready, for the reason
	## apply_materials is: a child is ready before its parent, so at the moment
	## a light wakes up there is no stage, no look and no list of ramps to check
	## its own against. Returns how many were attached.
	if post == null or look == null:
		return 0
	var n := 0
	if rim_ramp != "":
		post.add_open_ramp(rim_ramp)
	for light in _find_lights(node):
		light.attach(post, look)
		n += 1
	return n

static func _find_lights(node: Node) -> Array[Node]:
	## Both light nodes, matched by class rather than by a duck-typed method
	## name. GDScript has single inheritance and these two have to extend
	## OmniLight3D and SpotLight3D, so there is no common base to match on --
	## what they share lives in PixelLightRamp instead.
	var out: Array[Node] = []
	if node is PixelLight or node is PixelSpotLight:
		out.append(node)
	for child in node.get_children():
		out.append_array(_find_lights(child))
	return out

func material(name: String) -> ShaderMaterial:
	## The material library by name. A surface in this pipeline is a NAME and a
	## transform: no UVs, no textures, no per-object setup.
	return mats.get_material(name)

func put(mesh: Mesh, pos: Vector3, material_name: String,
		outlined: bool = true) -> MeshInstance3D:
	## Mesh plus position plus a material name -- the whole authoring model, as
	## one call, so a scene built from code reads like one built in the editor.
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material(material_name)
	mi.position = pos
	level.add_child(mi)
	PixelPost.set_outlined(mi, outlined)
	return mi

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
	if display:
		# One call, not two. get_window() walks up to the viewport and back
		# every time it is asked, and this ran on every frame of every scene.
		var window := get_window().size
		_follow_window(window)
		_place(window)

func _follow_window(window: Vector2i) -> void:
	## Recompute the zoom when the window changes size.
	##
	## It used to be worked out once, in build(), which meant the blit kept the
	## size it was born with: go fullscreen and the picture stayed the size it
	## had been in a 1280x720 window, marooned in the middle of the screen. The
	## frame is unchanged -- the game still renders at its authoring resolution
	## -- only how many screen pixels each one of them occupies.
	var want := maxi(1, mini(window.x / frame.x, window.y / frame.y))
	if want == zoom:
		return
	zoom = want
	display.size = Vector2(viewport.size) * float(zoom)

func shot() -> Image:
	## The frame as rendered, margin cropped off -- what the game actually
	## shows, at authoring resolution, not a picture of an upscaled window.
	var img := viewport.get_texture().get_image()
	img = img.get_region(Rect2i(PAD, PAD, frame.x, frame.y))
	return img
