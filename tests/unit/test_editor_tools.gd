extends GutTest
## Drives the tools with synthetic grid clicks, the same calls the canvas makes.

const HALF_ADDER := preload("res://tests/fixtures/jobs/t3_half_adder.tres")
const DOORBELL := preload("res://tests/fixtures/jobs/t1_doorbell_and.tres")

const L := MOUSE_BUTTON_LEFT
const R := MOUSE_BUTTON_RIGHT


func _click(tool: EditorTool, p: Vector2i, button: int = L, shift: bool = false) -> void:
	tool.motion(p)
	tool.press(p, button, shift)
	tool.release(p, button)


func _drag(tool: EditorTool, from: Vector2i, to: Vector2i) -> void:
	tool.motion(from)
	tool.press(from, L)
	tool.motion(to)
	tool.release(to, L)


func _stamp(ed: SchematicEditor, part_id: String) -> StampTool:
	var t := StampTool.new(ed)
	t.set_part(PartLibrary.get_def(part_id))
	return t


## Milestone 2 "done" criterion: a half adder drawn with the tools passes its test.
func test_draw_and_test_half_adder_with_tools() -> void:
	var ed := SchematicEditor.new(HALF_ADDER)
	_click(_stamp(ed, "xor"), Vector2i(10, 0))
	_click(_stamp(ed, "and"), Vector2i(10, 8))

	var w := WireTool.new(ed)
	_click(w, Vector2i(0, 0))     # A pin
	_click(w, Vector2i(10, 0))    # XOR in1 -> finishes
	_click(w, Vector2i(4, 0))     # start on the A wire (T-junction)
	_click(w, Vector2i(4, 8))     # empty grid: corner, keep going
	_click(w, Vector2i(10, 8))    # AND in1 -> finishes
	_click(w, Vector2i(0, 10))    # B pin
	_click(w, Vector2i(10, 10))   # AND in2
	_click(w, Vector2i(6, 10))    # branch off the B wire
	w.key(KEY_TAB)                # vertical first
	_click(w, Vector2i(10, 2))    # XOR in2, crossing the A branch
	_click(w, Vector2i(14, 1))
	_click(w, Vector2i(20, 1))    # XOR out -> S
	_click(w, Vector2i(14, 9))
	_click(w, Vector2i(20, 9))    # AND out -> C

	assert_eq(ed.schematic.wires.size(), 6)
	assert_false(w.is_drawing())
	assert_eq(ed.netlist.crossings.size(), 1)
	assert_true(ed.netlist.junctions.size() >= 2, "T-junction dots")
	assert_true(ed.can_test())
	var ctx := ed.run_test()
	assert_true(ctx.passed, ctx.spec_result.message)
	assert_eq(ctx.part_count, 2)


func test_wire_must_start_on_pin_or_wire() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	var w := WireTool.new(ed)
	_click(w, Vector2i(30, 30))
	assert_false(w.is_drawing())
	_click(w, Vector2i(0, 0))
	assert_true(w.is_drawing())


func test_wire_right_click_finishes_and_esc_cancels() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	var w := WireTool.new(ed)
	_click(w, Vector2i(0, 0))
	_click(w, Vector2i(5, 3))
	_click(w, Vector2i(9, 9), R)
	assert_eq(ed.schematic.wires.size(), 1)
	assert_eq(ed.schematic.wires[0].points[-1], Vector2i(5, 3), "right-click ends at the last corner")
	_click(w, Vector2i(0, 4))
	_click(w, Vector2i(6, 6))
	w.key(KEY_ESCAPE)
	assert_false(w.is_drawing())
	assert_eq(ed.schematic.wires.size(), 1)


func test_wire_preview_shows_rubber_band() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	var w := WireTool.new(ed)
	_click(w, Vector2i(0, 0))
	w.motion(Vector2i(4, 3))
	var path: Array[Vector2i] = w.preview()["path"]
	assert_eq(path[-1], Vector2i(4, 3))
	assert_eq(path[1], Vector2i(4, 0), "horizontal first by default")


func test_stamp_keeps_placing_until_right_click() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	var s := _stamp(ed, "not")
	watch_signals(s)
	_click(s, Vector2i(20, 0))
	s.key(KEY_R)
	_click(s, Vector2i(30, 0))
	assert_eq(ed.schematic.parts.size(), 5)
	assert_eq(ed.schematic.parts[4].rotation, 1)
	_click(s, Vector2i(40, 0), R)
	assert_signal_emitted_with_parameters(s, "tool_requested", [&"pointer"])


func test_cutter_cuts_wire_before_part() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	ed.place_part(PartLibrary.get_def("and"), Vector2i(4, 0))
	ed.add_wire([Vector2i(0, 0), Vector2i(4, 0)])
	var c := CutterTool.new(ed)
	_click(c, Vector2i(4, 0))   # wire end on the gate pin: the wire goes
	assert_eq(ed.schematic.wires.size(), 0)
	_click(c, Vector2i(6, 1))   # gate body
	assert_eq(ed.schematic.parts.size(), 3)
	_click(c, Vector2i(0, 0))   # fixed terminal survives
	assert_eq(ed.schematic.parts.size(), 3)


func test_pointer_select_drag_and_delete() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	var gate := ed.place_part(PartLibrary.get_def("and"), Vector2i(20, 20))
	var p := PointerTool.new(ed)
	_drag(p, Vector2i(22, 21), Vector2i(25, 21))
	assert_true(ed.is_part_selected(gate))
	assert_eq(ed.schematic.get_part(gate.id).pos, Vector2i(23, 20))
	assert_true(p.key(KEY_DELETE))
	assert_null(ed.schematic.get_part(gate.id))


func test_pointer_box_select() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	ed.place_part(PartLibrary.get_def("and"), Vector2i(20, 20))
	ed.add_wire([Vector2i(24, 21), Vector2i(28, 21)])
	var p := PointerTool.new(ed)
	_drag(p, Vector2i(19, 19), Vector2i(30, 23))
	assert_eq(ed.selected_part_ids.size(), 1)
	assert_eq(ed.selected_wire_ids.size(), 1)
	_click(p, Vector2i(50, 50))
	assert_false(ed.has_selection())
