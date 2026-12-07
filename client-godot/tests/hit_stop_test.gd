extends SceneTree
## IslesArtDirection.hit_stop is fire-and-forget: the slow-down applies
## immediately and restores after ~33 ms real time, without awaiting.
func _initialize() -> void:
	IslesArtDirection.hit_stop(self)
	var during := Engine.time_scale
	await create_timer(0.2, true, false, true).timeout
	var after := Engine.time_scale
	if is_equal_approx(during, 0.02) and is_equal_approx(after, 1.0):
		print("HIT_STOP_TEST PASS during=%s after=%s" % [during, after])
		quit(0)
	else:
		print("HIT_STOP_TEST FAIL during=%s after=%s" % [during, after])
		quit(1)
