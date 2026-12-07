class_name ObjectiveTracker
extends Node
## Chapter 1 "Washed Ashore" goal chain. Top mobile survival games always show
## exactly one next goal with live progress (Palmon, Whiteout Survival, LDoE);
## this drives the first 10 minutes: wreck -> bond -> gather -> fire ->
## shelter, then Chapter 2: smoke inland -> Silas -> raft -> privateer hook. Reads state only; never grants
## items, so it is safe in live sessions.

signal completed(step_id: String)

const CHIME := "res://assets/rebuild/audio/impactSoft_medium_001.ogg"
const CHAPTERS := {1: "CHAPTER 1 · WASHED ASHORE", 2: "CHAPTER 2 · THE STRANGER'S FIRE", 3: "CHAPTER 3 · RUN THE BLOCKADE", 4: "CHAPTER 4 · THE OPEN SEA"}
const STEPS := [
	{"id": "wreck", "chapter": 1, "text": "Search the wreckage"},
	{"id": "feed", "chapter": 1, "text": "Feed the injured creature"},
	{"id": "crystal", "chapter": 1, "text": "Open the UTC chest in the wreck"},
	{"id": "wood", "chapter": 1, "text": "Gather wood", "item": "wood", "need": 3},
	{"id": "stone", "chapter": 1, "text": "Gather stone", "item": "stone", "need": 2},
	{"id": "campfire", "chapter": 1, "text": "Build a campfire"},
	{"id": "fibre", "chapter": 1, "text": "Gather fibre", "item": "fibre", "need": 2},
	{"id": "wood2", "chapter": 1, "text": "Gather wood for a shelter", "item": "wood", "need": 6},
	{"id": "lean_to", "chapter": 1, "text": "Build a shelter"},
	{"id": "smoke", "chapter": 2, "text": "Follow the smoke inland"},
	{"id": "talk", "chapter": 2, "text": "Talk to the stranger"},
	{"id": "raft_wood", "chapter": 2, "text": "Gather timber for the raft", "item": "wood", "need": 8},
	{"id": "raft_fibre", "chapter": 2, "text": "Gather fibre for rope", "item": "fibre", "need": 4},
	{"id": "deliver", "chapter": 2, "text": "Bring the raft supplies to Silas"},
	{"id": "launch", "chapter": 3, "text": "Set sail with Silas"},
	{"id": "reef", "chapter": 3, "text": "Sail out past the reef marker"},
	{"id": "privateer", "chapter": 3, "text": "Sink the UTC privateer"},
	{"id": "hook", "chapter": 4, "text": "Chapter 4: the open sea (coming soon)"},
]
## Milestones that make earlier gather goals moot once reached.
const MILESTONES := ["campfire", "lean_to", "deliver"]

var hud: SurvivalHud
var companion: TidePuck
var camp: CampBuilder
var silas: SilasCamp
var crystal: CrystalChoice
## Chapter 3 progress: 0 ashore, 1 sailing, 2 privateer engaged, 3 won.
var sail_progress: Callable
var index := 0
var _audio: AudioStreamPlayer

func _ready() -> void:
	_audio = AudioStreamPlayer.new()
	_audio.stream = load(CHIME)
	_audio.volume_db = -8.0
	_audio.pitch_scale = 1.6
	add_child(_audio)

## Steps back to an uncompleted step (e.g. a crystal choice the server never
## confirmed) so later progress cannot run ahead of it.
func rewind_to(id: String) -> void:
	for i in STEPS.size():
		if STEPS[i]["id"] == id:
			index = mini(index, i)
			return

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
			return silas != null and silas.stage >= SilasCamp.Stage.FOUND
		"talk":
			return silas != null and silas.stage >= SilasCamp.Stage.TALKED
		"deliver":
			return silas != null and silas.stage >= SilasCamp.Stage.DELIVERED
		"crystal":
			return crystal == null or crystal.is_chosen()
		"launch":
			return _sail_stage() >= 1
		"reef":
			return _sail_stage() >= 2
		"privateer":
			return _sail_stage() >= 3
		"hook":
			return false
	if step.has("item"):
		return hud.count(step["item"]) >= need_for(step)
	return false

func _sail_stage() -> int:
	return int(sail_progress.call()) if sail_progress.is_valid() else 0

## Gather target; raft timber follows Silas's price (changed by the crystal choice).
func need_for(step: Dictionary) -> int:
	if silas != null and step.get("id") in ["raft_wood", "raft_fibre"]:
		return int(silas.raft_cost.get(step["item"], step["need"]))
	return int(step.get("need", 0))

## Gathering steps are moot once a later build exists (resources were spent,
## or the camp came from a save/pose), so the tracker never asks for 0/3 wood
## beside a finished campfire.
func _later_built(from: int) -> bool:
	for i in range(from + 1, STEPS.size()):
		var id: String = STEPS[i]["id"]
		if id in MILESTONES and _done(STEPS[i]):
			return true
	return false

func _process(_delta: float) -> void:
	if hud == null:
		return
	# Steps can complete out of order (e.g. wood gathered before the bond).
	# Story choices are never skipped by later builds.
	while index < STEPS.size() and (_done(STEPS[index]) or (STEPS[index]["id"] != "crystal" and _later_built(index))):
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
		text += "  %d/%d" % [mini(hud.count(step["item"]), need_for(step)), need_for(step)]
	hud.objective = text
	var chapter: int = step["chapter"]
	hud.objective_chapter = CHAPTERS.get(chapter, CHAPTERS[4])
	var first := 0
	var count := 0
	for i in STEPS.size():
		if int(STEPS[i]["chapter"]) == chapter:
			if count == 0:
				first = i
			count += 1
	hud.objective_progress = 1.0 if chapter == 4 else float(index - first) / float(maxi(count, 1))
