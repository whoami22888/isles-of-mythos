class_name IslesQuality
extends RefCounted
## Player-facing graphics quality (Low / High), saved to user://.
## High targets the Galaxy S23 class (60 FPS budget); Low drops grass
## density, soft shadows, glow, MSAA and renders 3D at 75 % scale.

enum Level { LOW, HIGH }

const PATH := "user://isles_settings.cfg"

static func load_level() -> int:
	var forced := OS.get_environment("IOM_QUALITY").to_lower()
	if forced == "low":
		return Level.LOW
	if forced == "high":
		return Level.HIGH
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		return int(cfg.get_value("graphics", "quality", Level.HIGH))
	return Level.HIGH

static func save_level(level: int) -> void:
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	cfg.set_value("graphics", "quality", level)
	cfg.save(PATH)

static func label(level: int) -> String:
	return "HIGH" if level == Level.HIGH else "LOW"
