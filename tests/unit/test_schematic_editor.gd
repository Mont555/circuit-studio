extends GutTest

const DOORBELL := preload("res://tests/fixtures/jobs/t1_doorbell_and.tres")
const HALF_ADDER := preload("res://tests/fixtures/jobs/t3_half_adder.tres")


func _def(id: String) -> PartDef:
	return PartLibrary.get_def(id)


func _doorbell_solution(ed: SchematicEditor) -> void:
	# Same layout as fixtures.two_input_gate("and").
	ed.place_part(_def("and"), Vector2i(4, 0))
	ed.add_wire([Vector2i(0, 0), Vector2i(4, 0)])
	ed.add_wire([Vector2i(0, 4), Vector2i(2, 4), Vector2i(2, 2), Vector2i(4, 2)])
	ed.add_wire([Vector2i(8, 1), Vector2i(12, 1)])


func test_load_job_places_fixed_parts() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	assert_eq(ed.schematic.parts.size(), 3)
	assert_false(ed.can_undo())


func test_place_undo_redo() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	var part := ed.place_part(_def("and"), Vector2i(4, 0))
	assert_not_null(part)
	assert_eq(ed.schematic.parts.size(), 4)
	assert_true(ed.undo())
	assert_eq(ed.schematic.parts.size(), 3)
	assert_true(ed.redo())
	assert_eq(ed.schematic.parts.size(), 4)
	assert_eq(ed.schematic.parts[3].id, part.id, "redo restores the same id")


func test_fixed_parts_cannot_be_deleted() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	var a := ed.schematic.find_part_by_label("A")
	assert_false(ed.delete_part(a))
	ed.select([a], [])
	assert_false(ed.delete_selection())
	assert_not_null(ed.schematic.find_part_by_label("A"))
	assert_false(ed.can_undo())


# User decision: the player may move and rotate pre-placed parts to lay out the board.
func test_fixed_parts_can_move_and_rotate() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	var a := ed.schematic.find_part_by_label("A")
	ed.select([a], [])
	assert_true(ed.move_selection(Vector2i(3, 3)))
	assert_eq(a.pos, Vector2i(3, 3))
	assert_true(a.fixed, "still fixed: it can't be deleted")
	assert_true(ed.rotate_part(a))
	assert_true(ed.undo())
	assert_true(ed.undo())
	assert_eq(ed.schematic.find_part_by_label("A").pos, Vector2i(0, 0), "undo puts it back")


func test_no_change_makes_no_undo_step() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	assert_null(ed.add_wire([Vector2i(3, 3), Vector2i(3, 3)]))
	assert_false(ed.can_undo())


func test_can_test_needs_fixed_pins_wired() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	assert_false(ed.can_test())
	assert_eq((ed.loose_pins()["fixed"] as Array).size(), 3)
	_doorbell_solution(ed)
	assert_true(ed.can_test())
	var ctx := ed.run_test()
	assert_true(ctx.passed, ctx.spec_result.message)
	assert_eq(ed.tests_used, 1)
	assert_gt(ctx.score, 0)


func test_placed_loose_pins_are_reported_but_allowed() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	_doorbell_solution(ed)
	ed.place_part(_def("not"), Vector2i(20, 20))
	assert_eq((ed.loose_pins()["placed"] as Array).size(), 2)
	assert_true(ed.can_test())


## Ground symbols share one net, so they count as connected only when a wire or
## another pin touches their own pin.
func test_unwired_ground_is_a_loose_pin() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	_doorbell_solution(ed)
	var placed := func() -> int: return (ed.loose_pins()["placed"] as Array).size()
	var g1 := ed.place_part(_def("ground"), Vector2i(20, 20))
	assert_eq(placed.call(), 1, "a lone ground flashes")
	ed.place_part(_def("ground"), Vector2i(26, 20))
	assert_eq(placed.call(), 2, "two grounds only joined by their label still flash")
	var r := ed.place_part(_def("not"), Vector2i(20, 24))
	ed.add_wire([g1.get_pin_position(0), r.get_pin_position(0)])
	assert_eq(placed.call(), 2, "the wired ground is connected; the other ground and the NOT output still flash")
	assert_true(ed.can_test(), "placed loose pins only warn")


func test_move_drags_attached_wire_ends() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	_doorbell_solution(ed)
	var gate := ed.schematic.parts[3]
	ed.select([gate], [])
	assert_true(ed.move_selection(Vector2i(2, 3)))
	assert_eq(gate.pos, Vector2i(6, 3))
	# Every gate pin is still wired to the same terminal.
	var nl := ed.netlist
	assert_true(nl.are_connected(Vector2i(0, 0), Vector2i(6, 3)))
	assert_true(nl.are_connected(Vector2i(0, 4), Vector2i(6, 5)))
	assert_true(nl.are_connected(Vector2i(12, 1), Vector2i(10, 4)))
	assert_true(ed.run_test().passed)
	for w: Wire in ed.schematic.wires:
		for i in w.segment_count():
			var a := w.points[i]
			var b := w.points[i + 1]
			assert_true(a.x == b.x or a.y == b.y, "segments stay axis-aligned")


func test_moved_selected_wire_moves_whole() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	var w := ed.add_wire([Vector2i(20, 20), Vector2i(25, 20)])
	ed.select([], [w])
	ed.move_selection(Vector2i(0, 2))
	assert_eq(ed.schematic.get_wire(w.id).points[0], Vector2i(20, 22))


func test_rotate_keeps_wires_attached() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	var n := ed.place_part(_def("not"), Vector2i(20, 20))
	ed.add_wire([Vector2i(23, 20), Vector2i(30, 20)])
	assert_true(ed.rotate_part(n))
	assert_eq(n.get_pin_positions()[1], Vector2i(20, 23))
	assert_true(ed.netlist.are_connected(Vector2i(20, 23), Vector2i(30, 20)))


func test_mirror_flips_on_screen_even_when_rotated() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	var n := ed.place_part(_def("not"), Vector2i(20, 20), 1)
	var before := n.get_pin_positions()
	ed.mirror_part(n)
	var after := n.get_pin_positions()
	# A vertical part flipped left-right keeps its pins where they were.
	assert_eq(after, before)
	ed.rotate_part(n)
	ed.mirror_part(n)
	# Horizontal now: the flip swaps which side the output is on.
	assert_eq(n.get_pin_positions()[1].x - n.pos.x, 3)


func test_cut_segment_splits_wire() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	var w := ed.add_wire([Vector2i(20, 20), Vector2i(25, 20), Vector2i(25, 25), Vector2i(30, 25)])
	assert_true(ed.cut_segment(w, 1))
	assert_eq(ed.schematic.wires.size(), 2)
	assert_false(ed.netlist.are_connected(Vector2i(20, 20), Vector2i(30, 25)))
	ed.undo()
	assert_eq(ed.schematic.wires.size(), 1)


func test_cutting_single_segment_removes_wire() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	var w := ed.add_wire([Vector2i(20, 20), Vector2i(25, 20)])
	ed.cut_segment(w, 0)
	assert_eq(ed.schematic.wires.size(), 0)


func test_selection_survives_undo_snapshots() -> void:
	var ed := SchematicEditor.new(DOORBELL)
	var p := ed.place_part(_def("and"), Vector2i(20, 20))
	ed.select([p], [])
	ed.move_selection(Vector2i(1, 0))
	ed.undo()
	assert_true(ed.is_part_selected(ed.schematic.get_part(p.id)))
	ed.undo()  # removes the part: selection drops it
	assert_false(ed.has_selection())


func test_half_adder_job_loads() -> void:
	var ed := SchematicEditor.new(HALF_ADDER)
	assert_eq(ed.schematic.parts.size(), 4)
	assert_eq(ed.job.spec["outputs"], ["S", "C"])
