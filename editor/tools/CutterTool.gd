class_name CutterTool
extends EditorTool
## Cutters (X): click a wire segment to snip it out, or a part to delete it.
## Wires win over parts, because wire ends sit on part pins.


func get_tool_name() -> StringName:
	return &"cutter"


func press(p: Vector2i, button: int, _shift: bool = false) -> void:
	hover = p
	if button != MOUSE_BUTTON_LEFT:
		return
	var wire := editor.schematic.wire_at(p)
	if wire != null:
		editor.cut_segment(wire, wire.segment_at(p))
		return
	editor.delete_part(editor.schematic.part_at(p))


## "wire"/"segment" or "part" that a click would cut, for highlighting.
func preview() -> Dictionary:
	var wire := editor.schematic.wire_at(hover)
	if wire != null:
		return {"wire": wire, "segment": wire.segment_at(hover)}
	var part := editor.schematic.part_at(hover)
	if part != null and not part.fixed:
		return {"part": part}
	return {}
