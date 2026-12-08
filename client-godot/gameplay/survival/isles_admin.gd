class_name IslesAdmin
extends RefCounted
## In-game admin session (set by the boot screen after a separate admin
## sign-in). Holds the admin-scoped token in memory only; the remembered-device
## token lives in the encrypted session file, never the admin password unless
## the admin turns on "Remember password".

static var access_token := ""
static var base_url := ""
static var user_id := ""
static var username := ""

## Story order on the server (CHAPTER_STEPS) and where each chapter begins.
const STORY := ["wreck", "feed", "crystal", "campfire", "lean_to", "smoke", "talk", "deliver", "launch", "reef", "privateer",
	"bottle", "rescue_first", "dock", "castaways", "gull_rock", "muster", "watchtower"]
## Chapter N starts after this step ("" = the very start).
const CHAPTER_STARTS := {1: "", 2: "lean_to", 3: "deliver", 4: "privateer", 5: "watchtower"}

static func active() -> bool:
	return not access_token.is_empty() and not base_url.is_empty() and not user_id.is_empty()

static func begin(base: String, token: String, id: String, name: String) -> void:
	base_url = base.trim_suffix("/")
	access_token = token
	user_id = id
	username = name

static func end() -> void:
	access_token = ""
	base_url = ""
	user_id = ""
	username = ""

## Last completed step for a set of done steps ("" when none).
static func position_of(done: Array) -> String:
	var last := ""
	for step in STORY:
		if step in done:
			last = step
		else:
			break
	return last

## Step to set for one move back / forward from `current` ("" = start).
static func step_back(current: String) -> String:
	var i := STORY.find(current)
	return "" if i <= 0 else str(STORY[i - 1])

static func step_forward(current: String) -> String:
	var i := STORY.find(current)
	return str(STORY[mini(i + 1, STORY.size() - 1)])
