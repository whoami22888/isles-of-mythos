class_name ObjectiveTracker
extends Node
## Chapter 1 "Washed Ashore" goal chain. Top mobile survival games always show
## exactly one next goal with live progress (Palmon, Whiteout Survival, LDoE);
## this drives the first 10 minutes: wreck -> bond -> gather -> fire ->
## shelter -> the smoke inland (Act 2 hook). Reads state only; never grants
## items, so it is safe in live sessions.

signal completed(step_id: String)

const CHIME := "res://assets/rebuild/audio/impactSoft_medium_001.ogg"
const STEPS := [
	{"id": "wreck", "text": "Search the wreckage"},
	{"id": "feed", "text": "Feed the injured creature"},
	{"id": "wood", "text": "Gather wood", "item": "wood", "need": 3},
	{"id": "stone", "text": "Gather stone", "item": "stone", "need": 2},
	{"id": "campfire", "text": "Build a campfire"},
	{"id": "fibre", "text": "Gather fibre", "item": "fibre", "need": 2},
	{"id": "wood2", "text": "Gather wood for a shelter", "item": "wood", "need": 6},
	{"id": "lean_to", "text": "Build a shelter"},
	{"id": "smoke", "text": "Chapter 2: follow the smoke inland"},
]

var hud: SurvivalHud
var companion: TidePuck
var camp: CampBuilder
var index := 0
var _audio: AudioStreamPlayer

func _ready() -> void:
	_audio = AudioStreamPlayer.new()
	_audio.stream = load(CHIME)
	_audio.volume_db = -8.0
	_audio.pitch_scale = 1.6
	add_child(_audio)

func current() -> Dictionary:
	return STEPS[index] if index < STEPS.size() else {}

func _done(step: Dictionary) -> bool:
	match step["id"]:
		"wreck":
			return companion == null or companion.state != TidePuck.State.TRAPPED
		"feed":
			return companion == null or companion.is_bonded()
		"campfire":
			return camp != null and camp.placed.has("campfire")
		"lean_to":
			return camp != null and camp.placed.has("lean_to")
		"smoke":
			return false
	if step.has("item"):
		return hud.count(step["item"]) >= int(step["need"])
	return false

## Gathering steps are moot once a later build exists (resources were spent,
## or the camp came from a save/pose), so the tracker never asks for 0/3 wood
## beside a finished campfire.
func _later_built(from: int) -> bool:
	for i in range(from + 1, STEPS.size()):
		var id: String = STEPS[i]["id"]
		if (id == "campfire" or id == "lean_to") and _done(STEPS[i]):
			return true
	return false

func _process(_delta: float) -> void:
	if hud == null:
		return
	# Steps can complete out of order (e.g. wood gathered before the bond).
	while index < STEPS.size() and (_done(STEPS[index]) or _later_built(index)):
		completed.emit(STEPS[index]["id"])
		index += 1
		if _audio and index > 0:
			_audio.play()
	var step := current()
	if step.is_empty():
		hud.objective = ""
		return
	var text: String = step["text"]
	if step.has("item"):
		text += "  %d/%d" % [mini(hud.count(step["item"]), int(step["need"])), int(step["need"])]
	hud.objective = text
	hud.objective_progress = float(index) / float(STEPS.size() - 1)
