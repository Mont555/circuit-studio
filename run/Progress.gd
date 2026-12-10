class_name Progress
extends RefCounted
## Unlocks kept between runs (user://progress.cfg).
## Analog mode unlocks by winning a Digital run (user decision). For testing, debug
## builds (running from the editor) have every mode unlocked.

const PATH := "user://progress.cfg"
## Mode -> the mode whose win unlocks it.
const UNLOCKED_BY := {"analog": "digital", "hybrid": "analog", "embedded": "hybrid"}
## Old mode ids still counted as wins of the new one (Digital was called Logic).
const LEGACY_IDS := {"digital": ["logic"]}

## Tests set this to check the real rules; null = OS.is_debug_build().
static var debug_override: Variant = null
static var _path := PATH


static func is_unlocked(mode: String) -> bool:
	if not UNLOCKED_BY.has(mode):
		return true
	var debug: bool = OS.is_debug_build() if debug_override == null else bool(debug_override)
	return debug or has_won(str(UNLOCKED_BY[mode]))


## True if unlocked only because this is a debug build.
static func is_debug_unlock(mode: String) -> bool:
	return UNLOCKED_BY.has(mode) and is_unlocked(mode) and not has_won(str(UNLOCKED_BY[mode]))


static func has_won(mode: String) -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(_path) != OK:
		return false
	for id: String in [mode] + (LEGACY_IDS.get(mode, []) as Array):
		if bool(cfg.get_value("wins", id, false)):
			return true
	return false


## Records a won run. Returns the modes this newly unlocked.
static func record_win(mode: String) -> Array[String]:
	var before: Dictionary = {}
	for m: String in UNLOCKED_BY:
		before[m] = has_won(str(UNLOCKED_BY[m]))
	var cfg := ConfigFile.new()
	cfg.load(_path)
	cfg.set_value("wins", mode, true)
	cfg.save(_path)
	var out: Array[String] = []
	for m: String in UNLOCKED_BY:
		if not before[m] and has_won(str(UNLOCKED_BY[m])):
			out.append(m)
	return out


## Tutorial lessons finished (lesson id), kept like the wins.
static func lesson_done(id: String) -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(_path) != OK:
		return false
	return bool(cfg.get_value("lessons", id, false))


static func record_lesson(id: String) -> void:
	var cfg := ConfigFile.new()
	cfg.load(_path)
	cfg.set_value("lessons", id, true)
	cfg.save(_path)


## Tests: use another file.
static func use_path(path: String) -> void:
	_path = path