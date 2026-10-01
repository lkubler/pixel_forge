@tool
class_name PixelMesh
extends MeshInstance3D
## A mesh that takes its material from the look's library by NAME, and decides
## for itself whether it is allowed an outline.
##
## This is the whole authoring model made editor-facing. A surface in this
## pipeline is a name and a transform: there are no UVs to unwrap, no textures
## to import and no per-object setup, because pixel_surface.gdshader projects
## from world space. Picking "grass" from a dropdown is the entire job, and the
## same name means a different colour under a different palette, which is how
## one scene gets re-art-directed without being re-exported.
##
## It is a @tool script only so the dropdown can be filled in the editor. It
## does no rendering work there -- the material is applied by PixelStage when
## the game runs, because the library belongs to the stage's look and a mesh
## has no way to know which look it will end up under until it is in one.

## Which material from the library. Shown as a dropdown of the names actually
## in the library file, so a typo is not possible and a renamed material shows
## up as an empty box rather than as a mesh that silently renders untextured.
@export var material_name: String = ""

## Whether this object is allowed an outline. Per-asset, which is the whole
## reason the mask pass exists: a backdrop with an outline reads as a sticker,
## and a character without one disappears into the background.
@export var outlined: bool = true

func _get_property_list() -> Array[Dictionary]:
	# The dropdown is built here rather than with @export_enum because the
	# names come from a JSON file that changes without the script changing.
	var names := Materials.names_on_disk()
	var hint := ",".join(names) if names.size() > 0 else ""
	return [{
		"name": "material_name",
		"type": TYPE_STRING,
		"usage": PROPERTY_USAGE_DEFAULT,
		"hint": PROPERTY_HINT_ENUM_SUGGESTION,
		"hint_string": hint,
	}]

func apply(mats: Materials) -> void:
	## Called by PixelStage once the stage knows its look. Does nothing quietly
	## if the name is empty, so a half-built scene still runs.
	if material_name == "":
		return
	if not mats.names().has(material_name):
		push_warning("PixelMesh '%s': no material '%s' in %s"
			% [name, material_name, Materials.library_path()])
		return
	material_override = mats.get_material(material_name)
	PixelPost.set_outlined(self, outlined)
