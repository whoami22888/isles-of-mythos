extends SceneTree
## Headless regression for the rebuilt intro: the crew are rigged UMC humans
## that walk deck routes and work stations, and the Leviathan is tentacles.

func _init() -> void:
	call_deferred("run")

func run() -> void:
	var battle: Node = load("res://gameplay/opening_battle.tscn").instantiate()
	root.add_child(battle)
	await process_frame
	var crew: Array = battle._crew
	var ok := crew.size() >= 6
	var start := {}
	for actor in crew:
		start[actor] = actor.position
	var clips := {}
	var t := 0.0
	while t < 6.0:
		await create_timer(0.1).timeout
		t += 0.1
		for actor in crew:
			var rig: AnimationPlayer = battle._find_player(actor)
			if rig:
				clips[rig.current_animation] = true
	var moved := 0
	for actor in crew:
		if actor.position.distance_to(start[actor]) > 0.3:
			moved += 1
	var tentacles: int = battle._leviathan.get_child_count() if battle._leviathan else 0
	if not ok or moved < 3 or not clips.has("Walk") or tentacles < 4:
		push_error("opening crew test failed: crew=%d moved=%d clips=%s tentacles=%d" % [crew.size(), moved, clips.keys(), tentacles])
		quit(1)
		return
	print("OPENING_CREW_TEST PASS crew=%d moved=%d clips=%s tentacles=%d" % [crew.size(), moved, clips.keys(), tentacles])
	quit(0)
