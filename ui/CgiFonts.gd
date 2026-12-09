class_name CgiFonts
extends RefCounted
## The game's one typeface (user decision): Orbitron, the "CIRCUIT STUDIO" logo
## font (SIL OFL, licence in ui/fonts/). It is a variable font, so every role
## below is a FontVariation of the same file at a different weight.
##   display – logo, banners, big buttons, counters (heaviest)
##   ui      – labels, buttons, body text
##   mono    – read-outs (spec, test log). Orbitron is proportional: align columns
##             with RichTextLabel tables, never with spaces.

const ORBITRON := preload("res://ui/fonts/Orbitron.ttf")

static var _cache: Dictionary = {}  # String -> Font


static func display(weight: int = 900) -> Font:
	return _weighted("w%d" % weight, weight)


static func ui(weight: int = 500) -> Font:
	return _weighted("w%d" % weight, weight)


static func ui_bold() -> Font:
	return ui(700)


static func mono() -> Font:
	return ui(500)


## Bold Orbitron rendered as MSDF so part labels stay crisp at every canvas zoom.
static func world() -> Font:
	if not _cache.has("world"):
		var base := ORBITRON.duplicate() as FontFile
		base.multichannel_signed_distance_field = true
		_cache["world"] = _variation(base, 800)
	return _cache["world"]


static func _weighted(key: String, weight: int) -> Font:
	if not _cache.has(key):
		_cache[key] = _variation(ORBITRON, weight)
	return _cache[key]


static func _variation(file: FontFile, weight: int) -> FontVariation:
	var v := FontVariation.new()
	v.base_font = file
	var tag: int = TextServerManager.get_primary_interface().name_to_tag("wght")
	v.variation_opentype = {tag: weight}
	return v
