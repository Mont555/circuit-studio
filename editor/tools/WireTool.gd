class_name WireTool
extends EditorTool
## Wire (W), GDD "Wires": start on a pin or an existing wire; each click on empty
## grid adds an L-shaped leg and continues; clicking a pin or wire finishes.
## Tab flips the bend. Right-click finishes the wire where it is; Esc cancels it.

var points: Array[Vector2i] = []
var horizontal_first: bool = true


func get_tool_name() -> StringName:
	return &"wire"


func is_drawing() -> bool:
	return not points.is_empty()


func deactivate() -> void:
	points.clear()


func press(p: Vector2i, button: int, _shift: bool = false) -> void:
	hover = p
	if button == MOUSE_BUTTON_RIGHT:
		_finish()
		return
	if button != MOUSE_BUTTON_LEFT:
		return
	var on_target := _is_connectable(p)
	if points.is_empty():
		if on_target:
			points.append(p)
		return
	if p == points[-1]:
		return
	points.append_array(Wire.l_route(points[-1], p, horizontal_first).slice(1))
	if on_target:
		_finish()


func key(keycode: int) -> bool:
	match keycode:
		KEY_TAB:
			horizontal_first = not horizontal_first
			return true
		KEY_ESCAPE:
			if is_drawing():
				points.clear()
				return true
	return false


## "path": committed legs plus the rubber-band L to the cursor.
## "target": whether the cursor is on something a wire can connect to.
func preview() -> Dictionary:
	var out := {"target": _is_connectable(hover)}
	if is_drawing():
		var path: Array[Vector2i] = points.duplicate()
		path.append_array(Wire.l_route(points[-1], hover, horizontal_first).slice(1))
		out["path"] = path
	return out


func _is_connectable(p: Vector2i) -> bool:
	return not editor.schematic.pin_at(p).is_empty() or editor.schematic.is_wire_point(p)


func _finish() -> void:
	if points.size() >= 2:
		editor.add_wire(points)
	points.clear()
