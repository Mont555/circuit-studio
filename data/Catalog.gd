class_name Catalog
extends RefCounted
## Loads the game's content resources (Gadgets, consumables) once. Parts have their
## own PartLibrary; jobs are generated (run/JobGenerator.gd). `jobs(dir)` loads
## hand-made JobDefs (the test fixtures in res://tests/fixtures/jobs/).

const GADGETS_DIR := "res://data/gadgets/"
const CONSUMABLES_DIR := "res://data/consumables/"
const LESSONS_DIR := "res://data/lessons/"

static var _cache: Dictionary = {}  # dir -> Array[Resource]


## Every JobDef in `dir`, sorted by tier, then bosses last, then id.
static func jobs(dir: String) -> Array[JobDef]:
	var out: Array[JobDef] = []
	for r: Resource in _load(dir):
		if r is JobDef:
			out.append(r as JobDef)
	out.sort_custom(func(a: JobDef, b: JobDef) -> bool:
		if a.tier != b.tier:
			return a.tier < b.tier
		if a.is_boss != b.is_boss:
			return b.is_boss
		return a.id < b.id)
	return out


static func gadgets() -> Array[GadgetDef]:
	var out: Array[GadgetDef] = []
	for r: Resource in _load(GADGETS_DIR):
		if r is GadgetDef:
			out.append(r as GadgetDef)
	out.sort_custom(func(a: GadgetDef, b: GadgetDef) -> bool: return a.id < b.id)
	return out


static func consumables() -> Array[ConsumableDef]:
	var out: Array[ConsumableDef] = []
	for r: Resource in _load(CONSUMABLES_DIR):
		if r is ConsumableDef:
			out.append(r as ConsumableDef)
	out.sort_custom(func(a: ConsumableDef, b: ConsumableDef) -> bool: return a.id < b.id)
	return out


## Tutorial lessons, by workshop (RunState.MODES order), then their `order`.
static func lessons() -> Array[LessonDef]:
	var out: Array[LessonDef] = []
	for r: Resource in _load(LESSONS_DIR):
		if r is LessonDef:
			out.append(r as LessonDef)
	out.sort_custom(func(a: LessonDef, b: LessonDef) -> bool:
		var ma := RunState.MODES.find(a.mode)
		var mb := RunState.MODES.find(b.mode)
		if ma != mb:
			return ma < mb
		return a.order < b.order)
	return out


static func _load(dir: String) -> Array:
	if _cache.has(dir):
		return _cache[dir]
	var out: Array = []
	# list_directory() also resolves .remap files in exported builds.
	for file: String in ResourceLoader.list_directory(dir):
		if file.ends_with(".tres") or file.ends_with(".res"):
			var r := load(dir + file)
			if r != null:
				out.append(r)
	_cache[dir] = out
	return out