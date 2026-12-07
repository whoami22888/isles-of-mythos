extends SceneTree
## Real-render lineup of the pirate cast on the survival beach (not a CI gate).
## IOM_CAST_SHOT=/absolute/path.png  IOM_CAST_CLIP=Idle|Walk|Sword_Slash|Wave
## IOM_CAST_SEQ=<count>:<every> also saves path_0..n.png (motion evidence;
## run with --fixed-fps 24 so each frame is 1/24 s of animation).
func _init() -> void:
	call_deferred("run")

func run() -> void:
	var output := OS.get_environment("IOM_CAST_SHOT")
	if output.is_empty():
		output = "user://cast.png"
	var clip := OS.get_environment("IOM_CAST_CLIP")
	var scene: Node3D = load("res://gameplay/survival/survival_island.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	for _i in 6:
		await process_frame
	scene.capture_pose(OS.get_environment("IOM_CAST_POSE") if not OS.get_environment("IOM_CAST_POSE").is_empty() else "camp_dusk")
	scene.hud.visible = false
	await process_frame
	var cam := root.get_viewport().get_camera_3d()
	var fwd := -cam.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var roles := ["crew_bosun", "crew_gunner", "silas", "utc_officer", "utc_marine", "utc_gunner"]
	var centre: Vector3 = scene.player.global_position + fwd * 0.6
	for i in roles.size():
		var actor := IslesPirateCast.spawn(roles[i])
		scene.add_child(actor)
		var p := centre + right * ((i - 2.5) * 0.95)
		p.y = scene.bay.terrain_height_at(p.x, p.z)
		actor.global_position = p
		actor.look_at(Vector3(p.x - fwd.x, p.y, p.z - fwd.z), Vector3.UP, true)
		IslesArtDirection.apply(actor, -IslesArtDirection.sun_rays())
		IslesLook.add_outline(actor)
		if not clip.is_empty():
			var anim := IslesPirateCast.find_player(actor)
			if anim and anim.has_animation(clip):
				anim.play(clip)
	var shot := Camera3D.new()
	scene.add_child(shot)
	shot.fov = 42.0
	var eye := cam.global_position - fwd * 1.2 + Vector3(0, 0.15, 0)
	shot.global_position = eye
	shot.look_at(centre + Vector3(0, scene.bay.terrain_height_at(centre.x, centre.z) - centre.y + 0.85, 0))
	shot.make_current()
	scene.player.visible = false
	for _i in (2 if not OS.get_environment("IOM_CAST_SEQ").is_empty() else 30):
		await process_frame
		await RenderingServer.frame_post_draw
	var seq := OS.get_environment("IOM_CAST_SEQ")
	if not seq.is_empty():
		var parts := seq.split(":")
		for k in int(parts[0]):
			for _f in int(parts[1]):
				await process_frame
				await RenderingServer.frame_post_draw
			root.get_viewport().get_texture().get_image().save_png(output.trim_suffix(".png") + "_%04d.png" % k)
	var image := root.get_viewport().get_texture().get_image()
	image.save_png(output)
	print("CAST_CAPTURE ", output)
	quit(0)
