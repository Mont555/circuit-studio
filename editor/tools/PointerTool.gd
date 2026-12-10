class_name PointerTool
extends EditorTool
## Pointer (V): click to select, drag to move, drag on empty canvas to box-select.
## Shift adds to the selection. Delete removes it; R/F rotate/mirror selected parts.
## Value parts (resistors): clicking one that is already selected steps to its next
## value, right-click to the previous one; [ and ] step the selected ones.
# TODO(design): the GDD says "click the value label"; a click on the part is easier to hit.

enum Mode { IDLE, DRAG, BOX }

var mode: Mode = Mode.IDLE
var start: Vector2i = Vector2i.ZERO
## The value part pressed on, if it was already selected (a click cycles its value).
var _cycle_part: PlacedPart


func get_tool_name() -> StringName:
	return &"pointer"


func deactivate() -> void:
	mode = Mode.IDLE


func press(p: Vector2i, button: int, shift: bool = false) -> void:
	hover = p
	_cycle_part = null
	var sch := editor.schematic
	var part := sch.part_at(p)
	if button == MOUSE_BUTTON_RIGHT:
		if part != null and _is_value_part(part):
			editor.cycle_value(part, -1)
		return
	if button != MOUSE_BUTTON_LEFT:
		return
	start = p
	if part != null and (_is_value_part(part) or part.def.sim_type == "mcu") and editor.is_part_selected(part) and not shift:
		_cycle_part = part
	var wire: Wire = null if part != null else sch.wire_at(p)
	if part == null and wire == null:
		if not shift:
			editor.clear_selection()
		mode = Mode.BOX
		return
	var hit_selected := editor.is_part_selected(part) or editor.is_wire_selected(wire)
	if not hit_selected:
		var ps: Array[PlacedPart] = []
		var ws: Array[Wire] = []
		if part != null:
			ps.append(part)
		if wire != null:
			ws.append(wire)
		editor.select(ps, ws, shift)
	mode = Mode.DRAG


func release(p: Vector2i, button: int) -> void:
	hover = p
	if button != MOUSE_BUTTON_LEFT:
		return
	match mode:
		Mode.DRAG:
			if p == start and _cycle_part != null and _cycle_part.def.sim_type == "mcu":
				editor.code_requested.emit(_cycle_part.id)
			elif p == start and _cycle_part != null:
				editor.cycle_value(_cycle_part, 1)
			else:
				editor.move_selection(p - start)
		Mode.BOX:
			var r := box_rect()
			if r.size != Vector2i.ZERO:
				editor.select(editor.schematic.parts_in_rect(r), editor.schematic.wires_in_rect(r), true)
	mode = Mode.IDLE
	_cycle_part = null


func key(keycode: int) -> bool:
	match keycode:
		KEY_BRACKETRIGHT, KEY_BRACKETLEFT:
			var any := false
			for id: int in editor.selected_part_ids.duplicate():
				var part := editor.schematic.get_part(id)
				if part != null and _is_value_part(part):
					any = editor.cycle_value(part, 1 if keycode == KEY_BRACKETRIGHT else -1) or any
			return any
		KEY_DELETE, KEY_BACKSPACE:
			return editor.delete_selection()
		KEY_R:
			return editor.rotate_selection()
		KEY_F:
			return editor.mirror_selection()
		KEY_ESCAPE:
			if editor.has_selection():
				editor.clear_selection()
				return true
	return false


## Grid rect between the drag start and the cursor (corners inclusive).
func box_rect() -> Rect2i:
	var a := Vector2i(mini(start.x, hover.x), mini(start.y, hover.y))
	var b := Vector2i(maxi(start.x, hover.x), maxi(start.y, hover.y))
	return Rect2i(a, b - a)


## "drag": offset to draw the selection at while dragging; "box": selection rect.
func preview() -> Dictionary:
	match mode:
		Mode.DRAG:
			return {"drag": hover - start}
		Mode.BOX:
			return {"box": box_rect()}
	return {}


static func _is_value_part(part: PlacedPart) -> bool:
	return not part.fixed and part.def.values.size() > 1