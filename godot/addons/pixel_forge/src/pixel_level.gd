class_name PixelLevel
extends RefCounted
## Levels as ordinary Godot scenes, saved and loaded.
##
## The handover listed level authoring as unsolved for a long time -- scenes
## were python scripts run inside Blender, which is fine for a showcase that
## one person regenerates and useless for a game somebody wants to arrange by
## hand. Building a demo on an asset pack answered it, and the answer turned
## out to need no new machinery at all: a level is a Node3D full of instanced
## sub-scenes, and PackedScene already serialises exactly that.
##
## The whole value is in two details that are easy to get wrong, and both of
## them fail quietly:
##
##   - owners are set on the DIRECT CHILDREN only. A glTF instance whose
##     children also have an owner is written out as loose nodes and stops
##     being an instance -- the scene balloons, and editing the source model no
##     longer updates the hundred places it was used.
##
##   - the saved scene has to be LOADED on start. A level file nothing reads
##     is a screenshot: the first version of this wrote one and kept building
##     the level from code, so moving every object in the editor and pressing
##     play changed nothing whatsoever.
##
## Typical use, which is the whole API:
##
##     var level := PixelLevel.load_or_build(LEVEL_PATH, stage.world, build_it)
##     ...
##     PixelLevel.save(level, LEVEL_PATH)

static func save(level: Node3D, path: String) -> Error:
	## Write a level node out as a .tscn somebody can open and edit.
	for child in level.get_children():
		child.owner = level
	var packed := PackedScene.new()
	var err := packed.pack(level)
	if err != OK:
		push_error("PixelLevel: could not pack '%s' (%d)" % [level.name, err])
		return err
	err = ResourceSaver.save(packed, path)
	if err != OK:
		push_error("PixelLevel: could not save %s (%d)" % [path, err])
	return err

static func load_level(path: String, parent: Node) -> Node3D:
	## The saved level, or null if there is not one yet.
	if not ResourceLoader.exists(path):
		return null
	var packed: PackedScene = load(path)
	if packed == null:
		return null
	var level: Node3D = packed.instantiate()
	parent.add_child(level)
	return level

static func load_or_build(path: String, parent: Node, builder: Callable,
		force_build := false) -> Node3D:
	## Load the level if it exists, and call `builder` to make one if it does
	## not. `builder` is handed the empty level node and fills it.
	##
	## force_build is the escape hatch -- a project wants a way to regenerate
	## from code after changing the generator, without deleting the file by
	## hand and wondering whether it was the right one.
	if not force_build:
		var existing := load_level(path, parent)
		if existing:
			return existing
	var level := Node3D.new()
	level.name = "Level"
	parent.add_child(level)
	if builder.is_valid():
		builder.call(level)
	return level

static func source_of(node: Node) -> String:
	## Which model a node in a loaded level came from, without its extension.
	##
	## Classify by this rather than by node name. A name is the first thing
	## somebody tidies up in the editor, and a level that stops working because
	## a crate was renamed is a level nobody will edit twice.
	return String(node.scene_file_path).get_file().get_basename()
