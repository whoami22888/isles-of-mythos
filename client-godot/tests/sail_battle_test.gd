extends SceneTree
## Chapter 3: SAIL starts the sea scene; passing the reef engages the
## privateer; broadsides only fire when loaded, only hit when the balls reach
## the hull; sinking the privateer completes the chapter and pays free
## rewards; losing never costs anything (hulls reset).
func _initialize() -> void:
	OS.set_environment("IOM_RETENTION_SAVE", "user://test_retention_%d.cfg" % Time.get_ticks_usec())
	OS.set_environment("IOM_STORE_SAVE", "user://test_store_%d.cfg" % Time.get_ticks_usec())
	var failures: Array[String] = []
	var scene = (load("res://gameplay/survival/survival_island.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await create_timer(0.3).timeout
	var hud: SurvivalHud = scene.hud
	scene.companion.interact()
	scene.companion.interact()
	scene.crystal.choose("keep")
	hud.set_count("wood", 9)
	hud.set_count("stone", 2)
	hud.set_count("fibre", 2)
	scene.camp.try_build()
	scene.camp.try_build()
	var silas: SilasCamp = scene.silas_camp
	silas.reveal()
	silas._set_stage(SilasCamp.Stage.DELIVERED)
	await create_timer(0.2).timeout
	if not hud.objective.begins_with("Set sail"):
		failures.append("goal is set sail (got '%s')" % hud.objective)
	scene.player.global_position = silas.silas.global_position + Vector3(0, 0, -1.5)
	if not silas.can_interact() or silas.interaction_label() != "SAIL":
		failures.append("SAIL offered by Silas")
	silas.interact()
	await create_timer(0.2).timeout
	var sail: SailBattle = scene.sail
	if sail == null or not hud.sailing or scene.player.visible:
		failures.append("sailing mode starts")
		_finish(failures)
		return
	if not hud.objective.begins_with("Sail out past the reef"):
		failures.append("goal is the reef (got '%s')" % hud.objective)
	if sail.fire("starboard"):
		failures.append("cannot fire before the fight")
	# Sail to the reef marker.
	sail.player_ship.global_position = sail._buoy.global_position + Vector3(4, 0, 0)
	await create_timer(0.2).timeout
	if sail.stage != SailBattle.Stage.FIGHT or not hud.objective.begins_with("Sink the UTC privateer"):
		failures.append("reef engages the privateer (stage %d, '%s')" % [sail.stage, hud.objective])
	# Broadside out of arc: balls fly but miss (no damage).
	sail.debug_engage(30.0)
	sail.enemy.global_position += sail.forward_of(sail.player_ship) * 200.0
	sail.set_process(false)
	if sail.in_arc("starboard"):
		failures.append("enemy far ahead is not in the starboard arc")
	sail.fire("port")
	for i in 120:
		sail._update_balls(1.0 / 30.0)
	if sail.enemy_hull != SailBattle.HULL:
		failures.append("a broadside into empty sea does no damage")
	if sail.fire("port"):
		failures.append("reload blocks a second port broadside")
	# Abeam at 30 m: the starboard broadside lands.
	sail.debug_engage(30.0)
	if not sail.in_arc("starboard") or sail.in_arc("port"):
		failures.append("abeam to starboard is in arc (and not to port)")
	var hits := 0
	# Four volleys (12 balls) cannot sink her (12 x 7 < 100).
	for volley in 4:
		sail.reload["starboard"] = 0.0
		sail.fire("starboard")
		for i in 120:
			sail._update_balls(1.0 / 30.0)
		hits = sail.hits_landed
	if hits < 6:
		failures.append("abeam broadsides land most balls (%d hits / %d)" % [hits, 12])
	if sail.enemy_hull != SailBattle.HULL - hits * SailBattle.DAMAGE_TO_ENEMY:
		failures.append("hits damage the privateer (%.0f)" % sail.enemy_hull)
	# Losing costs nothing.
	var gold_before: int = scene.store.gold
	sail.hull = 1.0
	sail._impact(sail.player_ship, sail.player_ship.global_position, false)
	if sail.hull != SailBattle.HULL or sail.enemy_hull != SailBattle.HULL:
		failures.append("a lost fight resets both hulls")
	if scene.store.gold != gold_before:
		failures.append("losing costs nothing")
	# A lethal ball processed first must not break the rest of the loop.
	sail.hull = SailBattle.DAMAGE_TO_PLAYER
	for k in 3:
		var ball := Node3D.new()
		sail.add_child(ball)
		ball.global_position = sail.player_ship.global_position + Vector3(0, 1.5, 0)
		sail._balls.append({"node": ball, "vel": Vector3.ZERO, "player": false})
	sail._update_balls(0.001)
	if not sail._balls.is_empty() or sail.hull != SailBattle.HULL:
		failures.append("lethal hit mid-volley resets cleanly (balls %d, hull %.0f)" % [sail._balls.size(), sail.hull])
	# Win.
	sail.set_process(true)
	sail.enemy_hull = SailBattle.DAMAGE_TO_ENEMY
	sail._impact(sail.enemy, sail.enemy.global_position, true)
	await create_timer(3.4).timeout
	if scene.chapter3 != 3 or not hud.objective.begins_with("Open the message in a bottle"):
		failures.append("sinking completes Chapter 3 and opens Chapter 4 (stage %d, '%s')" % [scene.chapter3, hud.objective])
	if scene.store.gold - gold_before != 300:
		failures.append("victory pays 300 gold offline (got %d)" % (scene.store.gold - gold_before))
	scene.end_sailing()
	await process_frame
	if hud.sailing or not scene.player.visible or scene.sail != null:
		failures.append("back ashore after the battle")
	# Replay after the chapter: no second payout, still sails home by itself.
	scene.start_sailing()
	await process_frame
	var gold_after: int = scene.store.gold
	scene._on_sail_finished(true)
	scene._on_sail_finished(true)
	await create_timer(7.4).timeout
	if scene.sail != null or hud.sailing:
		failures.append("a replayed win still returns ashore")
	if scene.store.gold != gold_after:
		failures.append("the victory pays only once")
	_finish(failures)

func _finish(failures: Array[String]) -> void:
	if failures.is_empty():
		print("SAIL_BATTLE_TEST PASS")
		quit(0)
	else:
		for f in failures:
			print("SAIL_BATTLE_TEST FAIL ", f)
		quit(1)
