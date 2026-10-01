@tool
extends EditorPlugin
## Enabling the addon checks the project settings that the look depends on.
##
## There is no node to register here -- PixelStage, PixelMesh and the rest
## carry `class_name`, so Godot already lists them in Add Node. What this
## plugin is actually for is the settings, because every one of them is a
## default that is RIGHT for an ordinary 3D game and wrong for this one, and
## every one of them fails by making the picture slightly soft rather than by
## reporting anything.
##
## Checked rather than silently applied: these are project-wide and somebody
## may have changed one on purpose. The warning says the value and why.

const REQUIRED := {
	"rendering/renderer/rendering_method": {
		"want": "forward_plus",
		"why": "the outline pass reads hint_normal_roughness_texture, which does not COMPILE under Mobile or Compatibility. See docs/web-export.md before changing this.",
	},
	"rendering/anti_aliasing/quality/msaa_3d": {
		"want": 0,
		"why": "MSAA averages neighbouring samples, and averaging neighbours is the one thing a pixel must never do.",
	},
	"rendering/anti_aliasing/quality/screen_space_aa": {
		"want": 0,
		"why": "screen-space AA softens every edge the outline pass just drew.",
	},
	"rendering/anti_aliasing/quality/use_taa": {
		"want": false,
		"why": "TAA blends across frames, which turns a stepped 12fps animation into a smear.",
	},
	"rendering/textures/canvas_textures/default_texture_filter": {
		"want": 0,
		"why": "the blit to the window must be nearest-neighbour, or the upscale interpolates the pixels it is magnifying.",
	},
	"rendering/scaling_3d/mode": {
		"want": 0,
		"why": "any 3D scaling mode resamples the frame after the look has been applied.",
	},
	"display/window/stretch/mode": {
		"want": "disabled",
		"why": "stretch mode \"viewport\" hands the scaling to the engine, and then there is nowhere to apply the sub-pixel offset that makes camera motion smooth. PixelStage owns the blit on purpose.",
	},
}

func _enter_tree() -> void:
	var wrong := check_settings()
	if wrong.is_empty():
		print("[pixel_forge] project settings are correct for the look.")
		return
	push_warning("[pixel_forge] %d project setting(s) will spoil the look; see the output log." % wrong.size())
	print("[pixel_forge] these project settings will spoil the look:")
	for w in wrong:
		print("  %s\n    is %s, wants %s\n    %s" % [w.setting, w.have, w.want, w.why])
	print("  Call `EditorInterface.get_editor_main_screen()` -- or just set them in Project Settings.")

static func check_settings() -> Array[Dictionary]:
	## Returns one entry per setting that is not what the look needs. Static so
	## a headless check can call it without an editor.
	var out: Array[Dictionary] = []
	for setting in REQUIRED:
		var spec: Dictionary = REQUIRED[setting]
		var have = ProjectSettings.get_setting(setting, null)
		# A setting left at its engine default is absent from project.godot and
		# reads back as null. That is not "correct by default" -- the defaults
		# are what this list exists to disagree with -- but it is also not
		# something to warn about when the default already matches.
		if have == null:
			continue
		if have != spec["want"]:
			out.append({
				"setting": setting,
				"have": str(have),
				"want": str(spec["want"]),
				"why": spec["why"],
			})
	return out
