extends SceneTree
## Standalone test: Godot 4.7.2 --headless --path client-godot
##  --script res://tests/onboarding_sequence_test.gd
## Executes OnboardingSequence instead of matching source text (PR #326 review):
## the four published beats run in order, each needs a player action, and the
## computed total fits the 15-minute cold-open budget.

const EXPECTED_ORDER := ["tutorial_cannon_battle", "scripted_shipwreck", "mythos_rescue", "first_campsite_placement"]

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_test")

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)

func _test() -> void:
	var script = load("res://scripts/onboarding_sequence.gd")
	_check(script != null, "onboarding_sequence.gd must load")
	if script == null:
		_finish()
		return
	var sequence: Node = script.new()
	_check(Array(sequence.phase_ids()) == EXPECTED_ORDER, "beats must be %s, got %s" % [EXPECTED_ORDER, sequence.phase_ids()])
	var summed := 0
	for phase in sequence.phases:
		summed += int(phase["seconds"])
		_check(int(phase["seconds"]) > 0, "%s must have a positive duration" % phase["id"])
		_check(bool(phase.get("requires_action", false)), "%s must require an in-world player action" % phase["id"])
	_check(sequence.total_seconds() == summed, "total_seconds() must sum the phase durations")
	_check(sequence.COLD_OPEN_BUDGET_SECONDS == 900, "cold-open budget must be 15 minutes")
	_check(sequence.is_within_cold_open_budget(), "published beats must fit the 15-minute budget")
	# The budget check must actually evaluate the phases, not return a constant.
	sequence.phases.append({"id": "overrun", "seconds": 900 - summed + 1, "requires_action": true})
	_check(not sequence.is_within_cold_open_budget(), "a sequence over 15 minutes must fail the budget check")
	sequence.free()
	var scene = load("res://scenes/onboarding_sequence.tscn")
	_check(scene != null, "onboarding_sequence.tscn must load")
	if scene != null:
		var node: Node = scene.instantiate()
		_check(node.get_script() == script, "scene root must use onboarding_sequence.gd")
		node.free()
	_finish()

func _finish() -> void:
	if failures.is_empty():
		print("PASS onboarding sequence: four ordered action beats within the 15-minute budget")
		quit(0)
	else:
		for failure in failures:
			push_error("FAIL onboarding sequence: " + failure)
		quit(1)
