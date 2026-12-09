class_name Schematic
extends RefCounted
## Parts + wires on the snap grid. Serialisable with to_dict()/from_dict().

const FORMAT_VERSION := 1

var parts: Array[PlacedPart] = []
var wires: Array[Wire] = []
var _next_id: int = 1


func add_part(def: PartDef, pos: Vector2i, rotation: int = 0, mirrored: bool = false) -> PlacedPart:
	var part := PlacedPart.new(def, pos, rotation, mirrored)
	part.id = _take_id()
	parts.append(part)
	return part


func add_part_by_id(part_id: String, pos: Vector2i, rotation: int = 0, mirrored: bool = false) -> PlacedPart:
	return add_part(PartLibrary.get_def(part_id), pos, rotation, mirrored)


## points: any Array of Vector2i (typed or untyped).
func add_wire(points: Array) -> Wire:
	var wire := Wire.new(points)
	wire.id = _take_id()
	wires.append(wire)
	return wire


func remove_part(part: PlacedPart) -> bool:
	if part == null or part.fixed:
		return false
	var i := parts.find(part)
	if i < 0:
		return false
	parts.remove_at(i)
	return true


func remove_wire(wire: Wire) -> bool:
	var i := wires.find(wire)
	if i < 0:
		return false
	wires.remove_at(i)
	return true


func get_part(part_id: int) -> PlacedPart:
	for part: PlacedPart in parts:
		if part.id == part_id:
			return part
	return null


func find_part_by_label(label: String) -> PlacedPart:
	for part: PlacedPart in parts:
		if part.label == label:
			return part
	return null


func get_wire(wire_id: int) -> Wire:
	for wire: Wire in wires:
		if wire.id == wire_id:
			return wire
	return null


# --- Hit testing (grid points) ----------------------------------------------

## Topmost (last placed) part whose body contains p, or null.
func part_at(p: Vector2i) -> PlacedPart:
	for i in range(parts.size() - 1, -1, -1):
		if parts[i].contains_point(p):
			return parts[i]
	return null


## {"part": PlacedPart, "pin": int} for a pin exactly at p, or {}.
func pin_at(p: Vector2i) -> Dictionary:
	for i in range(parts.size() - 1, -1, -1):
		var pins := parts[i].get_pin_positions()
		for k in pins.size():
			if pins[k] == p:
				return {"part": parts[i], "pin": k}
	return {}


## Topmost wire passing through p (ends, corners or segment interior), or null.
func wire_at(p: Vector2i) -> Wire:
	for i in range(wires.size() - 1, -1, -1):
		if wires[i].has_point_on(p):
			return wires[i]
	return null


func is_wire_point(p: Vector2i) -> bool:
	return wire_at(p) != null


## Parts whose whole body lies inside r (edges inclusive).
func parts_in_rect(r: Rect2i) -> Array[PlacedPart]:
	var out: Array[PlacedPart] = []
	for part: PlacedPart in parts:
		var b := part.get_bounds()
		if _rect_has(r, b.position) and _rect_has(r, b.end):
			out.append(part)
	return out


## Wires whose every point lies inside r (edges inclusive).
func wires_in_rect(r: Rect2i) -> Array[Wire]:
	var out: Array[Wire] = []
	for wire: Wire in wires:
		var inside := not wire.points.is_empty()
		for p: Vector2i in wire.points:
			if not _rect_has(r, p):
				inside = false
				break
		if inside:
			out.append(wire)
	return out


static func _rect_has(r: Rect2i, p: Vector2i) -> bool:
	return p.x >= r.position.x and p.x <= r.end.x and p.y >= r.position.y and p.y <= r.end.y


## Parts that score chips and count toward par.
func scored_parts() -> Array[PlacedPart]:
	var out: Array[PlacedPart] = []
	for part: PlacedPart in parts:
		if part.is_scored():
			out.append(part)
	return out


func to_dict() -> Dictionary:
	var p: Array = []
	for part: PlacedPart in parts:
		p.append(part.to_dict())
	var w: Array = []
	for wire: Wire in wires:
		w.append(wire.to_dict())
	return {"version": FORMAT_VERSION, "next_id": _next_id, "parts": p, "wires": w}


static func from_dict(d: Dictionary) -> Schematic:
	var sch := Schematic.new()
	var max_id := 0
	for pd: Dictionary in d.get("parts", []):
		var part := PlacedPart.from_dict(pd)
		if part != null:
			sch.parts.append(part)
			max_id = maxi(max_id, part.id)
	for wd: Dictionary in d.get("wires", []):
		var wire := Wire.from_dict(wd)
		sch.wires.append(wire)
		max_id = maxi(max_id, wire.id)
	sch._next_id = maxi(int(d.get("next_id", 1)), max_id + 1)
	return sch


## Replaces this schematic's contents in place (used by undo/redo).
func load_dict(d: Dictionary) -> void:
	var src := Schematic.from_dict(d)
	parts = src.parts
	wires = src.wires
	_next_id = src._next_id


func _take_id() -> int:
	var id := _next_id
	_next_id += 1
	return id
