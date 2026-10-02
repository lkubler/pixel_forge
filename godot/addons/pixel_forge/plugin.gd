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
		# get_setting returns the ENGINE DEFAULT for a built-in setting that is
		# absent from project.godot -- never null. Probed on 4.7.2 in a project
		# with no [rendering] block at all: every one of these seven came back
		# with a real value.
		#
		# There used to be an `if have == null: continue` here, with a comment
		# saying an absent setting reads back as null and should be skipped
		# because the default already matches. Both halves were wrong. The
		# branch could not fire, and if it ever had it would have hidden the
		# one setting on this list whose engine default is NOT what the look
		# needs: default_texture_filter ships as 1, linear, and wants 0. So the
		# check was right by accident, resting on a comment that invited
		# somebody to make it wrong on purpose.
		var have = ProjectSettings.get_setting(setting)
		if have != spec["want"]:
			out.append({
				"setting": setting,
				"have": str(have),
				"want": str(spec["want"]),
				"why": spec["why"],
			})
	return out
