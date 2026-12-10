class_name PlacedPart
extends RefCounted
## One part instance on the schematic canvas.

var id: int = -1
var def: PartDef
var pos: Vector2i = Vector2i.ZERO
## Quarter turns clockwise (0..3). Grid y points down, so clockwise maps (x, y) -> (-y, x).
var rotation: int = 0
## Horizontal flip in part-local space, applied before rotation.
var mirrored: bool = false
## Chosen value for value parts (ohms, farads).
var value: float = 0.0
## Terminal name for job inputs/outputs ("A", "B", "Y").
var label: String = ""
## Pre-placed by the job: can't be moved or deleted, not scored.
var fixed: bool = false
## Microcontrollers: the C sketch the chip runs (CCompiler).
var code: String = ""


func _init(p_def: PartDef = null, p_pos: Vector2i = Vector2i.ZERO, p_rotation: int = 0, p_mirrored: bool = false) -> void:
	def = p_def
	pos = p_pos
	rotation = posmod(p_rotation, 4)
	mirrored = p_mirrored
	if def != null and not def.values.is_empty():
		value = def.values[0]


static func transform_offset(offset: Vector2i, rot: int, mirror: bool) -> Vector2i:
	var o := offset
	if mirror:
		o.x = -o.x
	for i in posmod(rot, 4):
		o = Vector2i(-o.y, o.x)
	return o


func get_pin_position(pin: int) -> Vector2i:
	return pos + transform_offset(def.pin_offsets[pin], rotation, mirrored)


func get_pin_positions() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if def == null:
		return out
	for offset: Vector2i in def.pin_offsets:
		out.append(pos + transform_offset(offset, rotation, mirrored))
	return out


## Body footprint on the grid after rotation/mirroring. Edges count as inside (see contains_point).
func get_bounds() -> Rect2i:
	if def == null:
		return Rect2i(pos, Vector2i.ZERO)
	var local := def.get_body()
	var a := pos + transform_offset(local.position, rotation, mirrored)
	var b := pos + transform_offset(local.end, rotation, mirrored)
	return Rect2i(Vector2i(mini(a.x, b.x), mini(a.y, b.y)), (a - b).abs())


func contains_point(p: Vector2i) -> bool:
	var r := get_bounds()
	return p.x >= r.position.x and p.x <= r.end.x and p.y >= r.position.y and p.y <= r.end.y


## Counts toward chips, part count and par. Fixed parts and ground/rail labels don't.
func is_scored() -> bool:
	return not fixed and def != null and not def.is_label()


func to_dict() -> Dictionary:
	return {
		"id": id,
		"part": def.id if def != null else "",
		"pos": [pos.x, pos.y],
		"rot": rotation,
		"mirror": mirrored,
		"value": value,
		"label": label,
		"fixed": fixed,
		"code": code,
	}


static func from_dict(d: Dictionary) -> PlacedPart:
	var part_def := PartLibrary.get_def(str(d.get("part", "")))
	if part_def == null:
		return null
	var p: Array = d.get("pos", [0, 0])
	var part := PlacedPart.new(part_def, Vector2i(int(p[0]), int(p[1])), int(d.get("rot", 0)), bool(d.get("mirror", false)))
	part.id = int(d.get("id", -1))
	part.value = float(d.get("value", part.value))
	part.label = str(d.get("label", ""))
	part.fixed = bool(d.get("fixed", false))
	part.code = str(d.get("code", ""))
	return part
