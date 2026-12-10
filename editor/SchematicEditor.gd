class_name SchematicEditor
extends RefCounted
## Headless editing logic for one job's schematic: every edit, selection,
## undo/redo and TEST. Scenes only draw it and route input to the tools.
##
## Undo uses whole-schematic snapshots (to_dict). Schematics are small, and it
## keeps every operation trivially reversible. Unlimited within a job.
## Plain arrays instead of Godot's UndoRedo (GDD): UndoRedo holds a strong ref to
## a RefCounted target, which would make every editor a reference cycle.

signal changed
## The player clicked a selected microcontroller: open its code (Workbench).
signal code_requested(part_id: int)

var job: JobDef
var schematic: Schematic = Schematic.new()
## Rebuilt after every change: junction dots, crossings and loose pins come from here.
var netlist: Netlist
## Each step: {"action": String, "before": Dictionary, "after": Dictionary}
var _undo_stack: Array[Dictionary] = []
var _redo_stack: Array[Dictionary] = []
## Selection by id, so it survives undo/redo snapshots.
var selected_part_ids: Array[int] = []
var selected_wire_ids: Array[int] = []
var tests_used: int = 0
var last_result: ScoreContext
## Optional gate for placing a part: (PartDef) -> bool. JobSession uses it to
## limit placed parts to the part cards in hand. Unset = anything goes.
var can_place: Callable = Callable()


func _init(p_job: JobDef = null) -> void:
	if p_job != null:
		load_job(p_job)
	else:
		_refresh()


func load_job(p_job: JobDef) -> void:
	job = p_job
	schematic = job.create_schematic()
	_undo_stack.clear()
	_redo_stack.clear()
	selected_part_ids.clear()
	selected_wire_ids.clear()
	tests_used = 0
	last_result = null
	_refresh()


# --- Edits (each is one undo step) ------------------------------------------

func place_part(def: PartDef, pos: Vector2i, rotation: int = 0, mirrored: bool = false) -> PlacedPart:
	if def == null or (can_place.is_valid() and not bool(can_place.call(def))):
		return null
	var before := schematic.to_dict()
	var part := schematic.add_part(def, pos, rotation, mirrored)
	_commit("Place %s" % def.display_name, before)
	return schematic.get_part(part.id)


## Adds a wire through the given grid points. Returns null if it has no length.
func add_wire(points: Array) -> Wire:
	var pts := Wire.normalized_points(points)
	if pts.size() < 2:
		return null
	var before := schematic.to_dict()
	var wire := schematic.add_wire(pts)
	_commit("Draw wire", before)
	return schematic.get_wire(wire.id)


## Fixed parts are refused.
func delete_part(part: PlacedPart) -> bool:
	if part == null or part.fixed:
		return false
	var before := schematic.to_dict()
	schematic.remove_part(part)
	return _commit("Delete part", before)


## Removes segment `seg_index` of a wire, splitting the rest into up to two wires.
func cut_segment(wire: Wire, seg_index: int) -> bool:
	if wire == null or seg_index < 0 or seg_index >= wire.segment_count():
		return false
	var before := schematic.to_dict()
	var halves := wire.split_at_segment(seg_index)
	schematic.remove_wire(wire)
	for pts: Array in halves:
		if pts.size() >= 2:
			schematic.add_wire(pts).color = wire.color
	return _commit("Cut wire", before)


## Burnt-out parts are destroyed (JobSession): removed for good, their wires left in
## place. The undo history is cleared so a destroyed part can't be undone back.
## Fixed parts are kept. Returns the removed parts.
func destroy_parts(ids: Array[int]) -> Array[PlacedPart]:
	var out: Array[PlacedPart] = []
	for id: int in ids:
		var part := schematic.get_part(id)
		if part == null or part.fixed or part.def.is_label():
			continue
		schematic.remove_part(part)
		selected_part_ids.erase(id)
		out.append(part)
	if not out.is_empty():
		_undo_stack.clear()
		_redo_stack.clear()
		changed.emit()
	return out


func delete_selection() -> bool:
	var before := schematic.to_dict()
	for id: int in selected_part_ids:
		schematic.remove_part(schematic.get_part(id))
	for id: int in selected_wire_ids:
		schematic.remove_wire(schematic.get_wire(id))
	return _commit("Delete selection", before)


## Moves the selected parts and wires by delta (pre-placed fixed parts too: the
## player may lay them out; they still cannot be deleted). Wire ends
## sitting on a moved pin follow it and re-route as an L.
func move_selection(delta: Vector2i) -> bool:
	if delta == Vector2i.ZERO:
		return false
	var before := schematic.to_dict()
	var pin_moves: Dictionary = {}
	for id: int in selected_part_ids:
		var part := schematic.get_part(id)
		if part == null:
			continue
		for p: Vector2i in part.get_pin_positions():
			pin_moves[p] = p + delta
		part.pos += delta
	var skip: Dictionary = {}
	for id: int in selected_wire_ids:
		var wire := schematic.get_wire(id)
		if wire != null:
			wire.translate(delta)
			skip[id] = true
	_follow_wires(pin_moves, skip)
	return _commit("Move", before)


func rotate_part(part: PlacedPart) -> bool:
	return _transform_part(part, 1, false, "Rotate")


func mirror_part(part: PlacedPart) -> bool:
	return _transform_part(part, 0, true, "Mirror")


## Rotates/mirrors every selected non-fixed part as one undo step.
func rotate_selection() -> bool:
	return _transform_selection(1, false, "Rotate")


func mirror_selection() -> bool:
	return _transform_selection(0, true, "Mirror")


## A microcontroller's sketch, as one undoable edit. Fixed chips too: a job may
## supply the chip, but the code is always the player's.
func set_code(part: PlacedPart, code: String) -> bool:
	if part == null or part.def.sim_type != "mcu":
		return false
	var before := schematic.to_dict()
	part.code = code
	return _commit("Edit code", before)


## Cycles a value part (resistor, capacitor) to its next value (step -1: previous).
func cycle_value(part: PlacedPart, step: int = 1) -> bool:
	if part == null or part.fixed or part.def.values.size() < 2:
		return false
	var before := schematic.to_dict()
	var vals := part.def.values
	var i := vals.find(part.value)
	part.value = vals[posmod(i + step, vals.size())]
	return _commit("Change value", before)


func undo() -> bool:
	if _undo_stack.is_empty():
		return false
	var step: Dictionary = _undo_stack.pop_back()
	_redo_stack.append(step)
	_restore(step["before"])
	return true


func redo() -> bool:
	if _redo_stack.is_empty():
		return false
	var step: Dictionary = _redo_stack.pop_back()
	_undo_stack.append(step)
	_restore(step["after"])
	return true


func can_undo() -> bool:
	return not _undo_stack.is_empty()


func can_redo() -> bool:
	return not _redo_stack.is_empty()


# --- Selection ----------------------------------------------------------------

func clear_selection() -> void:
	selected_part_ids.clear()
	selected_wire_ids.clear()
	changed.emit()


func select(parts: Array[PlacedPart], wires: Array[Wire], additive: bool = false) -> void:
	if not additive:
		selected_part_ids.clear()
		selected_wire_ids.clear()
	for part: PlacedPart in parts:
		if not selected_part_ids.has(part.id):
			selected_part_ids.append(part.id)
	for wire: Wire in wires:
		if not selected_wire_ids.has(wire.id):
			selected_wire_ids.append(wire.id)
	changed.emit()


func is_part_selected(part: PlacedPart) -> bool:
	return part != null and selected_part_ids.has(part.id)


func is_wire_selected(wire: Wire) -> bool:
	return wire != null and selected_wire_ids.has(wire.id)


func has_selection() -> bool:
	return not selected_part_ids.is_empty() or not selected_wire_ids.is_empty()


# --- Validity and TEST --------------------------------------------------------

## Loose pins split by whether their part is fixed: {"fixed": [...], "placed": [...]},
## each entry {"part_id": int, "pin": int}. Ground / rail symbols all share their
## label's net, so for them "loose" means nothing touches the pin itself: no wire
## and no other part's pin.
func loose_pins() -> Dictionary:
	var fixed_pins: Array[Dictionary] = []
	var placed_pins: Array[Dictionary] = []
	var found: Array[Dictionary] = []
	for lp: Dictionary in netlist.get_loose_pins():
		var part := schematic.get_part(int(lp["part_id"]))
		if part != null and not part.def.is_label():
			found.append(lp)
	for part: PlacedPart in schematic.parts:
		if part.def.is_label():
			for i in part.def.pin_count():
				if not _pin_touched(part, part.get_pin_position(i)):
					found.append({"part_id": part.id, "pin": i})
	# Gates and the digital chips run off the battery without supply pins
	# (AnalogSolver), so with one on the canvas the battery's + is in use.
	var powers_chips := schematic.parts.any(func(p: PlacedPart) -> bool:
		return DigitalSolver.is_gate(p.def.sim_type) or p.def.sim_type in ["dff", "counter", "mcu"])
	for lp: Dictionary in found:
		var part := schematic.get_part(int(lp["part_id"]))
		if part.def.sim_type == "display" or part.def.sim_type == "mcu":
			continue  # an unwired segment is just dark, an unused chip pin idle: not faults
		if powers_chips and part.def.sim_type == "battery" and int(lp["pin"]) == 0:
			continue
		if part.fixed:
			fixed_pins.append(lp)
		else:
			placed_pins.append(lp)
	return {"fixed": fixed_pins, "placed": placed_pins}


## GDD: TEST is disabled while a fixed part has an unconnected pin.
func can_test() -> bool:
	return job != null and (loose_pins()["fixed"] as Array).is_empty()


func run_test(gadgets: Array = [], balance: BalanceDef = null, part_bonus: Dictionary = {}) -> ScoreContext:
	if not can_test():
		return null
	tests_used += 1
	var nl := Netlist.build(schematic)
	var res := SpecChecker.check_job(job, nl)
	last_result = Scorer.score(job, schematic, nl, res, tests_used, gadgets, balance, part_bonus)
	changed.emit()
	return last_result


# --- Internals ------------------------------------------------------------------

func _transform_part(part: PlacedPart, quarter_turns: int, mirror: bool, action: String) -> bool:
	if part == null:
		return false
	var before := schematic.to_dict()
	_apply_transform(part, quarter_turns, mirror)
	return _commit(action, before)


func _transform_selection(quarter_turns: int, mirror: bool, action: String) -> bool:
	var before := schematic.to_dict()
	for id: int in selected_part_ids:
		var part := schematic.get_part(id)
		if part != null:
			_apply_transform(part, quarter_turns, mirror)
	return _commit(action, before)


func _apply_transform(part: PlacedPart, quarter_turns: int, mirror: bool) -> void:
	var old_pins := part.get_pin_positions()
	# The part's mirror is applied before its rotation, so a left-right flip on screen
	# (M·R^r = R^-r·M) toggles the flag and negates the rotation.
	if mirror:
		part.mirrored = not part.mirrored
		part.rotation = posmod(-part.rotation, 4)
	part.rotation = posmod(part.rotation + quarter_turns, 4)
	var new_pins := part.get_pin_positions()
	var pin_moves: Dictionary = {}
	for i in old_pins.size():
		if old_pins[i] != new_pins[i]:
			pin_moves[old_pins[i]] = new_pins[i]
	_follow_wires(pin_moves, {})


## For every wire not in `skip`, moves ends that sit on a key of pin_moves
## (old point -> new point) and re-routes the end segment as an L.
func _follow_wires(pin_moves: Dictionary, skip: Dictionary) -> void:
	if pin_moves.is_empty():
		return
	for wire: Wire in schematic.wires:
		if skip.has(wire.id) or wire.points.size() < 2:
			continue
		var first: Vector2i = wire.points[0]
		var last: Vector2i = wire.points[-1]
		var move_first := pin_moves.has(first)
		var move_last := pin_moves.has(last)
		if not move_first and not move_last:
			continue
		if move_first and move_last and wire.points.size() == 2:
			wire.points = Wire.l_route(pin_moves[first], pin_moves[last], true)
		else:
			if move_first:
				_reroute_first(wire, pin_moves[first])
			if move_last:
				_reroute_last(wire, pin_moves[last])
		wire.points = Wire.normalized_points(wire.points, true)


## Leaves the end vertical-then-horizontal so it meets side pins head-on.
static func _reroute_first(wire: Wire, new_end: Vector2i) -> void:
	var anchor: Vector2i = wire.points[1]
	var route := Wire.l_route(anchor, new_end, false)
	route.reverse()
	var pts: Array[Vector2i] = route
	pts.append_array(wire.points.slice(2))
	wire.points = pts


static func _reroute_last(wire: Wire, new_end: Vector2i) -> void:
	var anchor: Vector2i = wire.points[-2]
	var route := Wire.l_route(anchor, new_end, false)
	var pts: Array[Vector2i] = []
	pts.assign(wire.points.slice(0, wire.points.size() - 1))
	pts.append_array(route.slice(1))
	wire.points = pts


## Records an undo step if the schematic changed since `before`. Returns whether it did.
func _commit(action: String, before: Dictionary) -> bool:
	var after := schematic.to_dict()
	if after == before:
		return false
	_undo_stack.append({"action": action, "before": before, "after": after})
	_redo_stack.clear()
	_refresh()
	return true


func _restore(d: Dictionary) -> void:
	schematic.load_dict(d)
	_refresh()


func _refresh() -> void:
	selected_part_ids.assign(selected_part_ids.filter(func(id: int) -> bool: return schematic.get_part(id) != null))
	selected_wire_ids.assign(selected_wire_ids.filter(func(id: int) -> bool: return schematic.get_wire(id) != null))
	netlist = Netlist.build(schematic)
	changed.emit()


## True if a wire or another part's pin is at `p` (a pin of `part`).
func _pin_touched(part: PlacedPart, p: Vector2i) -> bool:
	for w: Wire in schematic.wires:
		if w.has_point_on(p):
			return true
	for other: PlacedPart in schematic.parts:
		if other != part and other.get_pin_positions().has(p):
			return true
	return false
