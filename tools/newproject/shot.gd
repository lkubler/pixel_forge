extends Node
## The whole game: wait for the stage to settle, save the frame, quit.
##
## Everything else in this project is one PixelStage and two meshes with a
## material NAME each. If this produces a palette-exact frame with outlines on
## it, the addon is self-contained.

func _ready() -> void:
	var out := "/tmp/pf_newproject.png"
	for a in OS.get_cmdline_user_args():
		if not a.begins_with("--"):
			out = a
	var stage: PixelStage = $PixelStage
	# Two frames: one for the SubViewport to render, one for the post pass to
	# see a finished screen copy.
	for i in 3:
		await get_tree().process_frame
	stage.shot().save_png(out)
	print("[newproject] %s  %dx%d" % [out, stage.frame.x, stage.frame.y])
	get_tree().quit()
