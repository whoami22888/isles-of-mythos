class_name CanopyFader
extends Node
## Owner spec (Nov 2026): "when the player walks under trees the canopy fades
## so they stay visible". Every HarvestNode tree registers its leaf meshes in
## the "canopy" group. When the camera (third person) or the player's head
## (first person) is inside a canopy's footprint and below its top, those
## leaves fade so the view under the trees stays open. Uses
## GeometryInstance3D.transparency, which needs no material duplication.

var player: SurvivalPlayer
## Fade amount when the camera is under a canopy (0 = opaque, 1 = invisible).
const UNDER_FADE_THIRD_PERSON := 0.78
const UNDER_FADE_FIRST_PERSON := 0.45
const FADE_SPEED := 4.0
var _levels: Dictionary = {}
var under_canopy := false

func _process(delta: float) -> void:
	if player == null or player.camera == null:
		return
	var eye := player.camera.global_position
	var feet := player.global_position
	under_canopy = false
	for node in get_tree().get_nodes_in_group("canopy"):
		if not (node is HarvestNode):
			continue
		var tree := node as HarvestNode
		if not tree.alive or tree.canopy_meshes.is_empty():
			continue
		var target := 0.0
		var centre := Vector2(tree.global_position.x, tree.global_position.z)
		var radius := tree.canopy_radius
		var top := tree.global_position.y + tree.canopy_height
		var eye_inside := centre.distance_to(Vector2(eye.x, eye.z)) < radius and eye.y < top
		var feet_inside := centre.distance_to(Vector2(feet.x, feet.z)) < radius * 0.9
		if eye_inside or feet_inside:
			under_canopy = true
			target = UNDER_FADE_FIRST_PERSON if player.first_person else UNDER_FADE_THIRD_PERSON
		elif not player.first_person:
			# Third person: also thin leaves sitting between camera and player.
			if _segment_hits(Vector2(eye.x, eye.z), Vector2(feet.x, feet.z), centre, radius * 0.8):
				target = 0.55
		var level: float = _levels.get(tree.get_instance_id(), 0.0)
		level = move_toward(level, target, delta * FADE_SPEED)
		_levels[tree.get_instance_id()] = level
		for mesh in tree.canopy_meshes:
			if is_instance_valid(mesh):
				mesh.transparency = level

func _segment_hits(a: Vector2, b: Vector2, centre: Vector2, radius: float) -> bool:
	var ab := b - a
	var t := clampf((centre - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return (a + ab * t).distance_to(centre) < radius

## Test hook: settle immediately (screenshots / unit tests).
func settle() -> void:
	for i in 30:
		_process(0.1)
