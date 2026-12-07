extends SceneTree
## Real-render capture of the survival foundation (not a CI gate).
## IOM_SURVIVAL_POSE=fp_beach|fp_under_tree|tp_under_tree|tp_beach|harvest|harvest_drops
## IOM_SURVIVAL_SHOT=/absolute/path.png

func _init() -> void:
	call_deferred("run")

func run() -> void:
	var pose := OS.get_environment("IOM_SURVIVAL_POSE")
	if pose.is_empty():
		pose = "fp_beach"
	var output := OS.get_environment("IOM_SURVIVAL_SHOT")
	if output.is_empty():
		output = "user://survival.png"
	var scene: Node3D = load("res://gameplay/survival/survival_island.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	for _i in 6:
		await process_frame
	var base_pose := pose.trim_suffix("_drops").trim_suffix("_hit")
	if pose.begins_with("harvest"):
		scene.harvest.auto_work = false
	scene.capture_pose(base_pose)
	# IOM_SURVIVAL_SETTLE=<frames> lets particles (smoke columns) build up.
	var settle_env := OS.get_environment("IOM_SURVIVAL_SETTLE")
	var settle_frames := 10 if settle_env.is_empty() else maxi(1, int(settle_env))
	for _i in settle_frames:
		await process_frame
		await RenderingServer.frame_post_draw
	if pose.begins_with("harvest"):
		var harvest = scene.harvest
		var hits := 1 if pose.ends_with("_hit") else (12 if pose.ends_with("_drops") else 2)
		for _h in hits:
			harvest.force_swing()
			for _f in 3:
				await process_frame
		var settle := 4 if pose.ends_with("_hit") else (34 if pose.ends_with("_drops") else 8)
		for _i in settle:
			await process_frame
			await RenderingServer.frame_post_draw
	# IOM_SURVIVAL_SEQ=<count>:<every> saves a motion sequence path_0..n.png.
	var seq := OS.get_environment("IOM_SURVIVAL_SEQ")
	if not seq.is_empty():
		var parts := seq.split(":")
		for k in int(parts[0]):
			for _f in int(parts[1]):
				await process_frame
				await RenderingServer.frame_post_draw
			root.get_viewport().get_texture().get_image().save_png(output.trim_suffix(".png") + "_%d.png" % k)
	var image: Image = root.get_viewport().get_texture().get_image()
	if image == null or image.is_empty():
		push_error("Survival capture produced an empty image")
		quit(1)
		return
	if image.save_png(output) != OK:
		push_error("Survival capture could not be saved")
		quit(1)
		return
	print("SURVIVAL_CAPTURE pose=%s path=%s" % [pose, output])
	quit(0)
