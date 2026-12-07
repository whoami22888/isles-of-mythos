extends SceneTree
## Dev preview: lines up candidate models on the bay beach under the game's
## lighting. IOM_LINEUP="path@height,path@height" IOM_LINEUP_SHOT=/abs.png
## Optional IOM_LINEUP_CAM="x,y,z" camera offset from the row centre.

func _init() -> void:
	call_deferred("run")

func run() -> void:
	var bay: Node3D = load("res://scenes/realistic_coastal_slice.tscn").instantiate()
	root.add_child(bay)
	var grove := bay.get_node_or_null("TropicalBayDressing")
	if grove:
		grove.visible = false
	var ship = bay.get("ship_focal")
	if ship is Node3D:
		(ship as Node3D).visible = false
	for _i in 3:
		await process_frame
	var entries := OS.get_environment("IOM_LINEUP").split(",", false)
	var x := -float(entries.size() - 1) * 2.2
	var row_z := 4.0
	var tallest := 1.0
	for entry in entries:
		var parts := entry.split("@")
		var model: Node3D = (load(parts[0]) as PackedScene).instantiate()
		var height := float(parts[1]) if parts.size() > 1 else 2.0
		tallest = maxf(tallest, height)
		var holder := Node3D.new()
		bay.add_child(holder)
		holder.add_child(model)
		var aabb := _aabb(model, Transform3D.IDENTITY)
		var s := height / maxf(aabb.size.y, 0.01)
		model.scale = Vector3.ONE * s
		holder.position = Vector3(x, bay.terrain_height_at(x, row_z), row_z)
		holder.rotation.y = PI
		var anim := _anim(model)
		if anim:
			var clips := OS.get_environment("IOM_LINEUP_CLIP")
			if not clips.is_empty() and anim.has_animation(clips):
				anim.play(clips)
				anim.seek(0.4, true)
		x += 4.4
	var cam := Camera3D.new()
	bay.add_child(cam)
	var offset := Vector3(0, tallest * 0.55, -tallest * 1.25 - 4.0)
	var custom := OS.get_environment("IOM_LINEUP_CAM")
	if not custom.is_empty():
		var p := custom.split_floats(",")
		offset = Vector3(p[0], p[1], p[2])
	cam.position = Vector3(0, bay.terrain_height_at(0, row_z), row_z) + offset
	cam.fov = 60
	cam.look_at(Vector3(0, bay.terrain_height_at(0, row_z) + tallest * 0.45, row_z))
	cam.current = true
	for _i in 8:
		await process_frame
		await RenderingServer.frame_post_draw
	var image := root.get_viewport().get_texture().get_image()
	image.save_png(OS.get_environment("IOM_LINEUP_SHOT"))
	print("LINEUP_DONE")
	quit(0)

func _anim(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var f := _anim(c)
		if f:
			return f
	return null

func _aabb(node: Node, xform: Transform3D) -> AABB:
	var result := AABB()
	var first := true
	var local := xform
	if node is Node3D:
		local = xform * (node as Node3D).transform
	if node is VisualInstance3D:
		result = local * (node as VisualInstance3D).get_aabb()
		first = false
	for child in node.get_children():
		var sub := _aabb(child, local)
		if sub.size == Vector3.ZERO:
			continue
		result = sub if first else result.merge(sub)
		first = false
	return result
