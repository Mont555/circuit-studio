class_name PartLibrary
extends RefCounted
## Looks up PartDef resources by id. Loads every .tres in res://data/parts/ once.

const PARTS_DIR := "res://data/parts/"

static var _defs: Dictionary = {}  # String id -> PartDef


static func get_def(part_id: String) -> PartDef:
	_ensure_loaded()
	if not _defs.has(part_id):
		push_error("PartLibrary: unknown part id '%s'" % part_id)
		return null
	return _defs[part_id] as PartDef


static func has_def(part_id: String) -> bool:
	_ensure_loaded()
	return _defs.has(part_id)


static func all_defs() -> Array[PartDef]:
	_ensure_loaded()
	var out: Array[PartDef] = []
	for def: PartDef in _defs.values():
		out.append(def)
	return out


static func _ensure_loaded() -> void:
	if not _defs.is_empty():
		return
	# list_directory() also resolves .remap files in exported builds.
	for file: String in ResourceLoader.list_directory(PARTS_DIR):
		if not (file.ends_with(".tres") or file.ends_with(".res")):
			continue
		var def := load(PARTS_DIR + file) as PartDef
		if def == null or def.id == "":
			push_error("PartLibrary: %s is not a valid PartDef" % file)
			continue
		_defs[def.id] = def
